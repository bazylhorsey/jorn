// Tests for `jorn codecs` (cli/codecs.ts), on the app in codecs/, copied to
// a temporary folder: the generated Elm compiles, elm-format leaves it as
// it is, and a model with every kind of type in it comes back the same
// from its JSON; the TypeScript types fit that JSON; --check passes until
// a file changes; files it wrote for types that are gone are removed; and
// the mistakes it should stop at. Then versions of the model, with
// --migrations: three of them, the migrations it writes between them,
// filled in, and the model saved by the first read by the third.
//
// Usage: node cli/test/codecs.ts
// Needs `npm install` at the repository's root, or elm, elm-format and tsc
// on the PATH.

import { execFileSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { cp, mkdir, mkdtemp, readdir, readFile, rename, writeFile } from "node:fs/promises";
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
const saved = report.slice(5);
const json = JSON.parse(saved);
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

// ---- Versions of the model ---------------------------------------------------

await writeFile(join(project, "elm.json"), elmJson(["src", "generated", "migrations"]));
await mkdir(join(project, "migrations"));
const warnings: string[] = [];
const noting = { info() {}, warn: (line: string) => warnings.push(line) };
const versions = (more: { newVersion?: boolean; check?: boolean } = {}) =>
  codecs({ migrations: "Main.Model", cwd: project, log: noting, ...more });

/** Every file under migrations/, with its text. */
async function migrations(dir = join(project, "migrations"), path = ""): Promise<Record<string, string>> {
  const found: Record<string, string> = {};
  for (const entry of (await readdir(dir, { withFileTypes: true })).sort((a, b) => (a.name < b.name ? -1 : 1))) {
    if (entry.isDirectory()) Object.assign(found, await migrations(join(dir, entry.name), path + entry.name + "/"));
    else found[path + entry.name] = await readFile(join(dir, entry.name), "utf8");
  }
  return found;
}

/** Change a file of the app, checking that what's changed is there. */
async function change(file: string, changes: [string, string][]) {
  let text = await readFile(join(project, file), "utf8");
  for (const [from, to] of changes) {
    check(text.includes(from), `${file} has ${from}`);
    text = text.replace(from, to);
  }
  await writeFile(join(project, file), text);
}

/** The model a saved one comes back as, read by Codecs.Migrations, or the problem. */
function migrate(model: string): Promise<string> {
  execFileSync(elm, ["make", "src/Migrate.elm", "--optimize", "--output=build/migrate.js"], { cwd: project, stdio: "pipe" });
  const scope: any = {};
  new Function(readFileSync(join(project, "build", "migrate.js"), "utf8")).call(scope);
  return new Promise((resolve) => scope.Elm.Migrate.init({ flags: model }).ports.out.subscribe(resolve));
}

function formatted(files: Record<string, string>) {
  for (const [name, text] of Object.entries(files)) {
    const again = execFileSync(tool("elm-format"), ["--stdin", "--elm-version=0.19"], { input: text, encoding: "utf8" });
    check(again === text, `elm-format leaves migrations/${name} as it is`);
  }
}

// Before there's a version, it says so, and the model is saved as version 1.
const before = await versions();
check(before.saved === null && Object.keys(await migrations()).length === 0, "saves no version until asked", before);
check(warnings.some((line) => line.includes("Main.Model has no saved version yet.")), "and says it has none", warnings);
await fails("--check fails until there's a version", () => versions({ check: true }), "Main.Model has no saved version yet.");
const unversioned = await migrate(saved);
check(unversioned === JSON.stringify({ version: 1, model: json }), "reads a model saved before there were versions as the version this code saves", unversioned);

// Version 1.
const v1 = await versions({ newVersion: true });
check(
  v1.saved === 1 && JSON.stringify(v1.versions) === JSON.stringify(["migrations/V1/Main.elm", "migrations/V1/Shared.elm"]),
  "saves version 1 as a copy of the types the model reaches, module by module",
  v1,
);
formatted(await migrations());
await versions({ check: true });
check((await migrate(saved)) === JSON.stringify({ version: 1, model: json }), "reads a model saved before there were versions as version 1");
const unchanged = await versions({ newVersion: true });
check(unchanged.saved === null && unchanged.versions.length === 0, "saves no new version of a model that hasn't changed", unchanged);

// Version 2: a field changes type, one's new and one's gone, a constructor
// takes another value, and a type variable is given another type.
await change("src/Shared.elm", [
  ["    , nickname : Maybe String\n", "    , nickname : String\n    , email : String\n"],
  ["    , unit : ()\n", ""],
  ["    | Rgb Int Int Int\n", "    | Rgb Int Int Int\n    | Blue\n"],
  ["    | Labelled { label : String, shape : Shape a }\n", "    | Labelled { label : String, shape : Shape a }\n    | Square a\n"],
  ["shape : Shape Float, empty : {}, maybeVar : Maybe (Pair (Maybe Int)) }", "shape : Shape Int, empty : {}, maybeVar : Maybe (Pair (Maybe Int)), colors : Dict Int (List Color) }"],
  ["    | Away String\n", "    | Away String Int\n"],
]);
await change("src/Main.elm", [["status : Status }", "status : Status, statuses : List ( Status, Maybe Color ) }"]]);
warnings.length = 0;
const changed = await versions();
check(changed.saved === null && warnings.some((line) => line.includes("Main.Model has changed since version 1.")), "says the model changed since version 1", warnings);
await fails("and --check fails", () => versions({ check: true }), "Main.Model has changed since version 1. Before you deploy it, run jorn codecs --new-version to save version 2");
const unread = await migrate(saved);
check(unread.includes("Saved before Main.Model had versions"), "a model saved by an older version isn't read until there's a new one", unread);

warnings.length = 0;
const v2 = await versions({ newVersion: true });
check(
  v2.saved === 2 &&
    JSON.stringify(v2.versions) === JSON.stringify(["migrations/V2/Main.elm", "migrations/V2/Shared.elm", "migrations/V1ToV2.elm"]),
  "saves version 2, and a migration from version 1",
  v2,
);
check(warnings.some((line) => line.includes("migrations/V1ToV2.elm has 6 Debug.todo left to fill in.")), "and says how many Debug.todo it has", warnings);
const scaffold = (await migrations())["V1ToV2.elm"];
for (const piece of [
  "migrate : V1.Main.Model -> V2.Main.Model",
  '    , settings = migrateSettings old.settings\n    , status = migrateStatus old.status\n    , statuses = Debug.todo "Main.Model.statuses is new: give it a value"',
  '    , nickname = Debug.todo "Shared.User.nickname was Maybe String, is String now"',
  "    , deep = old.deep\n",
  "    , favorite = migrateColor old.favorite\n",
  "        V1.Shared.Node a0 a1 ->\n            V2.Shared.Node a0 (List.map migrateTree a1)",
  '        V1.Shared.Away _ ->\n            Debug.todo "Shared.Status.Away took 1 value, takes 2 values now"',
]) {
  check(scaffold.includes(piece), `the migration has ${piece}`, scaffold);
}
formatted(await migrations());
execFileSync(elm, ["make", "src/Main.elm", "migrations/V1ToV2.elm", "--output=/dev/null"], { cwd: project, stdio: "pipe" });
await fails("--check fails until every Debug.todo is gone", () => versions({ check: true }), "migrations/V1ToV2.elm has 6 Debug.todo left to fill in.");

await change("migrations/V1ToV2.elm", [
  ["import V1.Main\n", "import Dict\nimport V1.Main\n"],
  ['Debug.todo "Main.Model.statuses is new: give it a value"', "[ ( migrateStatus old.status, Just V2.Shared.Blue ) ]"],
  ['Debug.todo "Shared.User.nickname was Maybe String, is String now"', 'Maybe.withDefault "none" old.nickname'],
  ['Debug.todo "Shared.User.email is new: give it a value"', '"ada@example.com"'],
  ['Debug.todo "Shared.Settings.shape was Shape Float, is Shape Int now"', "V2.Shared.Square 2"],
  ['Debug.todo "Shared.Settings.colors is new: give it a value"', "Dict.fromList [ ( 1, [ V2.Shared.Red ] ) ]"],
  ['V1.Shared.Away _ ->\n            Debug.todo "Shared.Status.Away took 1 value, takes 2 values now"', "V1.Shared.Away reason ->\n            V2.Shared.Away reason 0"],
]);
await versions({ check: true });
const asSecond = JSON.parse(await migrate(saved));
check(asSecond.version === 2, "reads version 1 as version 2", asSecond);
check(asSecond.model.user.nickname === "none" && asSecond.model.user.email === "ada@example.com" && !("unit" in asSecond.model.user), "through the migration", asSecond.model.user);
check(JSON.stringify(asSecond.model.status) === '["Away","lunch",0]', "constructors and all", asSecond.model.status);
check(JSON.stringify(asSecond.model.statuses) === '[[["Away","lunch",0],["Blue"]]]', "with the migration's own functions", asSecond.model.statuses);
check(JSON.stringify(asSecond.model.tree) === JSON.stringify(json.tree), "and what didn't change is the same", asSecond.model.tree);
check((await migrate(JSON.stringify({ version: 1, model: json }))) === JSON.stringify(asSecond), "as it does saved with its version");

// Version 3, and a model saved by version 1 or 2 read by it.
await change("src/Main.elm", [["statuses : List ( Status, Maybe Color ) }", "statuses : List ( Status, Maybe Color ), count : Int }"]]);
const v3 = await versions({ newVersion: true });
check(
  v3.saved === 3 &&
    JSON.stringify(v3.versions) === JSON.stringify(["migrations/V3/Main.elm", "migrations/V3/Shared.elm", "migrations/V2ToV3.elm"]),
  "saves version 3, a whole copy again",
  v3,
);
await change("migrations/V2ToV3.elm", [['Debug.todo "Main.Model.count is new: give it a value"', "7"]]);
await versions({ check: true });
const fromFirst = JSON.parse(await migrate(saved));
check(fromFirst.version === 3 && fromFirst.model.count === 7 && fromFirst.model.user.email === "ada@example.com", "reads version 1 through both migrations", fromFirst);
check((await migrate(JSON.stringify(asSecond))) === JSON.stringify(fromFirst), "and version 2 through the second");
const unknown = await migrate('{"version":9,"model":{}}');
check(unknown.includes("Saved by version 9 of Main.Model, and this code reads versions 1 to 3."), "and says which versions it reads", unknown);

// A migration that's missing.
await rename(join(project, "migrations", "V1ToV2.elm"), join(project, "build", "V1ToV2.elm"));
await fails("needs a migration between each version and the next", () => versions(), "There's no migration V1ToV2 in migrations/");
await rename(join(project, "build", "V1ToV2.elm"), join(project, "migrations", "V1ToV2.elm"));
await writeFile(join(project, "elm.json"), elmJson(["src", "generated"]));
await fails("migrations has to be a source directory", () => versions(), 'Add "migrations" to source-directories in elm.json');
await writeFile(join(project, "elm.json"), elmJson(["src", "generated"]));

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
