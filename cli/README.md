# cli/jorn.ts

The `jorn` command, for static sites: `jorn build` writes one, and `jorn dev` serves it while you work on it. It runs a site written with `Jorn.Static`, an Elm program that lists pages and files, and writes the site to a folder that any static host serves as it is, like GitHub Pages.

## Building a site

Each release has the command in its package, `jorn-1.1.0.tgz`. Install it once in the folder with your app's `elm.json`, giving `npm install` the package's address on the release, and run it there:

```
npm install --save-dev https://github.com/bazylhorsey/jorn/releases/download/1.1.0/jorn-1.1.0.tgz
npx jorn build
```

It runs on Node 22.18 or newer, Deno and Bun. With Bun, `bun add --dev` the same address and run `bunx jorn build`. Deno can't install a package from an address, so install it with npm and run `deno run -A node_modules/jorn/cli/jorn.js build`.

From a clone of this repository, run it with any of the three, which run the TypeScript as it is. The first time each run needs it, the command compiles its own Elm side, in [elm/](elm), with the `elm` that `npm install` put in the clone, or else the one on your PATH:

```
node path/to/jorn/cli/jorn.ts build
deno run -A path/to/jorn/cli/jorn.ts build
bun path/to/jorn/cli/jorn.ts build
```

```
jorn build [site] [--out folder] [--elm command] [--minify]
```

