// Tests for `jorn build` (cli/build.ts), with small sites in a project of
// their own in a temporary folder: where each kind of path and asset goes,
// the hashes in pages' URLs, a site served from a folder, replacing the last
// build, minifying, with only what the site imports from jorn.js, every
// mistake it should stop at without touching the last build, and
// stylesheets built with Tailwind.
//
// Usage: node cli/test/build.ts
// Needs `npm install` at the repository's root, or elm, terser and the
// Tailwind CLI on the PATH.

import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { createRequire } from "node:module";
import { existsSync, readFileSync } from "node:fs";
import { copyFile, mkdir, mkdtemp, readdir, rm, symlink, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { build, patcher as patcherScript } from "../build.ts";

const jorn = fileURLToPath(new URL("../../", import.meta.url));
const installed = join(jorn, "node_modules", ".bin", "elm");
const elm = existsSync(installed) ? installed : "elm";
// An application's elm.json names the compiler that builds it, exactly.
const elmVersion = execFileSync(elm, ["--version"], { encoding: "utf8" }).trim();
const installedTerser = join(jorn, "node_modules", ".bin", "terser");
const terser = existsSync(installedTerser) ? installedTerser : "terser";

let failed = 0;
function check(condition, what, detail = {}) {
  if (!condition) {
    failed++;
    console.log(`FAILED: ${what}`, JSON.stringify(detail));
  }
}

const project = await mkdtemp(join(tmpdir(), "jorn-build-test-"));
const out = join(project, "build");
const read = (path) => readFileSync(join(out, path), "utf8");
const version = (path) => createHash("sha256").update(readFileSync(join(out, path))).digest("hex").slice(0, 10);

async function file(path, contents) {
  await mkdir(dirname(join(project, path)), { recursive: true });
  await writeFile(join(project, path), contents);
}

await file(
  "elm.json",
  JSON.stringify({
    type: "application",
    "source-directories": ["src", join(jorn, "src")],
    "elm-version": elmVersion,
    dependencies: { direct: { "elm/core": "1.0.5", "elm/json": "1.1.3", "elm/url": "1.0.0" }, indirect: {} },
    "test-dependencies": { direct: {}, indirect: {} },
  }),
);
await file("assets/style.css", "body { color: red; }\n");
await file("assets/img/logo.svg", "<svg></svg>\n");
await file("single.txt", "one file\n");
await file("clash/index.html", "<p>not a page</p>\n");

// An app with URL routing. Its `record` has its ports in it, which a site
// can't use.
await file(
  "src/App.elm",
  String.raw`port module App exposing (main, record)

import Jorn
import Jorn.Effect as Effect
import Jorn.Navigation as Navigation
import Json.Encode exposing (Value)


port toJorn : Value -> Cmd msg


port fromJorn : (Value -> msg) -> Sub msg


record =
    { init = \_ _ _ -> ( (), Effect.none )
    , update = \_ model -> ( model, Effect.none )
    , view = \_ -> { title = "App", body = [] }
    , subscriptions = \_ -> Sub.none
    , onUrlRequest = \_ -> ()
    , onUrlChange = \_ -> ()
    , ports = { toJorn = toJorn, fromJorn = fromJorn }
    }


main : Jorn.Program () () ()
main =
    Navigation.application record
`,
);

// A site served from a folder of its domain, with every kind of page path
// and asset.
await file(
  "src/Good.elm",
  String.raw`port module Good exposing (main)

import Jorn.Attribute as Attr
import Jorn.Element as Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Static as Static
import Json.Encode exposing (Value)
import Url exposing (Url)


port toJorn : Value -> Cmd msg


main : Static.Program
main =
    Static.site toJorn
        { url = "https://you.github.io/project/"
        , pages =
            [ Static.page "/" home
            , Static.page "/a/b" show
            , Static.page "/x.html" show
            , Static.page "/caf%C3%A9/" show
            ]
        , assets =
            [ Static.copy "assets" "/"
            , Static.copy "single.txt" "/docs/"
            , Static.copy "single.txt" "/renamed.txt"
            , Static.compile "src/App.elm" "/app.js"
            , Static.file "/robots.txt" "User-agent: *\nAllow: /\n"
            ]
        }


home : Url -> Element msg
home _ =
    Html.html []
        [ Html.head []
            [ Html.link [ Attr.rel "stylesheet", Attr.href "/project/style.css" ]
            , Html.link [ Attr.rel "stylesheet", Attr.href "/style.css" ]
            ]
        , Html.body []
            [ Html.p [] [ Element.text "\"/project/app.js\"" ]
            , Html.script [ Attr.src "/project/app.js" ] []
            , Html.script [ Attr.src "/project/missing.js" ] []
            , Html.script [ Attr.type_ "module" ] [ Element.text "import '/project/app.js'; const logo = \"/project/img/logo.svg\";" ]
            , Html.a [ Attr.href "https://example.com/project/app.js" ] [ Element.text "elsewhere" ]
            ]
        ]


show : Url -> Element msg
show url =
    Html.html [] [ Html.body [] [ Html.p [] [ Element.text (Url.toString url) ] ] ]
`,
);

const result = await build({ cwd: project, site: "src/Good.elm", elm, log: { info() {}, warn() {} } });

const files = [
  "index.html",
  "a/b/index.html",
  "x.html",
  "café/index.html",
  "style.css",
  "img/logo.svg",
  "docs/single.txt",
  "renamed.txt",
  "app.js",
  "robots.txt",
  "jorn.js",
];
for (const path of files) check(existsSync(join(out, path)), `the site has ${path}`);
check(
  JSON.stringify([...result.files].sort()) === JSON.stringify([...files].sort()),
  "build lists every file it wrote",
  { files: result.files },
);
check(
  JSON.stringify(result.pages) === JSON.stringify(["index.html", "a/b/index.html", "x.html", "café/index.html"]),
  "build lists the pages",
  { pages: result.pages },
);
check(read("img/logo.svg") === "<svg></svg>\n", "a folder's files are copied with their folders");
check(read("docs/single.txt") === "one file\n", "a file copied to a folder keeps its name");
check(read("robots.txt") === "User-agent: *\nAllow: /\n", "a file's text is written as it is");
check(read("jorn.js") === (await patcherScript()), "jorn.js is client/jorn.ts without its types");

check(read("a/b/index.html").includes("<p>https://you.github.io/project/a/b</p>"), "a page gets its URL, in the site's folder", {
  html: read("a/b/index.html"),
});
check(read("x.html").includes("<p>https://you.github.io/project/x.html</p>"), "a page ending in .html is that file");
check(read("café/index.html").includes("<p>https://you.github.io/project/caf%C3%A9/</p>"), "an escaped path is written to the file it names");

const home = read("index.html");
for (const [ref, what] of [
  [`href="/project/style.css?v=${version("style.css")}"`, "a stylesheet's URL gets its hash"],
  [`src="/project/app.js?v=${version("app.js")}"`, "a script's URL gets its hash"],
  [`import '/project/app.js?v=${version("app.js")}'`, "so does a string in an inline script"],
  [`"/project/img/logo.svg"`, "an image keeps its URL"],
  [`<p>"/project/app.js"</p>`, "text outside scripts is left alone"],
  [`href="https://example.com/project/app.js"`, "another site's URL is left alone"],
  [`src="/project/missing.js"`, "a script the site doesn't have is left alone"],
  [`href="/style.css"`, "a URL outside the site's folder is left alone"],
]) {
  check(home.includes(ref), what, { ref, home });
}
check(
  result.warnings.some((warning) => warning.includes("/project/missing.js")),
  "a script the site doesn't have is a warning",
  { warnings: result.warnings },
);
check(
  result.warnings.some((warning) => warning.includes("/style.css,") && warning.includes("served from /project/")),
  "so is a stylesheet outside the site's folder",
  { warnings: result.warnings },
);

// A new build replaces the last one.
await writeFile(join(out, "stale.txt"), "from before\n");
await build({ cwd: project, site: "src/Good.elm", elm, log: { info() {}, warn() {} } });
check(!existsSync(join(out, "stale.txt")), "a build replaces what was there");

// With minify, the compiled app and jorn.js shrink and still work, and pages
// get the hash of the files as they're served.
const plain = { app: read("app.js").length, jorn: read("jorn.js").length };
// Jorn's license and Lustre's, which every copy of the code has to carry.
const licenses = readFileSync(join(jorn, "LICENSE"), "utf8");
const [bsd, mit] = [licenses.slice(0, licenses.indexOf("\n\n-----")), licenses.slice(licenses.indexOf("Copyright 2022 Hayleigh Thompson"))].map((text) => text.trim());
function hasNotices(script) {
  const comment = /^\/\*![^]*?\*\//.exec(script)?.[0].replace(/^ \* ?/gm, "") ?? "";
  return comment.includes(bsd) && comment.includes(mit);
}
const appNotice = /^\/\*! Includes Jorn, copyright .* Bazyl Horsey, .* Lustre, copyright 2022 Hayleigh Thompson, MIT\./;
check(mit.includes("WITHOUT WARRANTY OF ANY KIND") && hasNotices(read("jorn.js")), "jorn.js carries Jorn's license and Lustre's in full", { top: read("jorn.js").slice(0, 200) });
check(appNotice.test(read("app.js")), "and the compiled app says what it's under", { top: read("app.js").slice(0, 200) });
await build({ cwd: project, site: "src/Good.elm", elm, minify: true, terser, log: { info() {}, warn() {} } });
check(read("app.js").length < plain.app / 2, "minify more than halves the compiled app", { before: plain.app, after: read("app.js").length });
// Bun's transpiler takes jorn.ts's comments out with its types, where Node
// leaves them, so it starts smaller there.
check(read("jorn.js").length < plain.jorn * 0.6, "and shrinks jorn.js", { before: plain.jorn, after: read("jorn.js").length });
check(hasNotices(read("jorn.js")) && read("jorn.js").split("Hayleigh Thompson").length === 2, "minified, jorn.js carries both licenses, once", { top: read("jorn.js").slice(0, 200) });
check(appNotice.test(read("app.js")), "and so does the minified app's notice", { top: read("app.js").slice(0, 200) });
check(read("index.html").includes(`src="/project/app.js?v=${version("app.js")}"`), "a page gets the minified script's hash");
check(read("style.css") === "body { color: red; }\n", "minify leaves stylesheets alone");
const { Elm } = createRequire(import.meta.url)(join(out, "app.js"));
check(typeof Elm?.App?.init === "function", "the minified app still loads");
const everything = ["connect", "defineServerComponent", "register", "start", "stream"];
const patcher = await import(pathToFileURL(join(out, "jorn.js")).href);
check(everything.every((name) => typeof patcher[name] === "function"), "jorn.js stays whole when nothing in the site imports from it", {
  exports: Object.keys(patcher),
});

// ---- jorn.js, minified ----------------------------------------------------

// Minified, jorn.js keeps only the functions the site's pages and scripts
// import by name, and stays whole when one loads it some other way.
function importingSite(name, pages, assets = "[]") {
  return String.raw`port module ${name} exposing (main)

import Jorn.Attribute as Attr
import Jorn.Element as Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Static as Static
import Json.Encode exposing (Value)
import Url exposing (Url)


port toJorn : Value -> Cmd msg


main : Static.Program
main =
    Static.site toJorn
        { url = "https://you.github.io/project/"
        , pages = ${pages}
        , assets = ${assets}
        }


page : List (Element msg) -> Url -> Element msg
page scripts _ =
    Html.html []
        [ Html.head [] [ Html.link [ Attr.rel "modulepreload", Attr.href "/project/jorn.js" ] ]
        , Html.body [] (Html.p [] [ Element.text "jorn.js, as in import * as Jorn from '/project/jorn.js'" ] :: scripts)
        ]


inline : String -> Element msg
inline code =
    Html.script [ Attr.type_ "module" ] [ Element.text code ]
`;
}

// Each build's jorn.js is loaded from a copy with a name of its own, since
// a module loaded once is loaded from then on, and Bun ignores a query.
async function loadPatcher(name) {
  const copy = join(project, "loaded", `${name}.mjs`);
  await mkdir(dirname(copy), { recursive: true });
  await copyFile(join(out, "jorn.js"), copy);
  return import(pathToFileURL(copy).href);
}

async function buildImporting(name, pages, assets) {
  await file(`src/${name}.elm`, importingSite(name, pages, assets));
  const said = [];
  await build({ cwd: project, site: `src/${name}.elm`, elm, minify: true, terser, log: { info: (line) => said.push(line), warn() {} } });
  const exported = Object.keys(await loadPatcher(name)).sort();
  return { exported, said: said.find((line) => line.startsWith("Minifying /jorn.js")) ?? "" };
}

const whole = read("jorn.js").length;
const trimmed = await buildImporting(
  "Importing",
  String.raw`[ Static.page "/" (page [ inline "import { start } from '/project/jorn.js?v=1';\nstart(Elm.App, document.body);" ])
            , Static.page "/live" (page [ inline "import {\n  start as go, // the app\n} from \"../jorn.js\";" ])
            ]`,
  String.raw`[ Static.compile "src/App.elm" "/app.js", Static.file "/parts.mjs" "export { register } from './jorn.js';" ]`,
);
check(JSON.stringify(trimmed.exported) === JSON.stringify(["register", "start"]), "minified, jorn.js exports only what the site imports", trimmed);
check(read("jorn.js").length < whole * 0.8, "and is smaller for it", { whole, trimmed: read("jorn.js").length });
check(trimmed.said === "Minifying /jorn.js with only what the site imports from it: start, register", "and the build says so", trimmed);
check(read("index.html").includes(`from '/project/jorn.js?v=1'`), "a URL with a query of its own keeps it");
check(read("live/index.html").includes(`from "../jorn.js"`), "and a relative one stays relative");

// The trimmed jorn.js still starts an app.
{
  const { JSDOM } = await import("jsdom");
  const { start } = await loadPatcher("Importing");
  const { window } = new JSDOM(`<!doctype html><div id="app"></div>`, { url: "https://you.github.io/project/" });
  let mounted = false;
  const program = {
    init(options) {
      const app = Elm.App.init(options);
      app.ports.toJorn.subscribe((message) => {
        if (message.mount) mounted = true;
      });
      return app;
    },
  };
  const app = start(program, window.document.getElementById("app"));
  for (let tries = 0; !mounted && tries < 200; tries++) await new Promise((resolve) => setTimeout(resolve, 10));
  check(mounted, "and the trimmed jorn.js still starts an app");
  app.shutdown();
  window.close();
}

for (const [name, pages, assets, why] of [
  ["Namespace", `[ Static.page "/" (page [ inline "import * as Jorn from '/project/jorn.js';" ]) ]`, "[]", "index.html loads it without naming what it uses"],
  ["Source", `[ Static.page "/" (page [ Html.script [ Attr.type_ "module", Attr.src "/project/jorn.js" ] [] ]) ]`, "[]", "index.html loads it without naming what it uses"],
  [
    "Dynamic",
    `[ Static.page "/" (page [ inline "import { start } from '/project/jorn.js';" ]) ]`,
    `[ Static.file "/later.js" "import('/project/jorn.js').then((jorn) => jorn.register);" ]`,
    "later.js loads it without naming what it uses",
  ],
  ["Unknown", `[ Static.page "/" (page [ inline "import { start, hydrate } from '/project/jorn.js';" ]) ]`, "[]", "the site imports hydrate from it, which it doesn't have"],
]) {
  const result = await buildImporting(name, pages, assets);
  check(JSON.stringify(result.exported) === JSON.stringify(everything), `jorn.js stays whole when ${why}`, result);
  check(result.said === `Minifying /jorn.js whole, since ${why}`, `and the build says why: ${why}`, result);
}

// ---- TypeScript ----------------------------------------------------------

// A script the site compiles from TypeScript loses its types, gets the
// hashes of the site's files in the URLs it quotes, as an inline script
// does, and counts for what a minified jorn.js keeps.
await file(
  "src/start.ts",
  `import { start } from "/project/jorn.js";
import type { Program } from "/project/jorn.js";

declare const Elm: { App: Program };

const container: HTMLElement | null = document.getElementById("app");
if (container) start(Elm.App, container);
export const sheet: string = "/project/style.css";
export const away = "/project/gone.js";
`,
);
{
  const typed = (name) =>
    file(
      `src/${name}.elm`,
      importingSite(
        name,
        String.raw`[ Static.page "/" (page [ Html.script [ Attr.type_ "module", Attr.src "/project/start.js" ] [] ]) ]`,
        String.raw`[ Static.compile "src/App.elm" "/app.js", Static.compile "src/start.ts" "/start.js", Static.copy "assets/style.css" "/style.css" ]`,
      ),
    );
  await typed("Typed");
  const typedResult = await build({ cwd: project, site: "src/Typed.elm", elm, log: { info() {}, warn() {} } });
  const script = read("start.js");
  check(!/import type|declare const|: HTMLElement|: string/.test(script), "a script compiled from TypeScript has no types left", { script });
  check(script.includes(`from "/project/jorn.js?v=${version("jorn.js")}"`), "its import of jorn.js gets jorn.js's hash", { script });
  check(script.includes(`"/project/style.css?v=${version("style.css")}"`), "and so does a stylesheet it names", { script });
  check(script.includes(`"/project/gone.js"`), "a script the site doesn't have is left alone", { script });
  check(
    typedResult.warnings.includes("start.js refers to /project/gone.js, which isn't in the site, which is served from /project/."),
    "and is a warning",
    { warnings: typedResult.warnings },
  );
  check(read("index.html").includes(`src="/project/start.js?v=${version("start.js")}"`), "a page gets the hash of the script as it's served");

  const said = [];
  await build({ cwd: project, site: "src/Typed.elm", elm, minify: true, terser, log: { info: (line) => said.push(line), warn() {} } });
  const small = read("start.js");
  check(small.length < script.length && !small.includes("\n\n"), "--minify minifies it", { before: script.length, after: small.length });
  check(small.includes(`/project/jorn.js?v=${version("jorn.js")}`), "with the hash of the minified jorn.js", { small });
  check(said.includes("Compiling src/start.ts to /start.js, minified"), "and the build says so", { said });
  check(
    said.includes("Minifying /jorn.js with only what the site imports from it: start"),
    "minified, jorn.js keeps what the TypeScript imports, and not what it only imports as a type",
    { said },
  );
  check(JSON.stringify(Object.keys(await loadPatcher("Typed")).sort()) === JSON.stringify(["start"]), "so it exports only start");

  // Taking types out can't turn an enum into JavaScript. Bun's transpiler
  // can, so this is for Node and Deno.
  if (!(globalThis as { Bun?: unknown }).Bun) {
    const before = read("index.html");
    await file("src/start.ts", "enum Mode { Light, Dark }\nexport const mode = Mode.Dark;\n");
    try {
      await build({ cwd: project, site: "src/Typed.elm", elm, log: { info() {}, warn() {} } });
      check(false, "TypeScript that can't lose its types fails");
    } catch (error) {
      check(/src\/start\.ts can't have its types taken out/.test(error.message), "TypeScript that can't lose its types fails, saying so", { message: error.message });
    }
    check(read("index.html") === before, "and leaves the last build as it was");
  }
}

// Sites with mistakes. Each one has to fail with a message that says what's
// wrong, leave the last build as it was, and leave nothing else behind.
function site(name, { url = "https://example.com", pages = `[ Static.page "/" empty ]`, assets = "[]", extra = "" } = {}) {
  return String.raw`port module ${name} exposing (main)

import App
import Jorn.Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Static as Static
import Json.Encode exposing (Value)
import Url exposing (Url)


port toJorn : Value -> Cmd msg


main : Static.Program
main =
    Static.site toJorn { url = ${JSON.stringify(url)}, pages = ${pages}, assets = ${assets} }


empty : Url -> Element msg
empty _ =
    Html.html [] []
${extra}`;
}

const mistakes = [
  {
    name: "Twice",
    source: site("Twice", { pages: `[ Static.page "/about" empty, Static.page "/About/" empty ]` }),
    message: /The page \/About\/ and the page \/about both go to About\/index\.html/,
  },
  {
    name: "Escape",
    source: site("Escape", { pages: `[ Static.page "/a/../../x" empty ]` }),
    message: /The page \/a\/\.\.\/\.\.\/x has a path that would leave the site/,
  },
  {
    name: "Empty",
    source: site("Empty", { assets: `[ Static.file "/a//b" "x" ]` }),
    message: /The file \/a\/\/b has a path that would leave the site, or has an empty part/,
  },
  {
    name: "Clash",
    source: site("Clash", { assets: `[ Static.copy "clash" "/" ]` }),
    message: /The page \/ and clash\/index\.html both go to index\.html/,
  },
  {
    name: "Patcher",
    source: site("Patcher", { assets: `[ Static.file "/jorn.js" "x" ]` }),
    message: /Jorn's own jorn\.js and the file \/jorn\.js both go to jorn\.js/,
  },
  {
    name: "FileAndFolder",
    source: site("FileAndFolder", { pages: `[ Static.page "/a" empty ]`, assets: `[ Static.file "/a" "x" ]` }),
    message: /The page \/a goes in a, which is a file from the file \/a/,
  },
  {
    name: "BadUrl",
    source: site("BadUrl", { url: "example.com" }),
    message: /The site's url, example\.com, isn't a URL/,
  },
  {
    name: "Relative",
    source: site("Relative", { pages: `[ Static.page "about" empty ]` }),
    message: /The page about needs a path from the site's root/,
  },
  {
    name: "Unrooted",
    source: site("Unrooted", { assets: `[ Static.file "robots.txt" "x" ]` }),
    message: /The file robots\.txt needs a path from the site's root/,
  },
  {
    name: "Query",
    source: site("Query", { assets: `[ Static.file "/a?b" "x" ]` }),
    message: /has a path with a query/,
  },
  {
    name: "NoSource",
    source: site("NoSource", { assets: `[ Static.copy "nope" "/" ]` }),
    message: /There's no nope to copy/,
  },
  {
    name: "NotJs",
    source: site("NotJs", { assets: `[ Static.compile "src/App.elm" "/app.txt" ]` }),
    message: /its path in the site should end in \.js/,
  },
  {
    name: "Everything",
    source: site("Everything", { assets: `[ Static.copy "." "/" ]` }),
    message: /The site goes in build, so \. can't be copied into it/,
  },
  {
    name: "Ports",
    source: site("Ports", {
      pages: `[ Static.page "/" app ]`,
      extra: String.raw`

app : Url -> Element ()
app url =
    (Static.view App.record () url).body
`,
    }),
    message: /two ports with the same name/,
  },
  {
    name: "NotSite",
    source: String.raw`port module NotSite exposing (main)

import Json.Encode exposing (Value)


port toJorn : Value -> Cmd msg


main : Program () () Never
main =
    Platform.worker { init = \_ -> ( (), toJorn Json.Encode.null ), update = \_ m -> ( m, Cmd.none ), subscriptions = \_ -> Sub.none }
`,
    message: /src\/NotSite\.elm didn't send a site/,
  },
  {
    name: "NoPort",
    source: String.raw`module NoPort exposing (main)


main : Program () () Never
main =
    Platform.worker { init = \_ -> ( (), Cmd.none ), update = \_ m -> ( m, Cmd.none ), subscriptions = \_ -> Sub.none }
`,
    message: /src\/NoPort\.elm isn't a Jorn\.Static site/,
  },
  {
    name: "Broken",
    source: site("Broken", { pages: "[ Static.page ]" }),
    message: /elm make src\/Broken\.elm failed/,
    note: "(An Elm error about Broken.elm is expected here.)",
  },
  {
    name: "BrokenApp",
    source: site("BrokenApp", { assets: `[ Static.compile "src/Broken.elm" "/app.js" ]` }),
    message: /elm make src\/Broken\.elm failed/,
    note: "(And the same one again, as the site compiles it.)",
  },
];

for (const mistake of mistakes) await file(`src/${mistake.name}.elm`, mistake.source);
const built = read("index.html");

async function fails(what, options, message) {
  try {
    await build({ cwd: project, elm, log: { info() {}, warn() {} }, ...options });
    check(false, `${what} fails`);
  } catch (error) {
    check(message.test(error.message), `${what} fails, saying so`, { message: error.message });
  }
  check(existsSync(join(out, "index.html")) && read("index.html") === built, `${what} leaves the last build as it was`);
  const left = (await readdir(project)).filter((name) => name.startsWith("."));
  check(left.length === 0, `${what} leaves nothing behind`, { left });
}

for (const mistake of mistakes) {
  if (mistake.note) console.log(mistake.note);
  await fails(mistake.name, { site: `src/${mistake.name}.elm` }, mistake.message);
}
await fails("A missing site", { site: "src/Nope.elm" }, /There's no site at src\/Nope\.elm/);
await fails("Building into the project itself", { site: "src/Good.elm", out: "." }, /has to go in a folder inside this one/);
await fails("Building outside the project", { site: "src/Good.elm", out: "../elsewhere" }, /has to go in a folder inside this one/);
await fails("Building over the site's source", { site: "src/Good.elm", out: "src" }, /src\/Good\.elm is inside src/);
await fails("Building with no elm", { site: "src/Good.elm", elm: join(project, "no-elm") }, /There's no .*no-elm to compile with/);
await fails("Minifying with no terser", { site: "src/Good.elm", minify: true, terser: join(project, "no-terser") }, /There's no .*no-terser to minify with/);

// ---- Tailwind ---------------------------------------------------------------

// Stylesheets that import Tailwind, copied and written, in a project that
// has it installed: the repository's node_modules, linked.
await symlink(join(jorn, "node_modules"), join(project, "node_modules"), "dir");
await file("tw/site.css", `@import "tailwindcss";\n`);
await file("tw/own.css", `@import "tailwindcss/utilities";\n\nbody {\n  color: red;\n}\n`);
await file("tw/plain.css", "p { color: blue; }\n");
await file(
  "src/Tw.elm",
  String.raw`port module Tw exposing (main)

import Jorn.Attribute as Attr
import Jorn.Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Static as Static
import Json.Encode exposing (Value)
import Url exposing (Url)


port toJorn : Value -> Cmd msg


main : Static.Program
main =
    Static.site toJorn
        { url = "https://example.com"
        , pages = [ Static.page "/" styled ]
        , assets = [ Static.copy "tw" "/", Static.file "/written.css" "@import \"tailwindcss\";" ]
        }


styled : Url -> Element msg
styled _ =
    Html.html []
        [ Html.head [] [ Html.link [ Attr.rel "stylesheet", Attr.href "/site.css" ] ]
        , Html.body [ Attr.class "text-sky-500 underline" ] []
        ]
`,
);
const quiet = { info() {}, warn() {} };
await build({ cwd: project, site: "src/Tw.elm", elm, log: quiet });
const css = read("site.css");
check(css.includes(".text-sky-500") && css.includes(".underline"), "a stylesheet that imports Tailwind gets the classes the views use", { css: css.slice(0, 300) });
check(!css.includes(".text-rose-900"), "and not the ones they don't");
check(css.includes("box-sizing"), "with Tailwind's reset");
check(css.includes("\n  "), "unminified");
check(read("index.html").includes(`href="/site.css?v=${version("site.css")}"`), "and pages get the hash of the built file");
check(read("written.css").includes(".text-sky-500") && !existsSync(join(out, "written.css.tailwind.css")), "a stylesheet the site writes is built too");
const own = read("own.css");
check(own.includes("color: red") && own.includes(".underline") && !own.includes("box-sizing"), "importing only the utilities leaves out the reset", { own });
check(read("plain.css") === "p { color: blue; }\n", "a stylesheet that doesn't import Tailwind is copied as it is");
await build({ cwd: project, site: "src/Tw.elm", elm, minify: true, terser, log: quiet });
const small = read("site.css");
check(small.includes(".text-sky-500") && !small.includes("\n  ") && small.length < css.length, "--minify minifies it", { before: css.length, after: small.length });
check(read("own.css").includes("body{color:red}"), "and the hand-written CSS with it", { own: read("own.css") });

const twBuilt = read("index.html");
for (const [what, options, message] of [
  ["Building Tailwind with no CLI", { tailwind: join(project, "no-tailwind") }, /tw\/own\.css imports Tailwind, so jorn build needs its CLI, and there's no .*no-tailwind/],
  ["A stylesheet Tailwind can't build", { before: () => file("tw/own.css", `@import "tailwindcss";\n.x { @apply no-such-utility; }\n`) }, /Tailwind couldn't build tw\/own\.css:\n.*no-such-utility/s],
] as const) {
  if ("before" in options) await options.before();
  try {
    await build({ cwd: project, site: "src/Tw.elm", elm, log: quiet, ...("tailwind" in options ? { tailwind: options.tailwind } : {}) });
    check(false, `${what} fails`);
  } catch (error) {
    check(message.test(error.message), `${what} fails, saying so`, { message: error.message });
  }
  check(read("index.html") === twBuilt, `${what} leaves the last build as it was`);
}

await rm(project, { recursive: true, force: true });

if (failed > 0) {
  console.log(`${failed} check(s) failed`);
  process.exit(1);
}
console.log(
  `jorn build writes every kind of page and asset, and stops at ${mistakes.length + 8} kinds of mistake, minifies with only what the site imports from jorn.js, compiles TypeScript, and builds stylesheets with Tailwind.`,
);
