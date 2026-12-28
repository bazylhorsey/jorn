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
// HTML with the hashes in their URLs. Checking what the site sends, finding
// files that would collide and planning where each goes is the command's
// Elm side (cli/worker.ts). What's left here is what needs a computer:
// reading folders, compiling, minifying, hashing and writing. Everything is checked before anything is written, and
// the site is put together in a folder next to `out`, which only replaces
// `out` once it's whole. A build that fails leaves the last one where it was.
//
// A stylesheet that imports Tailwind CSS is built with the Tailwind CLI on
// its way into the site, so it holds the classes the views use. A script
// the site compiles from TypeScript has its types taken out, as jorn.js
// does, and the hashes of the site's files added to the URLs it quotes, as
// a page's inline scripts do.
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
import { codecs } from "./codecs.ts";
import { ask, elmMake, findTool } from "./worker.ts";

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
  /** Types to write codecs for first, as `jorn codecs` would. */
  codecs?: string[];
  /** A model whose versions to write codecs for first, as `jorn codecs` would. */
  migrations?: string;
  cwd?: string;
  log?: Log;
};

/** The pages, rendered, the second time the site ran. */
type Rendered = { pages: { to: string[]; html: string }[]; warnings: string[] };

/**
 * One file of the site: copied, compiled, written, or jorn.js. `scan` says
 * whether it can import from jorn.js, and `typescript` that a source to
 * compile is TypeScript rather than Elm.
 */
type Step = { to: string[]; scan: boolean } & ({ copy: string; file: string[] } | { compile: string; typescript?: true } | { text: string } | { patcher: true });

/** Where each file goes, from the command's Elm side, and the path the site is served from. */
type Plan = { steps: Step[]; pages: string[][]; base: string; summary: string };

