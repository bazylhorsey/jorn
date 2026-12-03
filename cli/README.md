# cli/jorn.ts

The `jorn` command, for static sites: `jorn build` writes one, and `jorn dev` serves it while you work on it. It runs a site written with `Jorn.Static`, an Elm program that lists pages and files, and writes the site to a folder that any static host serves as it is, like GitHub Pages.

## Building a site

Each release has the command in its package, `jorn-1.0.0.tgz`. Install it once in the folder with your app's `elm.json`, giving `npm install` the package's address on the release, and run it there:

```
npm install --save-dev https://github.com/bazylhorsey/jorn/releases/download/1.0.0/jorn-1.0.0.tgz
npx jorn build
```

From a clone of this repository, run it with Node 22.18 or newer, which runs the TypeScript as it is:

```
node path/to/jorn/cli/jorn.ts build
```

```
jorn build [site] [--out folder] [--elm command] [--minify]
```

- `site` is the site's Elm file: `src/Site.elm` if you leave it out.
- `--out` is where the site goes: `build` if you leave it out. It has to be a folder inside this one, since each build replaces it.
- `--elm` is the `elm` to compile with. By default it's the one npm installed here or in a folder above, or else the one on your PATH.
- `--minify` minifies the scripts Jorn writes, each compiled Elm program and `jorn.js`, with [terser](https://terser.org), using the settings the [Elm guide recommends](https://elm-lang.org/0.19.1/optimize). That usually takes a compiled program to around a quarter of its size. It uses the `terser` npm installed here or in a folder above, or else the one on your PATH, so `npm install --save-dev terser` first. Stylesheets and pages are left as they are. It's off by default.

It compiles the site with `elm make --optimize` and runs it in Node. The site sends every page, already rendered to HTML, and its assets. Then `jorn build`:

1. Checks every path before it writes anything. Two things can't go in one place, even when only the case of their names differs, since some file systems don't tell those apart. Nothing can go outside the site, and nothing it reads can be inside the folder it replaces.
2. Copies and compiles the assets, writes each `Static.file`, and writes Jorn's script for the page to `/jorn.js`, from the same copy of Jorn as the command, so the page and your Elm code always match. From a clone, that's [client/jorn.ts](../client/jorn.ts) with its types taken out. With `--minify`, it minifies the compiled programs and `jorn.js` as it goes.
3. Writes each page: `"/"` to `index.html`, `"/about/"` or `"/about"` to `about/index.html`, and `"/404.html"` to `404.html`.
4. Adds `?v=` and a hash of the file's contents to every URL in a page that refers to one of the site's scripts or stylesheets (`.js`, `.mjs` or `.css`) from the root. That covers `src` and `href` attributes, and strings in inline scripts and styles, like the `"/jorn.js"` in `import { start } from "/jorn.js"`. A returning visitor never gets new HTML with an old script. Fonts and images keep their URLs, so a preload and the stylesheet that uses the font still agree. A page that refers to a script or stylesheet the site doesn't have gets a warning.

The site is put together next to the output folder, and replaces it only once it's whole, so a build that fails leaves the last one as it was.

To look at it, serve the folder with any static file server, such as `python3 -m http.server --directory build 8080`.

## Working on a site

```
jorn dev [site] [--out folder] [--elm command] [--host name] [--port number]
```

`jorn dev` builds the site the way `jorn build` does, serves the folder at http://localhost:1234/, and builds it again whenever a file in the project, or in a source folder its `elm.json` lists, changes. Open pages reload once the new build is in place. A change that doesn't compile shows Elm's error in the terminal, and the last good build stays up until the next change.

It serves the folder the way a static host does: a folder's `index.html`, a redirect to add the slash a folder needs, and `404.html` for anything missing. Pages get a small script that listens for new builds. Scripts aren't minified, so errors in the browser point at readable code. `--host` and `--port` say where it listens.

## A site in a folder

For a site served from a folder of its domain, like a GitHub project page at `https://you.github.io/project/`, give `Static.site` that URL. Pages and assets still have paths from the site's root, like `"/about/"`, and each page gets its whole URL. The URLs in your pages need the folder in front, like `"/project/main.js"`, and that's where `jorn build` looks for the files to hash.

## From code

`build` in [build.ts](build.ts) and `dev` in [dev.ts](dev.ts) do the same things, for scripts and tests. The package has them as `jorn/build` and `jorn/dev`:

```js
import { build } from "jorn/build";
import { dev } from "jorn/dev";

const { pages, files, warnings } = await build({ site: "src/Site.elm", out: "build" });
const server = await dev({ site: "src/Site.elm", port: 1234 }); // server.url, server.close()
```

It takes `elm`, `minify`, `terser`, `cwd` and `log` too, and throws an `Error` whose message says what went wrong.

## Tests

[test/dev.ts](test/dev.ts) runs `jorn dev` on a copy of the example site: what it serves, that it stays inside the site, and rebuilding and reloading after a change, and after a change that doesn't compile. [test/build.ts](test/build.ts) builds small sites in a project of their own: every kind of page path and asset, hashes, a site in a folder, and the mistakes `jorn build` has to stop at without touching the last build. CI runs it, and builds [examples/site](../examples/site), which [client/test/site.ts](../client/test/site.ts) opens in jsdom. [test/package.ts](test/package.ts) installs the package a release attaches, from `npm run package`, into a copy of the example site, and builds it with the package's own command.