- `site` is the site's Elm file: `src/Site.elm` if you leave it out.
- `--out` is where the site goes: `build` if you leave it out. It has to be a folder inside this one, since each build replaces it.
- `--elm` is the `elm` to compile with. By default it's the one npm installed here or in a folder above, or else the one on your PATH.
- `--minify` minifies the scripts Jorn writes, each compiled Elm program or TypeScript module and `jorn.js`, with [terser](https://terser.org), using the settings the [Elm guide recommends](https://elm-lang.org/0.19.1/optimize). That usually takes a compiled program to around a quarter of its size, and `jorn.js` keeps only what the site imports from it, as [Minified jorn.js](#minified-jornjs) explains. It uses the `terser` npm installed here or in a folder above, or else the one on your PATH, so `npm install --save-dev terser` first. Stylesheets and pages are left as they are. It's off by default.

It compiles the site with `elm make --optimize` and runs it in the same process. The site sends every page, already rendered to HTML, and its assets. Then `jorn build`:

1. Checks every path before it writes anything. Two things can't go in one place, even when only the case of their names differs, since some file systems don't tell those apart. Nothing can go outside the site, and nothing it reads can be inside the folder it replaces.
2. Copies and compiles the assets, writes each `Static.file`, and writes Jorn's script for the page to `/jorn.js`, from the same copy of Jorn as the command, so the page and your Elm code always match. From a clone, that's [client/jorn.ts](../client/jorn.ts) with its types taken out. A `Static.compile` of a `.ts` file takes its types out the same way, as [TypeScript](#typescript) explains. With `--minify`, it minifies the compiled programs and `jorn.js` as it goes, and leaves out the parts of `jorn.js` the site doesn't import.
3. Writes each page: `"/"` to `index.html`, `"/about/"` or `"/about"` to `about/index.html`, and `"/404.html"` to `404.html`.
4. Adds `?v=` and a hash of the file's contents to every URL in a page that refers to one of the site's scripts or stylesheets (`.js`, `.mjs` or `.css`) from the root. That covers `src` and `href` attributes, and strings in inline scripts and styles, like the `"/jorn.js"` in `import { start } from "/jorn.js"`. A returning visitor never gets new HTML with an old script. Fonts and images keep their URLs, so a preload and the stylesheet that uses the font still agree. A page that refers to a script or stylesheet the site doesn't have gets a warning.

The site is put together next to the output folder, and replaces it only once it's whole, so a build that fails leaves the last one as it was.

To look at the site, serve the folder with any static file server, such as `python3 -m http.server --directory build 8080`.

## Minified jorn.js

With `--minify`, `jorn.js` keeps only the functions the site imports from it by name, like `start` in `import { start } from "/jorn.js"`, and what they use. A site whose pages only start apps leaves out the code for components and server components, which takes `jorn.js` from about 12.5 KB to about 8.6 KB gzipped, with the 1.4 KB of licenses at its top. `jorn build` reads the scripts in your pages, every `.js`, `.mjs` and HTML file the site copies or writes, and every TypeScript module it compiles, and says what it kept. An `import type` from `jorn.js` doesn't count, since it's gone once the types are.

`jorn.js` stays whole when something in the site loads it without naming what it uses, like `import * as Jorn from "/jorn.js"`, `import("/jorn.js")` or a script whose `src` is `jorn.js`, since that could use any of it. Any other mention of `jorn.js` in a script or in a tag's attributes counts the same. It also stays whole when nothing in the site imports from it, since then something else must. A page's text can mention `jorn.js`, and a `<link>` can refer to it, like a `modulepreload`, without changing what it keeps.

## TypeScript

A script of your own, like the `start` call that hands a page to its app, can be TypeScript. `Static.compile` it to a `.js` path, as you would an Elm program:

```elm
Static.compile "src/start.ts" "/start.js"
```

```ts
import { start } from "/jorn.js";
import type { Program } from "/jorn.js";

declare const Elm: { Main: Program };

const container = document.getElementById("app");
if (container) start(Elm.Main, container);
```

`jorn build` takes its types out, the way it does with `client/jorn.ts`, so it needs no compiler and nothing to install, and positions stay where they were. That means it can only use TypeScript that adds types to JavaScript: on Node and Deno, an `enum`, a `namespace` or a parameter property stops the build with a message, leaving the last build alone. Bun's transpiler turns them into JavaScript instead, so keep to types and a site builds the same on all three. It doesn't check the types either. Run `tsc --noEmit` for that, or let your editor. A `.ts` or `.mts` file compiles this way, and a declaration file, `.d.ts`, isn't one to compile. Each file compiles on its own, nothing is bundled, so its imports are ES module imports the browser follows, from URLs.

Its quoted paths from the root get `?v=` and a hash, as strings in a page's inline scripts do, so `"/jorn.js"` in its import loads the `jorn.js` the page was built with. A path to a script or stylesheet the site doesn't have gets a warning. A page that loads the script gets the hash of the file as it's served, with its own URLs in it. With `--minify`, terser minifies it as a module.

## Tailwind CSS

A stylesheet the site copies or writes that imports Tailwind is built with the [Tailwind CLI](https://tailwindcss.com/docs/installation/tailwind-cli) on its way into the site, under the same path, so it holds the classes your views use and pages get the hash of the built file:

```css
@import "tailwindcss";
```

Tailwind finds the class names in the project's files, `.elm` files included, so `Attribute.class "text-sky-500 underline"` is enough. Keep the output folder in `.gitignore`, which Tailwind skips, so it doesn't read the last build. With `--minify`, Tailwind minifies the stylesheet too. `jorn dev` builds it again with the rest of the site whenever a file changes.

Install the CLI next to `elm` with `npm install --save-dev tailwindcss @tailwindcss/cli`. It's found the same way, and without it a site with such a stylesheet stops with a message, leaving the last build alone. A stylesheet that doesn't import Tailwind is copied as it is.

For a site with CSS of its own, importing only Tailwind's utilities leaves out its reset, and gets the stylesheet minified with the rest:

```css
@import "tailwindcss/utilities";

body { margin: 0; }
```

## Working on a site

```
jorn dev [site] [--out folder] [--elm command] [--host name] [--port number] [--proxy path=address]
```

`jorn dev` builds the site the way `jorn build` does, serves the folder at http://localhost:1234/, and builds it again whenever a file in the project, or in a source folder its `elm.json` lists, changes. Open pages reload once the new build is in place. A change that doesn't compile shows Elm's error in the terminal, and the last good build stays up until the next change.

It serves the folder the way a static host does: a folder's `index.html`, a redirect to add the slash a folder needs, and `404.html` for anything missing. Pages get a small script that listens for new builds. Scripts aren't minified, so errors in the browser point at readable code. `--host` and `--port` say where it listens.

`--proxy` sends requests under a path to another server, like your app's API: `--proxy /api=http://localhost:3000/api` sends `/api/posts?page=2` to `http://localhost:3000/api/posts?page=2`. Give it once for each path. Websockets and event streams go through too. The other server gets requests the way it will when the two are served together: with its own `Host`, `jorn dev`'s in `X-Forwarded-Host`, and a page of `jorn dev`'s coming from the other server's origin, so a server that checks where a page comes from, as `attach` does, lets it in, and one elsewhere, over HTTPS, finds its own name. A server that isn't running gets a 502 that says so.

`jorn dev` answers only to `localhost`, names ending in `.localhost` and IP addresses, so a site you visit can't point a name of its own at your computer and read what `jorn dev` serves. To open it under another name, like your computer's on the local network, pass that name as `--host`.

## An app on a server

Server components run on your server, with `attach` from `jorn/server`, and `jorn dev` serves the pages around them. Run your server as you would in production, on a port of its own, and send its socket's path to it:

```
node --watch-path=src --watch-path=server.ts server.ts
npx jorn dev --proxy /socket=http://localhost:3000/socket
```

`--watch-path` restarts the server when a file in `src` or the server itself changes, so a server that compiles its program with `elm make` as it starts always runs the latest one. Pages reload after `jorn dev`'s next build, and reconnect to the new server. Any API the server has goes through the proxy the same way.

## Codecs for your types

`jorn codecs` writes JSON encoders and decoders for your own types, as plain Elm that the compiler checks, so nothing that crosses to a server or into storage needs a codec written by hand. It reads your Elm, so there's nothing to annotate:

```
npx jorn codecs Main.Model Shared
```

A name like `Main.Model` is one type, and a module, like `Shared`, stands for every type it exposes. Each type gets codecs, and so does every type it refers to, packages' types like `Url.Url` included. They go in `generated/`, which `elm.json` has to list in its `source-directories`: `Codecs.Main` has `encodeModel : Main.Model -> Value` and `modelDecoder : Decoder Main.Model`, and so on for each module. Put the types in `package.json` once, and `jorn build` and `jorn dev` write the codecs before they build:

```json
{ "jorn": { "codecs": ["Main.Model", "Shared"] } }
```

Commit `generated/`, and run `jorn codecs --check` in CI: it writes nothing, and fails if a file isn't what it would write now. Codecs it wrote for types you no longer ask for are removed, and nothing else in the folder is touched. It reads packages from Elm's package cache, so run `elm make` once in a new project first.

### What it refuses

Only data can be encoded, and the generator stops with the path to anything else, so you find out when you run it rather than when a value fails to come back:

```
Main.Model → .form → Form.Form → .onSave is a function, and functions can't be encoded. Keep data in the model, and make functions from it where they're needed.
```

The same goes for commands, subscriptions, tasks, decoders, views, extensible records, and types it can't see inside: an opaque type, or one its module doesn't expose. For those, expose the type and its constructors, or have its module expose an `encodeX` and an `xDecoder` of its own, which the generated code uses instead. A codec you write yourself is yours to keep right, and the compiler checks only its type.

### The JSON

The JSON is plain, so it reads well in logs and stores and other languages can use it:

| Elm | JSON |
|---|---|
| `Int`, `Float` | a number. A `Float` that isn't finite is `"NaN"`, `"Infinity"` or `"-Infinity"` |
| `String`, `Char` | a string |
| a record | an object, by field name |
| a custom type, `Result`, `Order` | an array: the constructor's name, then its arguments, like `["Rgb", 1, 2, 3]` |
| a tuple, `()` | an array, and `[]` |
| `List`, `Array`, `Set` | an array |
| `Dict String v` | an object. Any other `Dict` is an array of `[key, value]` pairs |
| `Maybe a` | `null` or the value. When the value can be `null` itself, as with a `Maybe`, a `Json.Encode.Value` or a type variable, it's `[]` or `[value]` |
| `Time.Posix` | milliseconds |
| `Json.Encode.Value` | itself |

`generated/codecs.d.ts` has a TypeScript type for each, in a namespace per module, like `Shared.User`.

### Server code, typed

`Effect.call` sends the server a payload and decodes its answer. With codecs for both, the Elm side encodes and decodes with the generated codecs, and the server's function takes and returns the TypeScript types of the same JSON:

```elm
Effect.call "posts" (Codecs.Posts.encodeQuery query) (Decode.list Codecs.Posts.postDecoder) GotPosts
```

```ts
import type { Posts } from "./generated/codecs.d.ts";

attach(server, {
  path: "/app",
  program: Elm.Main,
  effects: {
    posts: async (query: Posts.Query): Promise<Posts.Post[]> => {
      const { rows } = await pool.query<Posts.Post>("select id, title from posts where author = $1", [query.author]);
      return rows;
    },
  },
});
```

To check the SQL against the database too, use a TypeScript tool that does, like [PgTyped](https://pgtyped.dev), which types queries by asking Postgres, or [Kysely](https://kysely.dev), a query builder typed by the schema, in that function. Where the database's row and the Elm type don't line up, TypeScript says so.

### Versions of a model

A model saved by one version of your app has to be read by the next, like a session that [`Jorn.resumable`](../server/README.md#keeping-sessions-across-a-deploy) keeps across a deploy. Once the model's type changes, its old JSON doesn't fit the new decoder. `jorn codecs` can keep each version of the model's types, with a typed migration from each to the next. Name the model in `package.json`, and add `migrations` to `elm.json`'s `source-directories`:

```json
{ "jorn": { "migrations": "Types.Model" } }
```

Before you deploy a change to the model, save it as a new version:

```
npx jorn codecs --new-version
```

The first time, it copies the types the model reaches into `migrations/V1/`, as modules like `V1.Types`. After the model changes, the next one copies them again, into `migrations/V2/`, and starts a migration between the two, `migrations/V1ToV2.elm`:

```elm
migrate : V1.Types.Model -> V2.Types.Model
migrate old =
    { count = old.count
    , color = migrateColor old.color
    , todos = List.map migrateTodo old.todos
    , filter = Debug.todo "Types.Model.filter is new: give it a value"
    }
```

It converts what it can tell: fields and constructors with the same names, through lists, `Maybe`, `Dict`, tuples and the rest, with a function for each custom type, which handles every constructor of the old one. Each new field, changed type and constructor that's gone is a `Debug.todo` for you to fill in. `elm make --optimize` refuses `Debug.todo`, and `jorn codecs` says how many are left, and `--check` fails until there are none. A version and a migration are written once, and then they're yours: `jorn codecs` never changes them. Types with codecs of their own, and packages' types, aren't copied, so their JSON has to stay the same.

`Codecs.Migrations` has `encode`, which saves a model with its version, as `{ "version": 2, "model": ... }`, and `decoder`, which reads a model saved by any version in `migrations/` and runs it through the migrations from that version to this one. A model saved before there were versions is read as version 1. Give them to `Jorn.resumable`:

```elm
Jorn.resumable
    { init = init
    , update = update
    , view = view
    , subscriptions = subscriptions
    , ports = { toJorn = toJorn, fromJorn = fromJorn }
    , encode = Codecs.Migrations.encode
    , decoder = Codecs.Migrations.decoder
    , restore = \_ model -> ( model, Effect.none )
    }
```

A version is saved only when you ask for one, since a model changes many times between deploys. Until then, `jorn codecs` says the model has changed since its newest version, `decoder` reads only the version the model is now, and `--check` fails, so a CI that runs it stops a deploy that would leave saved models unread. To stop reading the oldest version, delete it and its migration from `migrations/`, and the models it saved start over.

## Settings in package.json

Settings you'd otherwise give as flags each time can go in a `jorn` section of the project's `package.json`, and flags win over them:

```json
{
  "jorn": {
    "site": "src/Site.elm",
    "out": "build",
    "minify": true,
    "port": 8000,
    "proxy": { "/api": "http://localhost:3000/api" },
    "codecs": ["Main.Model"],
    "migrations": "Types.Model"
  }
}
```

It takes `site`, `out`, `elm`, `minify`, `host`, `port`, `proxy`, `codecs` and `migrations`. `minify` is for `jorn build`, `host`, `port` and `proxy` are for `jorn dev`, and `codecs` and `migrations` are for all three, with types given to `jorn codecs` winning over them. Only `jorn codecs --new-version` saves a new version of the model. A setting it doesn't know, or one of the wrong type, stops the command with a message.

## A site in a folder

For a site served from a folder of its domain, like a GitHub project page at `https://you.github.io/project/`, give `Static.site` that URL. Pages and assets still have paths from the site's root, like `"/about/"`, and each page gets its whole URL. The URLs in your pages need the folder in front, like `"/project/main.js"`, and that's where `jorn build` looks for the files to hash.

## From code

`build` in [build.ts](build.ts), `dev` in [dev.ts](dev.ts) and `codecs` in [codecs.ts](codecs.ts) do the same things, for scripts and tests. The package has them as `jorn/build`, `jorn/dev` and `jorn/codecs`:

```js
import { build } from "jorn/build";
import { codecs } from "jorn/codecs";
import { dev } from "jorn/dev";

await codecs({ types: ["Main.Model"] }); // or { check: true }
await codecs({ migrations: "Types.Model", newVersion: true });

const { pages, files, warnings } = await build({ site: "src/Site.elm", out: "build" });
const server = await dev({ site: "src/Site.elm", port: 1234 }); // server.url, server.close()
```

It takes `elm`, `minify`, `terser`, `codecs`, `migrations`, `cwd` and `log` too, `dev` takes `host`, `port` and `proxy`, and both throw an `Error` whose message says what went wrong. They don't read `package.json`: the command does.

## How it's made

The command's logic is Elm, in [elm/](elm): reading its arguments and the `jorn` section of `package.json`, the usage, checking what the site sends, finding files that would collide and planning where each goes, reading which parts of `jorn.js` the site imports, adding hashes to the URLs in a script compiled from TypeScript, checking `jorn dev`'s proxies, and reading your types and writing their codecs, versions and migrations, with [elm-syntax](https://package.elm-lang.org/packages/stil4m/elm-syntax/latest/). [worker.ts](worker.ts) asks it each of those by starting it with the question as its flags, and it answers through a port. A release has it compiled, as `cli/cli.js`, with the licenses of the Elm packages in it in [LICENSES](LICENSES). What's left in TypeScript is what needs a computer: reading and writing files, running `elm`, terser and Tailwind, taking the types out of TypeScript, hashing, and `jorn dev`'s server, proxy and file watching.

## Tests

[test/dev.ts](test/dev.ts) runs `jorn dev` on a copy of the example site: what it serves, that it stays inside the site, requests, event streams and websockets through a proxy to a server of its own, and rebuilding and reloading after a change, and after a change that doesn't compile. Then it runs the command with a setting it doesn't know, `--help`, a command it doesn't have and a port it can't use, and with settings in `package.json` and a flag. [elm/tests](elm/tests) checks the Elm side on its own: every argument and setting, and its mistakes, the plan and its collisions, the parts of `jorn.js` a site imports, the hashes in a compiled script's URLs, the proxies, codecs for many kinds of type and every mistake they stop at, and the versions of a model: when there's a new one, the migrations it starts between them, what `Codecs.Migrations` reads, and counting what's left to fill in. [test/codecs.ts](test/codecs.ts) runs `jorn codecs` on the app in [test/codecs](test/codecs): the code it writes compiles, is as elm-format writes it, and gives back a model with every kind of type it handles, through its JSON; the TypeScript types fit that JSON; and `--check`, removing what it no longer writes, and its mistakes. Then it saves three versions of the model, checks the migrations it starts and fills them in, and reads a model saved by the first version with the third. [test/build.ts](test/build.ts) builds small sites in a project of their own: every kind of page path and asset, hashes, a site in a folder, the mistakes `jorn build` has to stop at without touching the last build, TypeScript compiled, hashed and minified, and stylesheets built with Tailwind, whole, utilities only and minified, with no CLI and with a mistake. CI runs it, and builds [examples/site](../examples/site), which [client/test/site.ts](../client/test/site.ts) opens in jsdom. [test/package.ts](test/package.ts) installs the package a release attaches, from `npm run package`, into a copy of the example site, and builds it with the package's own command.