/**
 * Build the site that `site`, a Jorn.Static program, describes into `out`.
 * Paths are relative to `cwd`, which has the elm.json the site compiles
 * with. `elm` is the command to compile with: by default the one npm
 * installed here or in a folder above, or else `elm`.
 *
 * A source to compile that ends in `.ts` or `.mts` is TypeScript: its
 * types are taken out, as jorn.js's are, so it may only use TypeScript that
 * adds types to JavaScript, not enums or namespaces. Its quoted paths from
 * the root, like `"/jorn.js"` in an import, get the hashes pages' URLs get.
 *
 * With `minify`, the scripts Jorn writes, each compiled Elm program or
 * TypeScript module and jorn.js, are minified with terser, found the same
 * way as elm, or given as `terser`. Hashes are taken after, from the files as they're served.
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
 * With `codecs` or `migrations`, it writes the codecs for those types first,
 * as `jorn codecs` does (see codecs.ts), so the site compiles with them up to
 * date. It doesn't save a new version of the model: that's for `jorn codecs
 * --new-version`.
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
  codecs: codecTypes = [],
  migrations,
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
  if (codecTypes.length || migrations) await codecs({ types: codecTypes, migrations, cwd, log });

  const program = await compileSite(elmCommand, cwd, site, log);
  const described = await program.run(undefined);
  const plan = await planSite(site, described, cwd, outDir, out);
  const render = async (hashes: Record<string, string>) => ask<Rendered>({ ask: "pages", site, message: await program.run({ hashes }) });

  // jorn.js, and with --minify, only what the site imports from it. That
  // doesn't depend on the hashes, so the pages without them can say, before
  // jorn.js is written and hashed.
  let patcherText = await patcher();
  if (minify) {
    const files = (await render({})).pages.map(({ to, html }) => ({ to, text: html }));
    for (const step of plan.steps) {
      if (step.scan) files.push({ to: step.to, text: await scanned(cwd, step) });
    }
    const trimmed = await ask<{ text: string; note: string }>({ ask: "trim", patcher: patcherText, files });
    patcherText = trimmed.text;
    log.info(`Minifying /jorn.js ${trimmed.note}`);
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
        const from = source(cwd, step);
        if (await importsTailwind(from)) {
          log.info(`Building ${relative(cwd, from)} with Tailwind to /${step.to.join("/")}${minify ? ", minified" : ""}`);
          await tailwindBuild(tailwindCommand, cwd, from, target, minify, relative(cwd, from));
        } else {
          await copyFile(from, target);
        }
      } else if ("compile" in step && step.typescript) {
        log.info(`Compiling ${step.compile} to /${step.to.join("/")}${minify ? ", minified" : ""}`);
        await writeFile(target, await stripTypes(await readFile(resolve(cwd, step.compile), "utf8"), step.compile));
        if (minify) await minifyScript(terserCommand, target, ["--module", "--compress", "--mangle"]);
      } else if ("compile" in step) {
        log.info(`Compiling ${step.compile} to /${step.to.join("/")}${minify ? ", minified" : ""}`);
        await elmMake(elmCommand, cwd, step.compile, target);
        if (minify) await minifyScript(terserCommand, target, ["--compress", elmCompress, "--mangle"]);
        await writeFile(target, elmNotice + (await readFile(target, "utf8")));
      } else if ("patcher" in step) {
        await writeFile(target, patcherText);
        if (minify) await minifyScript(terserCommand, target, ["--module", "--compress", "--mangle"]);
        await writeFile(target, withNotice(await readFile(target, "utf8"), patcherText));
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
      }
    }

    // The site decides which of its files' URLs get their hash.
    const hashes: Record<string, string> = {};
    for (const step of plan.steps) hashes[step.to.join("/")] = hash(await readFile(join(partial, ...step.to)));

    // Scripts compiled from TypeScript get the hashes in their URLs too,
    // then a hash of their own, as they're served.
    const stampWarnings: string[] = [];
    for (const step of plan.steps) {
      if (!("compile" in step && step.typescript)) continue;
      const name = step.to.join("/");
      const target = join(partial, ...step.to);
      const stamped = await ask<{ text: string; missing: string[] }>({ ask: "stamp", base: plan.base, hashes, text: await readFile(target, "utf8") });
      await writeFile(target, stamped.text);
      hashes[name] = hash(await readFile(target));
      const servedFrom = plan.base === "/" ? "" : `, which is served from ${plan.base}`;
      for (const ref of stamped.missing) stampWarnings.push(`${name} refers to ${ref}, which isn't in the site${servedFrom}.`);
    }

    const rendered = await render(hashes);
    for (const page of rendered.pages) {
      const target = join(partial, ...page.to);
      await mkdir(dirname(target), { recursive: true });
      await writeFile(target, page.html);
    }
    warnings = [...stampWarnings, ...rendered.warnings];

    await rm(outDir, { recursive: true, force: true });
    await rename(partial, outDir);
  } catch (error) {
    await rm(partial, { recursive: true, force: true });
    throw error;
  }

  for (const warning of warnings) log.warn(`Warning: ${warning}`);
  log.info(`Built ${plan.summary} in ${relative(cwd, outDir)}`);
  const pages = plan.pages.map((page) => page.join("/"));
  return { pages, files: [...plan.steps.map((step) => step.to.join("/")), ...pages], warnings };
}

/**
 * The browser patcher, `jorn.js`, as the page loads it: the file a release
 * comes with, or else client/jorn.ts with its types taken out. Positions
 * stay where they were in the TypeScript, so errors point at the same lines.
 */
export async function patcher(): Promise<string> {
  if (existsSync(patcherScript)) return readFile(patcherScript, "utf8");
  const typescript = await readFile(patcherSource, "utf8");
  return withNotice(await stripTypes(typescript, "client/jorn.ts"), typescript);
}

// The comment at the top of jorn.js, with the licenses it's under. Every copy
// has to carry it, and Bun's transpiler and minifiers can take comments out.
const NOTICE = /^\/\*![^]*?\*\/\n/;

