// `jorn build`: run a Jorn.Static site and write the site it describes to a
// folder that any static host can serve as it is.
//
//   import { build } from "jorn/build";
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
//
// A stylesheet that imports Tailwind CSS is built with the Tailwind CLI on
// its way into the site, so it holds the classes the views use.
//
// Minified, jorn.js keeps only what the site's pages and scripts import from
// it, so a site that only starts apps doesn't ship the code for components
// and server components. The pages are rendered once more for that, before
// the files have hashes, to read their scripts.

import { spawn } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync } from "node:fs";
import { copyFile, mkdir, mkdtemp, readdir, readFile, rename, rm, stat, writeFile } from "node:fs/promises";
import * as nodeModule from "node:module";
import { tmpdir } from "node:os";
import { basename, dirname, isAbsolute, join, relative, resolve, sep } from "node:path";
import type { Program } from "../client/jorn.ts";

// The browser patcher from the same copy of Jorn, so the page and the Elm
// code it was built with always match. A release has it as JavaScript. A
// checkout has the TypeScript, which only adds types to JavaScript, so
// taking them out gives the script.
const patcherScript = new URL("../client/jorn.js", import.meta.url);
const patcherSource = new URL("../client/jorn.ts", import.meta.url);

// What the Elm guide recommends for minifying `elm make --optimize` output
// (elm-lang.org/0.19.1/optimize). Elm's own functions have no side effects,
// so terser can drop calls to them that nothing uses.
const elmCompress =
  "pure_funcs=[F2,F3,F4,F5,F6,F7,F8,F9,A2,A3,A4,A5,A6,A7,A8,A9],pure_getters,keep_fargs=false,unsafe_comps,unsafe";

/** Where `build` and `dev` write what they're doing. `console` will do. */
export type Log = { info: (line: string) => void; warn: (line: string) => void };

/** What `build` is given. See `build`. */
export type BuildOptions = {
  site?: string;
  out?: string;
  elm?: string;
  minify?: boolean;
  terser?: string;
  tailwind?: string;
  cwd?: string;
  log?: Log;
};

/** What a site sent about itself, the first time it ran. */
type Description = {
  url: string;
  pages: { path: string; to: string[] }[];
  assets: ({ to: string[]; path?: string } & ({ copy: string; folder?: boolean } | { compile: string } | { text: string }))[];
};

/** The pages, rendered, the second time it ran. */
type Rendered = { pages: { to: string[]; html: string }[]; warnings: string[] };

/** One file of the site: copied, compiled or written. */
type Step = { to: string[] } & ({ copy: string } | { compile: string } | { text: string; module?: boolean });

/**
 * Build the site that `site`, a Jorn.Static program, describes into `out`.
 * Paths are relative to `cwd`, which has the elm.json the site compiles
 * with. `elm` is the command to compile with: by default the one npm
 * installed here or in a folder above, or else `elm`.
 *
 * With `minify`, the scripts Jorn writes, each compiled Elm program and
 * jorn.js, are minified with terser, found the same way as elm, or given as
 * `terser`. Hashes are taken after, from the files as they're served.
 * jorn.js keeps only the functions that the site's pages and scripts import
 * by name, as in `import { start } from "/jorn.js"`, and what those use. It
 * stays whole when a page or script loads it without naming what it uses,
 * like `import * as`, `import()` or a script's `src`, since that could be
 * anything, and when nothing in the site imports it, since then something
 * else must.
 *
 * A stylesheet the site has, copied or written, that imports `tailwindcss`
 * (or a part of it, like `tailwindcss/utilities`) is built with the Tailwind
 * CLI, found the same way, or given as `tailwind`, and minified by it with
 * `minify`. Tailwind reads the class names in the project's files.
 *
 * Throws an Error that says what went wrong, for people.
 */
