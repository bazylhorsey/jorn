// Tests for `jorn codecs` (cli/codecs.ts), on the app in codecs/, copied to
// a temporary folder: the generated Elm compiles, elm-format leaves it as
// it is, and a model with every kind of type in it comes back the same
// from its JSON; the TypeScript types fit that JSON; --check passes until
// a file changes; files it wrote for types that are gone are removed; and
// the mistakes it should stop at.
//
// Usage: node cli/test/codecs.ts
// Needs `npm install` at the repository's root, or elm, elm-format and tsc
// on the PATH.

import { execFileSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { cp, mkdir, mkdtemp, readdir, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { codecs } from "../codecs.ts";

const jorn = fileURLToPath(new URL("../../", import.meta.url));
const tool = (name: string) => (existsSync(join(jorn, "node_modules", ".bin", name)) ? join(jorn, "node_modules", ".bin", name) : name);
const elm = tool("elm");
const elmVersion = execFileSync(elm, ["--version"], { encoding: "utf8" }).trim();

let failed = 0;
function check(condition: unknown, what: string, detail: unknown = {}) {
  if (!condition) {
    failed++;
    console.log(`FAILED: ${what}`, JSON.stringify(detail));
  }
}

async function fails(what: string, run: () => Promise<unknown>, start: string) {
  try {
    await run();
    check(false, what, "it didn't fail");
  } catch (error) {
    check((error as Error).message.startsWith(start), what, (error as Error).message);
  }
}

const quiet = { info() {}, warn() {} };
const project = await mkdtemp(join(tmpdir(), "jorn-codecs-test-"));
await cp(fileURLToPath(new URL("./codecs/", import.meta.url)), project, { recursive: true });
const elmJson = (sources: string[]) =>
  JSON.stringify({
    type: "application",
    "source-directories": sources,
    "elm-version": elmVersion,
    dependencies: { direct: { "elm/core": "1.0.5", "elm/json": "1.1.3", "elm/time": "1.0.0", "elm/url": "1.0.0" }, indirect: {} },
    "test-dependencies": { direct: {}, indirect: {} },
  });
await writeFile(join(project, "elm.json"), elmJson(["src", "generated"]));

// Elm downloads the packages the first time it compiles, and jorn codecs
// reads package types, like Url.Url, from there. elm make needs every
// source directory to be there.
await mkdir(join(project, "generated"));
execFileSync(elm, ["make", "src/Main.elm", "--output=/dev/null"], { cwd: project, stdio: "ignore" });

const first = await codecs({ types: ["Main.Model"], cwd: project, log: quiet });
check(
  JSON.stringify(first.written) ===
    JSON.stringify(["generated/Codecs/Main.elm", "generated/Codecs/Shared.elm", "generated/Codecs/Url.elm", "generated/codecs.d.ts"]),
  "writes a module for each module with types the model reaches, and the TypeScript",
  first,
);

// The generated Elm is as elm-format would write it.
for (const name of await readdir(join(project, "generated", "Codecs"))) {
  const text = readFileSync(join(project, "generated", "Codecs", name), "utf8");
  const formatted = execFileSync(tool("elm-format"), ["--stdin", "--elm-version=0.19"], { input: text, encoding: "utf8" });
  check(formatted === text, `elm-format leaves ${name} as it is`);
}

// A model with every kind of type comes back the same.
execFileSync(elm, ["make", "src/RoundTrip.elm", "--optimize", "--output=build/roundtrip.js"], { cwd: project, stdio: "ignore" });
const scope: any = {};
new Function(readFileSync(join(project, "build", "roundtrip.js"), "utf8")).call(scope);
const report = await new Promise<string>((resolve) => scope.Elm.RoundTrip.init().ports.out.subscribe(resolve));
check(report.startsWith("SAME "), "the model comes back the same from its JSON", report);
const json = JSON.parse(report.slice(5));
check(json.user.height === "Infinity", "a Float that isn't finite is a string", json.user.height);
check(JSON.stringify(json.user.deep) === "[null]", "Just Nothing is [null]", json.user.deep);
check(json.user.nickname === null, "Nothing is null", json.user.nickname);
check(JSON.stringify(json.user.byId) === '[[2,"two"]]', "a Dict with other keys is pairs", json.user.byId);
check(JSON.stringify(json.user.favorite) === '["Rgb",1,2,3]', "a constructor is an array", json.user.favorite);
check(JSON.stringify(json.status) === '["Away","lunch"]', "with its arguments", json.status);

// The TypeScript fits.
await cp(fileURLToPath(new URL("./codecs/check.ts", import.meta.url)), join(project, "check.ts"));
try {
  execFileSync(tool("tsc"), ["--noEmit", "--strict", "--allowImportingTsExtensions", "--module", "nodenext", "check.ts"], {
    cwd: project,
    encoding: "utf8",
  });
} catch (error) {
  check(false, "the TypeScript types fit the JSON", (error as { stdout: string }).stdout);
}

// --check, and writing nothing when nothing changed.
const again = await codecs({ types: ["Main.Model"], cwd: project, log: quiet });
check(again.written.length === 0 && again.removed.length === 0, "writes nothing when nothing changed", again);
await codecs({ types: ["Main.Model"], check: true, cwd: project, log: quiet });
await writeFile(join(project, "generated", "Codecs", "Url.elm"), "module Codecs.Url exposing (..)\n-- Generated by jorn codecs\n");
await fails(
  "--check fails when a file differs",
  () => codecs({ types: ["Main.Model"], check: true, cwd: project, log: quiet }),
  "The generated codecs are out of date. Run jorn codecs to update generated/Codecs/Url.elm.",
);

// Codecs for types that are gone go too, and nothing else does.
await writeFile(join(project, "generated", "Codecs", "Mine.elm"), "module Codecs.Mine exposing (x)\n\nx = 1\n");
const fewer = await codecs({ types: ["Shared.Color"], cwd: project, log: quiet });
check(
  JSON.stringify(fewer.removed) === JSON.stringify(["generated/Codecs/Main.elm", "generated/Codecs/Url.elm"]),
  "removes the codecs it wrote that aren't wanted",
  fewer,
);
check(existsSync(join(project, "generated", "Codecs", "Mine.elm")), "and leaves a file it didn't write");

// The jorn command, with the types from package.json.
await writeFile(join(project, "package.json"), JSON.stringify({ jorn: { codecs: ["Shared.Color"] } }));
const runtime = "Deno" in globalThis ? [process.execPath, "run", "-A"] : [process.execPath];
try {
  execFileSync(runtime[0], [...runtime.slice(1), join(jorn, "cli", "jorn.ts"), "codecs", "--check"], { cwd: project, encoding: "utf8", stdio: "pipe" });
} catch (error) {
  check(false, "jorn codecs --check reads the types from package.json", (error as { stderr: string }).stderr);
}

// Mistakes.
await fails("needs types", () => codecs({ cwd: project, log: quiet }), "jorn codecs needs types to write codecs for");
await fails("a type that isn't there", () => codecs({ types: ["Bad.Model"], cwd: project, log: quiet }), "There's no module Bad.Model");
await writeFile(
  join(project, "src", "Bad.elm"),
  "module Bad exposing (Model)\n\n\ntype alias Model =\n    { form : { onSave : String -> Int } }\n",
);
await fails(
  "a function in the model",
  () => codecs({ types: ["Bad.Model"], cwd: project, log: quiet }),
  "Bad.Model → .form → .onSave is a function, and functions can't be encoded.",
);
await writeFile(join(project, "elm.json"), elmJson(["src"]));
await fails(
  "generated has to be a source directory",
  () => codecs({ types: ["Main.Model"], cwd: project, log: quiet }),
  'Add "generated" to source-directories in elm.json',
);
await fails("needs an elm.json", () => codecs({ types: ["Main.Model"], cwd: tmpdir(), log: quiet }), "There's no elm.json in");

if (failed) {
  console.log(`${failed} failed`);
  process.exit(1);
}
console.log("All codecs tests passed.");