function withNotice(script: string, original: string): string {
  const notice = NOTICE.exec(original)?.[0];
  if (!notice) throw new Error("jorn.js has lost its license notice.");
  if (NOTICE.exec(script)?.[0] === notice) return script;
  return notice + script.replace(notice.trimEnd(), "").trimStart();
}

// elm make takes comments out too, so a compiled app says what it's under
// here. Every site has jorn.js, which has the licenses in full.
const elmNotice = `/*! Includes Jorn, copyright (c) 2026 Bazyl Horsey, BSD-3-Clause, and code derived from Lustre, copyright 2022 Hayleigh Thompson, MIT. The licenses are at the top of jorn.js. */
`;

/**
 * TypeScript as JavaScript, with its types taken out. Positions stay where
 * they were, so errors point at the same lines. `name` says which file, for
 * the error when it can't be done.
 */
async function stripTypes(source: string, name: string): Promise<string> {
  // Node and Deno take the types out with stripTypeScriptTypes. Bun doesn't
  // have it, but its transpiler does the same.
  const strip = (nodeModule as { stripTypeScriptTypes?: (code: string) => string }).stripTypeScriptTypes;
  if (!strip) {
    const { Bun } = globalThis as { Bun?: { Transpiler: new (options: { loader: "ts" }) => { transformSync(code: string): string } } };
    if (!Bun) throw new Error(`Jorn: ${name} needs its types taken out, which takes Node 22.13 or newer, Deno or Bun`);
    return new Bun.Transpiler({ loader: "ts" }).transformSync(source);
  }
  // Node calls this experimental, and says so the first time it's used.
  // That's meant for code it runs, and this only writes a file.
  const { emitWarning } = process;
  process.emitWarning = () => {};
  try {
    return strip(source);
  } catch (error) {
    throw new Error(`${name} can't have its types taken out: ${(error as Error).message}`);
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

// Ask the site's Elm side where each file goes, with what's on disk for
// each source the site copies or compiles.
async function planSite(site: string, described: unknown, cwd: string, outDir: string, out: string): Promise<Plan> {
  const sources = await ask<{ copies: string[]; compiles: string[] }>({ ask: "sources", site, message: described });
  const look = async (given: string, list: boolean) => {
    const from = resolve(cwd, given);
    const info = await stat(from).catch(() => null);
    const folder = info?.isDirectory() ?? false;
    return [
      given,
      {
        found: info !== null,
        folder,
        name: basename(from),
        files: list && folder ? await listFiles(from) : [],
        holdsOut: outDir === from || inside(outDir, from),
        inOut: inside(from, outDir),
      },
    ];
  };
  const copies = Object.fromEntries(await Promise.all(sources.copies.map((given) => look(given, true))));
  const compiles = Object.fromEntries(await Promise.all(sources.compiles.map((given) => look(given, false))));
  return ask<Plan>({ ask: "plan", site, out, message: described, copies, compiles });
}

// The file a step copies: the source, or a file in the source's folder.
function source(cwd: string, step: { copy: string; file: string[] }) {
  return join(resolve(cwd, step.copy), ...step.file);
}

// The text of a file that can import from jorn.js, to read what it imports:
// what's copied, a TypeScript source without its types, so an `import type`
// doesn't count, or what's written.
async function scanned(cwd: string, step: Step): Promise<string> {
  if ("copy" in step) return readFile(source(cwd, step), "utf8");
  if ("compile" in step) return stripTypes(await readFile(resolve(cwd, step.compile), "utf8"), step.compile);
  return (step as { text: string }).text;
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

// Whether `path` is somewhere inside `folder`, and not `folder` itself.
function inside(path: string, folder: string) {
  const rel = relative(folder, path);
  return rel !== "" && rel !== ".." && !rel.startsWith(`..${sep}`) && !isAbsolute(rel);
}