export async function build({
  site = "src/Site.elm",
  out = "build",
  elm,
  minify = false,
  terser,
  tailwind,
  cwd = process.cwd(),
  log = console,
}: BuildOptions = {}): Promise<{ pages: string[]; files: string[]; warnings: string[] }> {
  cwd = resolve(cwd);
  const elmCommand = elm ?? findTool(cwd, "elm");
  const terserCommand = terser ?? findTool(cwd, "terser");
  const tailwindCommand = tailwind ?? findTool(cwd, "tailwindcss");
  const outDir = resolve(cwd, out);
  if (!existsSync(join(cwd, "elm.json"))) {
    throw new Error(`There's no elm.json in ${cwd}. Run jorn build in the folder with your app's elm.json.`);
  }
  if (!inside(outDir, cwd)) {
    throw new Error(`The site has to go in a folder inside this one, since jorn build replaces it. ${out} isn't one.`);
  }
  if (!existsSync(resolve(cwd, site))) throw new Error(`There's no site at ${site}.`);
  if (inside(resolve(cwd, site), outDir)) throw new Error(`${site} is inside ${out}, which jorn build replaces.`);

  const program = await compileSite(elmCommand, cwd, site, log);
  const description = check<Description>(
    await program.run(undefined),
    site,
    (message) => (message as { site?: unknown } | null)?.site,
    (found) => {
      const candidate = found as Partial<Description> | undefined;
      return typeof candidate?.url === "string" && Array.isArray(candidate.pages) && Array.isArray(candidate.assets);
    },
  );
  const plan = await planSite(description, cwd, outDir, out);
  const render = async (hashes: Record<string, string>) =>
    check<Rendered>(
      await program.run({ hashes }),
      site,
      (message) => message,
      (found) => {
        const candidate = found as Partial<Rendered> | undefined;
        return Array.isArray(candidate?.pages) && Array.isArray(candidate.warnings);
      },
    );

  // What the pages import from jorn.js doesn't depend on the hashes, so the
  // pages without them can say, before jorn.js is written and hashed.
  let patcherNote = "";
  if (minify) {
    const trimmed = trimPatcher(plan.patcher.text, await importers(plan, (await render({})).pages));
    plan.patcher.text = trimmed.text;
    patcherNote = trimmed.note;
  }

  const partial = join(dirname(outDir), `.${basename(outDir)}.partial`);
  await rm(partial, { recursive: true, force: true });
  await mkdir(partial, { recursive: true });
  let warnings: string[] = [];
  try {
    for (const step of plan.steps) {
      const target = join(partial, ...step.to);
      await mkdir(dirname(target), { recursive: true });
      if ("copy" in step) {
        if (await importsTailwind(step.copy)) {
          log.info(`Building ${relative(cwd, step.copy)} with Tailwind to /${step.to.join("/")}${minify ? ", minified" : ""}`);
          await tailwindBuild(tailwindCommand, cwd, step.copy, target, minify, relative(cwd, step.copy));
        } else {
          await copyFile(step.copy, target);
        }
      } else if ("compile" in step) {
        log.info(`Compiling ${step.compile} to /${step.to.join("/")}${minify ? ", minified" : ""}`);
        await elmMake(elmCommand, cwd, step.compile, target);
        if (minify) await minifyScript(terserCommand, target, ["--compress", elmCompress, "--mangle"]);
      } else if (isStylesheet(target) && TAILWIND.test(step.text)) {
        const name = `/${step.to.join("/")}`;
        log.info(`Building ${name} with Tailwind${minify ? ", minified" : ""}`);
        const input = `${target}.tailwind.css`;
        await writeFile(input, step.text);
        try {
          await tailwindBuild(tailwindCommand, cwd, input, target, minify, name);
        } finally {
          await rm(input, { force: true });
        }
      } else {
        await writeFile(target, step.text);
        if (step === plan.patcher && patcherNote) log.info(`Minifying /jorn.js ${patcherNote}`);
        if (minify && step.module) await minifyScript(terserCommand, target, ["--module", "--compress", "--mangle"]);
      }
    }

    // The site decides which of its files' URLs get their hash.
    const hashes: Record<string, string> = {};
    for (const step of plan.steps) hashes[step.to.join("/")] = hash(await readFile(join(partial, ...step.to)));
    const rendered = await render(hashes);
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
  const count = (n: number, what: string) => `${n} ${what}${n === 1 ? "" : "s"}`;
  log.info(`Built ${count(pages.length, "page")} and ${count(files.length, "other file")} in ${relative(cwd, outDir)}`);
  return { pages, files: [...files, ...pages], warnings };
}

/**
 * The browser patcher, `jorn.js`, as the page loads it: the file a release
 * comes with, or else client/jorn.ts with its types taken out. Positions
 * stay where they were in the TypeScript, so errors point at the same lines.
 */
export async function patcher(): Promise<string> {
  if (existsSync(patcherScript)) return readFile(patcherScript, "utf8");
  const source = await readFile(patcherSource, "utf8");
  // Node and Deno take the types out with stripTypeScriptTypes. Bun doesn't
  // have it, but its transpiler does the same.
  const strip = (nodeModule as { stripTypeScriptTypes?: (code: string) => string }).stripTypeScriptTypes;
  if (!strip) {
    const { Bun } = globalThis as { Bun?: { Transpiler: new (options: { loader: "ts" }) => { transformSync(code: string): string } } };
    if (!Bun) throw new Error("Jorn: client/jorn.ts needs its types taken out, which takes Node 22.13 or newer, Deno or Bun");
    return new Bun.Transpiler({ loader: "ts" }).transformSync(source);
  }
  // Node calls this experimental, and says so the first time it's used.
  // That's meant for code it runs, and this only writes a file.
  const { emitWarning } = process;
  process.emitWarning = () => {};
  try {
    return strip(source);
  } finally {
    process.emitWarning = emitWarning;
  }
}

// Compile the site, and give back a way to run it: each run starts the
// program with these flags and gives what it sends through its port.
async function compileSite(elm: string, cwd: string, site: string, log: Log) {
  const temp = await mkdtemp(join(tmpdir(), "jorn-build-"));
  let program: Program | null;
  try {
    const compiled = join(temp, "site.js");
    log.info(`Compiling ${site}`);
    await elmMake(elm, cwd, site, compiled);
    const code = await readFile(compiled, "utf8");
    program = starting(site, () => {
      // Elm's output puts `Elm` on whatever `this` is when it runs.
      const scope: { Elm?: unknown } = {};
      new Function(code).call(scope);
      return findProgram(scope.Elm);
    });
  } finally {
    await rm(temp, { recursive: true, force: true });
  }

  return {
    async run(flags: unknown): Promise<unknown> {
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
function starting<T>(site: string, start: () => T): T {
  try {
    return start();
  } catch (error) {
    const message = (error as Error | null)?.message;
    if (String(message).includes("hints/3.md")) {
      throw new Error(
        `${site} has two ports with the same name, so it can't start. A site has a toJorn port of its own, so it can use your app's init and view but not its main or ports.`,
      );
    }
    throw new Error(`${site} failed as it started: ${message ?? error}`);
  }
}

// What the site sent, if it's what was asked for. The site reports its own
// mistakes, like a page path that would leave the site.
function check<T>(message: unknown, site: string, pick: (message: unknown) => unknown, fits: (found: unknown) => boolean): T {
  const error = (message as { error?: unknown } | null)?.error;
  if (typeof error === "string") throw new Error(error);
  const found = pick(message);
  if (!fits(found)) throw new Error(`${site} didn't send a site. Its main should be Static.site.`);
  return found as T;
}

// Check every source, and that no two things go in the same place, and list
// what goes where: each step copies, compiles or writes one file. The site
// checked the paths and made them file names. Pages are written last, once
// the files they refer to are there to hash.
async function planSite(description: Description, cwd: string, outDir: string, out: string) {
  const files = new Map<string, string>();
  const folders = new Map<string, string>();
  // Two things in one place is a mistake, even when only the case of the
  // name differs, since some file systems don't tell those apart.
  function claim(to: string[], what: string) {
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

  const steps: Step[] = [];
  for (const asset of description.assets) {
    const to = asset.to;
    if ("copy" in asset && typeof asset.copy === "string") {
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
    } else if ("compile" in asset && typeof asset.compile === "string") {
      if (!existsSync(resolve(cwd, asset.compile))) throw new Error(`There's no ${asset.compile} to compile.`);
      if (inside(resolve(cwd, asset.compile), outDir)) throw new Error(`${asset.compile} is inside ${out}, which jorn build replaces.`);
      claim(to, asset.compile);
      steps.push({ compile: asset.compile, to });
    } else if ("text" in asset && typeof asset.text === "string") {
      claim(to, `the file ${asset.path}`);
      steps.push({ text: asset.text, to });
    } else {
      throw new Error(`The site has an asset jorn build doesn't know: ${JSON.stringify(asset)}`);
    }
  }
  claim(["jorn.js"], "Jorn's own jorn.js");
  const patcherStep = { text: await patcher(), module: true, to: ["jorn.js"] };
  steps.push(patcherStep);

  const pages: string[][] = [];
  for (const page of description.pages) {
    claim(page.to, `the page ${page.path}`);
    pages.push(page.to);
  }
  return { steps, pages, patcher: patcherStep };
}

/** A file of the site that can import from jorn.js. */
type Importer = { name: string; html: boolean; text: string };

// The files that can import from jorn.js: the pages, and the HTML and
// scripts the site copies or writes. Compiled Elm programs can't.
async function importers(plan: Awaited<ReturnType<typeof planSite>>, pages: Rendered["pages"]): Promise<Importer[]> {
  const files = pages.map((page) => ({ name: page.to.join("/"), html: true, text: page.html }));
  for (const step of plan.steps) {
    const name = step.to.join("/");
    const html = /\.(html?|xhtml|svg)$/i.test(name);
    if (step === plan.patcher || "compile" in step || !(html || /\.m?js$/i.test(name))) continue;
    files.push({ name, html, text: "copy" in step ? await readFile(step.copy, "utf8") : step.text });
  }
  return files;
}

// jorn.js with only the functions the site imports still exported, so that
// terser leaves out the rest, unless it can't tell what the site uses. And
// what to say about it.
function trimPatcher(source: string, files: Importer[]): { text: string; note: string } {
  const whole = (why: string) => ({ text: source, note: `whole, since ${why}` });
  const names = new Set<string>();
  for (const file of files) {
    if (MENTION.test(file.text) && !(file.html ? readPage : readScript)(file.text, names)) {
      return whole(`${file.name} loads it without naming what it uses`);
    }
  }
  if (names.size === 0) return whole("nothing in the site imports from it");
  const exported = [...source.matchAll(/^export function (\w+)\b/gm)].map((match) => match[1]);
  const unknown = [...names].filter((name) => !exported.includes(name));
  if (unknown.length > 0) return whole(`the site imports ${unknown.join(", ")} from it, which it doesn't have`);
  // Any other kind of export could be what a page uses.
  if ((source.match(/^[ \t]*export\b/gm) ?? []).length !== exported.length) return whole("it exports something jorn build can't take out");
  return {
    text: source.replace(/^export (function (\w+)\b)/gm, (statement, declaration: string, name: string) => (names.has(name) ? statement : declaration)),
    note: `with only what the site imports from it: ${exported.filter((name) => names.has(name)).join(", ")}`,
  };
}

// jorn.js, however a page or script refers to it: "/jorn.js",
// "./jorn.js?v=..." or "https://you.github.io/project/jorn.js".
const MENTION = /jorn\.js/i;

// `import { a, b as c } from "..."`, or the same with `export`.
const NAMED_IMPORT = /\b(?:import|export)\s*\{([^{}]*)\}\s*from\s*("[^"\r\n]*"|'[^'\r\n]*')/g;

// One name in that list: `a`, `b as c` or `"a" as c`.
const IMPORTED_NAME = /^\s*([\w$]+|"[^"]*"|'[^']*')(?:\s+as\s+[\w$]+)?\s*$/;

// Add what a script imports from jorn.js to `names`. False when it refers to
// jorn.js in any other way, which could use any of it.
function readScript(code: string, names: Set<string>): boolean {
  let named = true;
  const rest = code.replace(NAMED_IMPORT, (statement, list: string, from: string) => {
    if (!MENTION.test(from)) return statement;
    for (const item of list.replace(/\/\*[\s\S]*?\*\/|\/\/[^\r\n]*/g, "").split(",")) {
      const name = IMPORTED_NAME.exec(item)?.[1];
      if (name !== undefined) names.add(name.replace(/^["']|["']$/g, ""));
      else if (item.trim() !== "") named = false;
    }
    return "";
  });
  return named && !MENTION.test(rest);
}

// A start tag and its attributes, where a quoted value can hold a `>`.
const START_TAG = /<([a-z][^\s/>]*)((?:[^>"']|"[^"]*"|'[^']*')*)>/gi;

// The same for a page, or any HTML: the code in its scripts, and in its
// tags' attributes. Text is only text. A link's `href` only fetches the file,
// as a `modulepreload` of jorn.js does, so that's fine too.
function readPage(html: string, names: Set<string>): boolean {
  const tags = new RegExp(START_TAG);
  for (let tag = tags.exec(html); tag; tag = tags.exec(html)) {
    const name = tag[1].toLowerCase();
    const attributes = name === "link" ? tag[2].replace(/\shref\s*=\s*("[^"]*"|'[^']*'|[^\s"'>]+)/gi, "") : tag[2];
    if (MENTION.test(attributes)) return false;
    if (name === "script") {
      const end = html.slice(tags.lastIndex).search(/<\/script/i);
      const code = end === -1 ? html.slice(tags.lastIndex) : html.slice(tags.lastIndex, tags.lastIndex + end);
      if (!readScript(code, names)) return false;
      tags.lastIndex += code.length;
    }
  }
  return true;
}

function hash(contents: Buffer) {
  return createHash("sha256").update(contents).digest("hex").slice(0, 10);
}

// Every file in a folder, following links, as lists of names from it.
async function listFiles(folder: string, prefix: string[] = []): Promise<string[][]> {
  const found: string[][] = [];
  for (const name of (await readdir(folder)).sort()) {
    const info = await stat(join(folder, name));
    if (info.isDirectory()) found.push(...(await listFiles(join(folder, name), [...prefix, name])));
    else if (info.isFile()) found.push([...prefix, name]);
  }
  return found;
}

// `Elm.Site`, or `Elm.My.Site` for a module called My.Site.
function findProgram(scope: unknown): Program | null {
  if (!scope || typeof scope !== "object") return null;
  if (typeof (scope as Partial<Program>).init === "function") return scope as Program;
  for (const value of Object.values(scope)) {
    const program = findProgram(value);
    if (program) return program;
  }
  return null;
}

// The command npm installed here or in a folder above, like `npx` would
// find, or the one on the PATH.
function findTool(cwd: string, name: string): string {
  for (let folder = cwd; ; folder = dirname(folder)) {
    const tool = join(folder, "node_modules", ".bin", name);
    if (existsSync(tool)) return tool;
    if (dirname(folder) === folder) return name;
  }
}

// A stylesheet that imports Tailwind, or one of its parts.
const TAILWIND = /@import\s+(?:url\(\s*)?["']tailwindcss(?:\/[^"']*)?["']/;

function isStylesheet(path: string) {
  return path.toLowerCase().endsWith(".css");
}

async function importsTailwind(path: string) {
  return isStylesheet(path) && TAILWIND.test(await readFile(path, "utf8"));
}

// Build a stylesheet with the Tailwind CLI, which reads the class names in
// the project's files. It says what went wrong only when something did.
function tailwindBuild(tailwind: string, cwd: string, input: string, output: string, minify: boolean, name: string) {
  return new Promise<void>((resolve, reject) => {
    const child = spawn(tailwind, ["--input", input, "--output", output, ...(minify ? ["--minify"] : [])], {
      cwd,
      stdio: ["ignore", "ignore", "pipe"],
    });
    let said = "";
    child.stderr.setEncoding("utf8").on("data", (chunk: string) => (said += chunk));
    child.on("error", (error: NodeJS.ErrnoException) =>
      reject(
        new Error(
          error.code === "ENOENT"
            ? `${name} imports Tailwind, so jorn build needs its CLI, and there's no ${tailwind}. Install it with npm install --save-dev tailwindcss @tailwindcss/cli.`
            : `Couldn't run ${tailwind}: ${error.message}`,
        ),
      ),
    );
    child.on("close", (code) => (code === 0 ? resolve() : reject(new Error(`Tailwind couldn't build ${name}:\n${said.trim()}`))));
  });
}

// Minify a script in place with terser, showing its errors.
function minifyScript(terser: string, file: string, args: string[]) {
  const minified = `${file}.min`;
  return new Promise<void>((resolve, reject) => {
    const child = spawn(terser, [file, ...args, "--output", minified], { stdio: ["ignore", "ignore", "inherit"] });
    child.on("error", (error: NodeJS.ErrnoException) =>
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
function elmMake(elm: string, cwd: string, input: string, output: string) {
  return new Promise<void>((resolve, reject) => {
    const child = spawn(elm, ["make", input, "--optimize", `--output=${output}`], {
      cwd,
      stdio: ["ignore", "ignore", "inherit"],
    });
    child.on("error", (error: NodeJS.ErrnoException) =>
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

function capitalize(text: string) {
  return text.charAt(0).toUpperCase() + text.slice(1);
}

// Whether `path` is somewhere inside `folder`, and not `folder` itself.
function inside(path: string, folder: string) {
  const rel = relative(folder, path);
  return rel !== "" && rel !== ".." && !rel.startsWith(`..${sep}`) && !isAbsolute(rel);
}
