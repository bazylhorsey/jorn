// `jorn build`: run a Jorn.Static site and write the site it describes to a
// folder that any static host can serve as it is.
//
//   import { build } from "./build.mjs";
//
//   await build({ site: "src/Site.elm", out: "build" });
//   await build({ minify: true }); // smaller scripts, with terser
//
// The site is an Elm program, so it's compiled with `elm make` and run here,
// in Node, twice. The first run sends its files through its `toJorn` port,
// with their paths checked and turned into file names. Once those files are
// written, the second run gets their hashes and sends the pages, rendered to
// HTML with the hashes in their URLs. What's left here is what needs Node:
// reading folders, finding files that would collide, compiling, minifying,
// hashing and writing. Everything is checked before anything is written, and
// the site is put together in a folder next to `out`, which only replaces
// `out` once it's whole. A build that fails leaves the last one where it was.

import { spawn } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync } from "node:fs";
import { copyFile, mkdir, mkdtemp, readdir, readFile, rename, rm, stat, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { basename, dirname, isAbsolute, join, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

// The browser patcher from the same checkout, so the page and the Elm code
// it was built with always match.
const patcher = fileURLToPath(new URL("../client/jorn.js", import.meta.url));

// What the Elm guide recommends for minifying `elm make --optimize` output
// (elm-lang.org/0.19.1/optimize). Elm's own functions have no side effects,
// so terser can drop calls to them that nothing uses.
const elmCompress =
  "pure_funcs=[F2,F3,F4,F5,F6,F7,F8,F9,A2,A3,A4,A5,A6,A7,A8,A9],pure_getters,keep_fargs=false,unsafe_comps,unsafe";

/**
 * Build the site that `site`, a Jorn.Static program, describes into `out`.
 * Paths are relative to `cwd`, which has the elm.json the site compiles
 * with. `elm` is the command to compile with: by default the one npm
 * installed here or in a folder above, or else `elm`.
 *
 * With `minify`, the scripts Jorn writes, each compiled Elm program and
 * jorn.js, are minified with terser, found the same way as elm, or given as
 * `terser`. Hashes are taken after, from the files as they're served.
 *
 * Throws an Error that says what went wrong, for people.
 *
 * @param {{ site?: string, out?: string, elm?: string, minify?: boolean, terser?: string, cwd?: string, log?: { info: Function, warn: Function } }} options
 * @returns {Promise<{ pages: string[], files: string[], warnings: string[] }>}
 */
export async function build({ site = "src/Site.elm", out = "build", elm, minify = false, terser, cwd = process.cwd(), log = console } = {}) {
  cwd = resolve(cwd);
  elm ??= findTool(cwd, "elm");
  terser ??= findTool(cwd, "terser");
  const outDir = resolve(cwd, out);
  if (!existsSync(join(cwd, "elm.json"))) {
    throw new Error(`There's no elm.json in ${cwd}. Run jorn build in the folder with your app's elm.json.`);
  }
  if (!inside(outDir, cwd)) {
    throw new Error(`The site has to go in a folder inside this one, since jorn build replaces it. ${out} isn't one.`);
  }
  if (!existsSync(resolve(cwd, site))) throw new Error(`There's no site at ${site}.`);
  if (inside(resolve(cwd, site), outDir)) throw new Error(`${site} is inside ${out}, which jorn build replaces.`);

  const program = await compileSite(elm, cwd, site, log);
  const description = check(await program.run(undefined), site, (message) => message?.site, (found) =>
    typeof found?.url === "string" && Array.isArray(found.pages) && Array.isArray(found.assets),
  );
  const plan = await planSite(description, cwd, outDir, out);

  const partial = join(dirname(outDir), `.${basename(outDir)}.partial`);
  await rm(partial, { recursive: true, force: true });
  await mkdir(partial, { recursive: true });
  let warnings = [];
  try {
    for (const step of plan.steps) {
      const target = join(partial, ...step.to);
      await mkdir(dirname(target), { recursive: true });
      if (step.copy) {
        await copyFile(step.copy, target);
        if (minify && step.copy === patcher) await minifyScript(terser, target, ["--module", "--compress", "--mangle"]);
      } else if (step.compile) {
        log.info(`Compiling ${step.compile} to /${step.to.join("/")}${minify ? ", minified" : ""}`);
        await elmMake(elm, cwd, step.compile, target);
        if (minify) await minifyScript(terser, target, ["--compress", elmCompress, "--mangle"]);
      } else {
        await writeFile(target, step.text);
      }
    }

    // The site decides which of its files' URLs get their hash.
    const hashes = {};
    for (const step of plan.steps) hashes[step.to.join("/")] = hash(await readFile(join(partial, ...step.to)));
    const rendered = check(await program.run({ hashes }), site, (message) => message, (found) =>
      Array.isArray(found?.pages) && Array.isArray(found.warnings),
    );
    for (const page of rendered.pages) {
      const target = join(partial, ...page.to);
      await mkdir(dirname(target), { recursive: true });
      await writeFile(target, page.html);
    }
    warnings = rendered.warnings;

    await rm(outDir, { recursive: true, force: true });
    await rename(partial, outDir);
  } catch (error) {
    await rm(partial, { recursive: true, force: true });
    throw error;
  }

  for (const warning of warnings) log.warn(`Warning: ${warning}`);
  const pages = plan.pages.map((page) => page.join("/"));
  const files = plan.steps.map((step) => step.to.join("/"));
  const count = (n, what) => `${n} ${what}${n === 1 ? "" : "s"}`;
  log.info(`Built ${count(pages.length, "page")} and ${count(files.length, "other file")} in ${relative(cwd, outDir)}`);
  return { pages, files: [...files, ...pages], warnings };
}

// Compile the site, and give back a way to run it: each run starts the
// program with these flags and gives what it sends through its port.
async function compileSite(elm, cwd, site, log) {
  const temp = await mkdtemp(join(tmpdir(), "jorn-build-"));
  let program;
  try {
    const compiled = join(temp, "site.js");
    log.info(`Compiling ${site}`);
    await elmMake(elm, cwd, site, compiled);
    const code = await readFile(compiled, "utf8");
    program = starting(site, () => {
      // Elm's output puts `Elm` on whatever `this` is when it runs.
      const scope = {};
      new Function(code).call(scope);
      return findProgram(scope.Elm);
    });
  } finally {
    await rm(temp, { recursive: true, force: true });
  }

  return {
    async run(flags) {
      const app = starting(site, () => program?.init(flags === undefined ? undefined : { flags }));
      const port = app?.ports?.toJorn;
      if (typeof port?.subscribe !== "function") {
        throw new Error(`${site} isn't a Jorn.Static site. Its main should be Static.site, given a port called toJorn.`);
      }
      return new Promise((resolve) => {
        const timer = setTimeout(() => resolve(null), 5000);
        port.subscribe((value) => {
          clearTimeout(timer);
          resolve(value);
        });
      });
    },
  };
}

// Elm stops a program with two ports of the same name as it loads.
function starting(site, start) {
  try {
    return start();
  } catch (error) {
    if (String(error?.message).includes("hints/3.md")) {
      throw new Error(
        `${site} has two ports with the same name, so it can't start. A site has a toJorn port of its own, so it can use your app's init and view but not its main or ports.`,
      );
    }
    throw new Error(`${site} failed as it started: ${error?.message ?? error}`);
  }
}

// What the site sent, if it's what was asked for. The site reports its own
// mistakes, like a page path that would leave the site.
function check(message, site, pick, fits) {
  if (typeof message?.error === "string") throw new Error(message.error);
  const found = pick(message);
  if (!fits(found)) throw new Error(`${site} didn't send a site. Its main should be Static.site.`);
  return found;
}

// Check every source, and that no two things go in the same place, and list
// what goes where: each step copies, compiles or writes one file. The site
// checked the paths and made them file names. Pages are written last, once
// the files they refer to are there to hash.
async function planSite(description, cwd, outDir, out) {
  const files = new Map();
  const folders = new Map();
  // Two things in one place is a mistake, even when only the case of the
  // name differs, since some file systems don't tell those apart.
  function claim(to, what) {
    const path = to.join("/");
    const key = path.toLowerCase();
    const there = files.get(key) ?? folders.get(key);
    if (there) throw new Error(`${capitalize(what)} and ${there} both go to ${path}.`);
    for (let n = 1; n < to.length; n++) {
      const folder = to.slice(0, n).join("/");
      const file = files.get(folder.toLowerCase());
      if (file) throw new Error(`${capitalize(what)} goes in ${folder}, which is a file from ${file}.`);
      if (!folders.has(folder.toLowerCase())) folders.set(folder.toLowerCase(), what);
    }
    files.set(key, what);
  }

  const steps = [];
  for (const asset of description.assets) {
    const to = asset.to;
    if (typeof asset?.copy === "string") {
      const from = resolve(cwd, asset.copy);
      const info = await stat(from).catch(() => null);
      if (!info) throw new Error(`There's no ${asset.copy} to copy.`);
      if (outDir === from || inside(outDir, from)) throw new Error(`The site goes in ${out}, so ${asset.copy} can't be copied into it.`);
      if (inside(from, outDir)) throw new Error(`${asset.copy} is inside ${out}, which jorn build replaces.`);
      if (info.isDirectory()) {
        for (const file of await listFiles(from)) {
          claim([...to, ...file], join(asset.copy, ...file));
          steps.push({ copy: join(from, ...file), to: [...to, ...file] });
        }
      } else {
        const target = asset.folder ? [...to, basename(from)] : to;
        if (target.length === 0) throw new Error(`The copy of ${asset.copy} needs a file name, like "/${basename(from)}".`);
        claim(target, asset.copy);
        steps.push({ copy: from, to: target });
      }
    } else if (typeof asset?.compile === "string") {
      if (!existsSync(resolve(cwd, asset.compile))) throw new Error(`There's no ${asset.compile} to compile.`);
      if (inside(resolve(cwd, asset.compile), outDir)) throw new Error(`${asset.compile} is inside ${out}, which jorn build replaces.`);
      claim(to, asset.compile);
      steps.push({ compile: asset.compile, to });
    } else if (typeof asset?.text === "string") {
      claim(to, `the file ${asset.path}`);
      steps.push({ text: asset.text, to });
    } else {
      throw new Error(`The site has an asset jorn build doesn't know: ${JSON.stringify(asset)}`);
    }
  }
  claim(["jorn.js"], "Jorn's own client/jorn.js");
  steps.push({ copy: patcher, to: ["jorn.js"] });

  const pages = [];
  for (const page of description.pages) {
    claim(page.to, `the page ${page.path}`);
    pages.push(page.to);
  }
  return { steps, pages };
}

function hash(contents) {
  return createHash("sha256").update(contents).digest("hex").slice(0, 10);
}

// Every file in a folder, following links, as lists of names from it.
async function listFiles(folder, prefix = []) {
  const found = [];
  for (const name of (await readdir(folder)).sort()) {
    const info = await stat(join(folder, name));
    if (info.isDirectory()) found.push(...(await listFiles(join(folder, name), [...prefix, name])));
    else if (info.isFile()) found.push([...prefix, name]);
  }
  return found;
}

// `Elm.Site`, or `Elm.My.Site` for a module called My.Site.
function findProgram(scope) {
  if (!scope || typeof scope !== "object") return null;
  if (typeof scope.init === "function") return scope;
  for (const value of Object.values(scope)) {
    const program = findProgram(value);
    if (program) return program;
  }
  return null;
}

// The command npm installed here or in a folder above, like `npx` would
// find, or the one on the PATH.
function findTool(cwd, name) {
  for (let folder = cwd; ; folder = dirname(folder)) {
    const tool = join(folder, "node_modules", ".bin", name);
    if (existsSync(tool)) return tool;
    if (dirname(folder) === folder) return name;
  }
}

// Minify a script in place with terser, showing its errors.
function minifyScript(terser, file, args) {
  const minified = `${file}.min`;
  return new Promise((resolve, reject) => {
    const child = spawn(terser, [file, ...args, "--output", minified], { stdio: ["ignore", "ignore", "inherit"] });
    child.on("error", (error) =>
      reject(
        new Error(
          error.code === "ENOENT"
            ? `There's no ${terser} to minify with. Install it with npm install terser, or build without --minify.`
            : `Couldn't run ${terser}: ${error.message}`,
        ),
      ),
    );
    child.on("close", (code) => (code === 0 ? resolve() : reject(new Error(`terser couldn't minify /${basename(file)}.`))));
  }).then(() => rename(minified, file));
}

// elm make, showing its errors and not its progress.
function elmMake(elm, cwd, input, output) {
  return new Promise((resolve, reject) => {
    const child = spawn(elm, ["make", input, "--optimize", `--output=${output}`], {
      cwd,
      stdio: ["ignore", "ignore", "inherit"],
    });
    child.on("error", (error) =>
      reject(
        new Error(
          error.code === "ENOENT"
            ? `There's no ${elm} to compile with. Install Elm with npm install elm, or say where it is with --elm.`
            : `Couldn't run ${elm}: ${error.message}`,
        ),
      ),
    );
    child.on("close", (code) => (code === 0 ? resolve() : reject(new Error(`elm make ${input} failed.`))));
  });
}

function capitalize(text) {
  return text.charAt(0).toUpperCase() + text.slice(1);
}

// Whether `path` is somewhere inside `folder`, and not `folder` itself.
function inside(path, folder) {
  const rel = relative(folder, path);
  return rel !== "" && rel !== ".." && !rel.startsWith(`..${sep}`) && !isAbsolute(rel);
}
