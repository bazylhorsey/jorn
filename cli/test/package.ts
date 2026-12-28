// Tests the package a release attaches, from `npm run package`, the way a
// project uses it: installed from its tarball into a copy of examples/site,
// where everything it exports loads as JavaScript, TypeScript finds its
// types, and its jorn command builds the site. Then checks what the same
// release publishes as an Elm package: its version is this one, and every
// value it exposes has docs.
//
// Usage: node cli/test/package.ts
// Package first, at the repository's root: npm run package
// Needs elm, from `npm install` at the repository's root.

import { execFileSync } from "node:child_process";
import { cp, mkdtemp, readdir, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const jorn = fileURLToPath(new URL("../../", import.meta.url));
const { version } = JSON.parse(await readFile(join(jorn, "package.json"), "utf8"));
const tarball = join(jorn, `jorn-${version}.tgz`);

let failed = 0;
function check(condition, what, detail = {}) {
  if (!condition) {
    failed++;
    console.log(`FAILED: ${what}`, JSON.stringify(detail).slice(0, 500));
  }
}

const project = await mkdtemp(join(tmpdir(), "jorn-package-test-"));
await cp(join(jorn, "examples/site"), project, {
  recursive: true,
  filter: (path) => !/[/\\](build|elm-stuff|tests|package\.json)$/.test(path),
});
const elmJson = JSON.parse(await readFile(join(project, "elm.json"), "utf8"));
elmJson["source-directories"] = ["src", join(jorn, "src")];
await writeFile(join(project, "elm.json"), JSON.stringify(elmJson, null, 4));
await writeFile(join(project, "package.json"), JSON.stringify({ private: true, type: "module" }));

const run = (command, args) => execFileSync(command, args, { cwd: project, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] });
run("npm", ["install", "--no-audit", "--no-fund", tarball]);
const installed = join(project, "node_modules/jorn");

// Node won't strip types from a file under node_modules, so the package is
// JavaScript, with declarations next to it.
const files = (await readdir(installed, { recursive: true })).filter((file) => /\.[cm]?[jt]s$/.test(file)).sort();
check(files.every((file) => file.endsWith(".js") || file.endsWith(".d.ts")), "the package has no TypeScript for Node to run", { files });
for (const file of ["client/jorn.js", "client/jorn.d.ts", "server/jorn.js", "server/jorn.d.ts", "cli/jorn.js"]) {
  check(files.includes(file), `the package has ${file}`, { files });
}

// The package carries Jorn's license and Lustre's, and so does jorn.js, which
// each release also attaches on its own.
for (const file of ["LICENSE", "client/jorn.js"]) {
  const text = await readFile(join(installed, file), "utf8");
  check(
    text.includes("Copyright (c) 2026, Bazyl Horsey") && text.includes("Copyright 2022 Hayleigh Thompson") && text.includes("THE SOFTWARE IS PROVIDED \"AS IS\""),
    `${file} carries both licenses`,
  );
}

// The jorn command's compiled Elm has other packages' code in it, so their
// licenses come with it.
const licenses = await readFile(join(installed, "cli/LICENSES"), "utf8");
const { direct, indirect } = JSON.parse(await readFile(join(jorn, "cli/elm/elm.json"), "utf8")).dependencies;
const unlicensed = Object.keys({ ...direct, ...indirect }).filter((name) => !licenses.includes(`\n${name} (https://github.com/${name})\n`));
check(unlicensed.length === 0, "cli/LICENSES has the license of every Elm package the command is made with", { unlicensed });

// Each entry point loads, and exports what it should.
await writeFile(
  join(project, "load.js"),
  `const names = {};
for (const entry of ["client", "server", "build", "codecs", "dev"]) names[entry] = Object.keys(await import("jorn/" + entry)).sort();
console.log(JSON.stringify(names));
`,
);
const exported = JSON.parse(run("node", ["load.js"]));
const expected = {
  client: ["connect", "defineServerComponent", "register", "start", "stream"],
  server: ["XMLHttpRequest", "attach", "fileSnapshots", "render", "session"],
  build: ["build", "patcher"],
  codecs: ["codecs", "generated"],
  dev: ["dev"],
};
check(JSON.stringify(exported) === JSON.stringify(expected), "every entry point loads, with its exports", { exported });

// TypeScript finds the types through the same names.
await writeFile(
  join(project, "use.ts"),
  `import { start, type Program } from "jorn/client";
import { attach, render } from "jorn/server";
import { build } from "jorn/build";
import { createServer } from "node:http";

const program: Program = { init: () => ({}) };
const sessions: number = attach(createServer(), { path: "/app", program }).sessions;
const page: Promise<{ html: string; title?: string }> = render(program, { flags: 1 });
const pages: Promise<number> = build({ minify: true }).then((result) => result.pages.length);
export { start, sessions, page, pages };
`,
);
await writeFile(
  join(project, "tsconfig.json"),
  JSON.stringify({
    compilerOptions: { module: "nodenext", target: "es2023", lib: ["es2023", "dom"], strict: true, noEmit: true, types: ["node"], typeRoots: [join(jorn, "node_modules/@types")] },
    files: ["use.ts"],
  }),
);
let typeErrors = "";
try {
  execFileSync(join(jorn, "node_modules/.bin/tsc"), ["-p", project], { encoding: "utf8" });
} catch (error) {
  typeErrors = error.stdout || error.message;
}
check(typeErrors === "", "TypeScript finds the package's types", { typeErrors });

// The jorn command builds the site, with the patcher the package has.
const elm = join(jorn, "node_modules/.bin/elm");
let output = "";
try {
  output = run(join(project, "node_modules/.bin/jorn"), ["build", "--elm", elm]);
} catch (error) {
  output = `${error.stdout}${error.stderr}`;
}
check(/^Built \d+ pages/m.test(output), "the jorn command builds the site", { output });
const page = await readFile(join(project, "build/index.html"), "utf8").catch(() => "");
check(page.includes("<h1>Posts</h1>"), "with its pages", { page: page.slice(0, 200) });
const built = await readFile(join(project, "build/jorn.js"), "utf8").catch(() => "");
check(built !== "" && built === (await readFile(join(installed, "client/jorn.js"), "utf8")), "and the package's own jorn.js");

// The Elm package. jorn.js and the Elm runtime speak one protocol, so a
// release gives both the same version, from one tag.
const elmPackage = JSON.parse(await readFile(join(jorn, "elm.json"), "utf8"));
check(elmPackage.version === version, "elm.json has package.json's version", { elm: elmPackage.version, npm: version });
const docsFile = join(project, "docs.json");
execFileSync(elm, ["make", `--docs=${docsFile}`], { cwd: jorn, stdio: "ignore" });
const docs = JSON.parse(await readFile(docsFile, "utf8"));
const undocumented = docs.flatMap((module) =>
  [...module.values, ...module.aliases, ...module.unions, ...module.binops].filter((value) => value.comment.trim() === "").map((value) => `${module.name}.${value.name}`),
);
check(undocumented.length === 0, "every value the Elm package exposes has docs", { undocumented });
const withoutExample = docs.filter((module) => !/^ {4}\S/m.test(module.comment)).map((module) => module.name);
check(withoutExample.length === 0, "every module of the Elm package shows an example", { withoutExample });

await rm(project, { recursive: true, force: true });

if (failed > 0) {
  console.log(`${failed} check(s) failed`);
  process.exit(1);
}
console.log(`The jorn-${version} package installs as JavaScript with types, and its jorn command builds a site. The Elm package has the same version, and docs for everything it exposes.`);
