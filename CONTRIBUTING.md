# Contributing

Thanks for looking. Jorn is early, so issues that question the design are as welcome as pull requests.

## Setup

You need Node 22.18 or newer, which runs the TypeScript in `client/`, `server/` and `cli/` as it is. Everything else comes from npm, at the root, including Elm 0.19.3:

```
npm install
```

## Before you open a pull request

```
npx elm-format --validate src tests examples client/test/elm/src server/test/elm/src cli/elm/src cli/elm/tests
npx elm-test
npx elm make --docs=docs.json
```

CI runs the same three, plus the browser patcher's, runtime's and server's tests and the examples, with Elm 0.19.3 and again with 0.19.1, which the package still supports, on Node 22, 24 and 26. It runs the server's tests and the `jorn` command's on Deno and Bun too, and the tests that need a real browser in Chromium, Firefox and WebKit. If you touch the TypeScript, check its types too: the code, the patcher with only the browser's types, and the tests.

```
npx tsc -p .
npx tsc -p client
npx tsc -p tsconfig.test.json
```

Each example has its own Elm tests. If you touch `src/` or an example, run them:

```
(cd examples/todos && ../../node_modules/.bin/elm-test --compiler ../../node_modules/.bin/elm)
(cd examples/chat && ../../node_modules/.bin/elm-test --compiler ../../node_modules/.bin/elm)
(cd examples/site && ../../node_modules/.bin/elm-test --compiler ../../node_modules/.bin/elm)
```

If you touch `client/jorn.ts`, `src/Jorn.elm` or an example, run the browser's tests too:

```
(cd client/test/elm && ../../../node_modules/.bin/elm make src/ClientSpec.elm --optimize --output=build/spec.js)
(cd client/test/elm && ../../../node_modules/.bin/elm make src/RuntimeSpec.elm --output=build/runtime.js)
(cd client/test/elm && ../../../node_modules/.bin/elm make src/MemoSpec.elm --output=build/memo.js)
(cd client/test/elm && ../../../node_modules/.bin/elm make src/RouterSpec.elm --output=build/router.js)
(cd client/test/elm && ../../../node_modules/.bin/elm make src/ComponentSpec.elm src/ThemeSpec.elm src/PlainSpec.elm src/PrerenderSpec.elm --output=build/components.js)
(cd examples/todos && ../../node_modules/.bin/elm make src/Main.elm --output=build/main.js)
(cd client/test && node run.ts && node runtime.ts && node memo.ts && node routing.ts && node component.ts && node example.ts)
```

If you touch `cli/`, `Jorn.Static` or the site example, build the example site with `jorn build`, then run its test and the command's own:

```
(cd examples/site && node ../../cli/jorn.ts build)
(cd client/test && node site.ts)
(cd cli/test && node build.ts && node dev.ts)
(cd cli/elm && ../../node_modules/.bin/elm-test --compiler ../../node_modules/.bin/elm)
```

If you touch `server/` or `stream`, build `RuntimeSpec.elm`, `RouterSpec.elm` and the todos example as above, and the server's test apps and the chat example, then run the server's tests, and the todos example and the routing test in server mode. The resumable test apps use codecs that `jorn codecs` writes to `server/test/elm/generated`, from the types its `package.json` lists, so run it there if you change those types:

```
(cd server/test/elm && ../../../node_modules/.bin/elm make src/HttpSpec.elm --optimize --output=build/http.js)
(cd server/test/elm && node ../../../cli/jorn.ts codecs --check && ../../../node_modules/.bin/elm make src/ResumableSpec.elm src/ResumableNext.elm src/ResumablePlain.elm src/ResumableChanged.elm src/ResumableMigrated.elm --output=build/resumable.js)
(cd examples/chat && ../../node_modules/.bin/elm make src/Main.elm --output=build/main.js)
(cd server/test && node run.ts && node reconnect.ts && node transports.ts && node http.ts && node http-elm.ts && node chat.ts && node resumable.ts)
(cd client/test && node example.ts server && node routing.ts server)
```

The server and the `jorn` command run on Deno and Bun as well. If you touch either, run their tests there too, with Deno and Bun from npm, in place of `node`. npm takes out what an earlier `npm install --no-save` added, so name everything you need in one, like `npm install --no-save deno bun playwright`:

```
npm install --no-save deno bun
(cd server/test && npx deno run -A run.ts && npx bun run.ts)
```

If you touch `client/jorn.ts`, `stream` or components, run the tests that need a real browser, in Chromium, Firefox or WebKit, after building `RuntimeSpec.elm` as above and the components:

```
npm install --no-save playwright
npx playwright install chromium firefox webkit
(cd client/test/elm && ../../../node_modules/.bin/elm make src/ComponentSpec.elm src/ThemeSpec.elm src/PlainSpec.elm src/PrerenderSpec.elm --output=build/components.js)
(cd client/test && node browser.ts chromium && node browser.ts firefox && node browser.ts webkit)
```

If you touch `package.json`, `elm.json`, what `client/`, `server/` or `cli/` import, or what `src/` exposes, build the package a release attaches and install it the way a project would. The same test checks that `elm.json` has `package.json`'s version, and that everything the Elm package exposes has docs:

```
npm run package
(cd cli/test && node package.ts)
```

## Releasing

A release is a tag on `main` named for its version, like `1.2.0`, with no `v`, since `elm publish` looks for the tag by the version. The Elm package and the JavaScript package have the same version, because `jorn.js` and the Elm runtime speak one protocol.

1. Merge everything the release has into `main`, and pull it.
2. See what changed in the Elm API since the last release, and let `elm bump` set the version in `elm.json`: a major version for a change that breaks code, a minor one for additions, and a patch otherwise.

   ```
   npx elm diff
   npx elm bump
   ```

3. Give `package.json` the same version, with `npm version 1.2.0 --no-git-tag-version`, and add the release to `CHANGELOG.md`, under a heading with its version and date. Commit, and push.
4. Once CI has passed on `main`, open the Release workflow on the Actions page, press Run workflow, and type the version. It checks that the version is `package.json`'s and isn't released yet, and tags the commit once the package builds and its tests pass. Or tag the commit yourself, and push the tag:

   ```
   git tag 1.2.0
   git push origin 1.2.0
   ```

5. The tag starts the release workflow. It checks that the tag is `package.json`'s version, builds and tests the JavaScript package, and publishes the GitHub release, with the version's part of the changelog as the notes, and the package, `jorn.js` with its types, and `LICENSE`, attached. Releases here are immutable, so once one is published it takes no more files: don't publish the release yourself, or it won't have them.
6. Once the GitHub release is up, the workflow publishes the Elm package from the tag with `elm publish`, which needs no login. A published version can't be taken back. If that job fails, re-run it: it publishes from the same tag.

## How the code is laid out

- `src/Jorn/*.elm` is the public API. Every exposed value needs a doc comment that says what it is, and every module an example, as does any function whose use isn't plain from its type. `cli/test/package.ts` checks the doc comments, and the modules' examples.
- `src/Jorn/Internal/` is everything else. `Vdom` is the tree and its normalized form, `Patch` is the diff and the encoder, and `Runtime` is the loop every program runs, with or without URL routing.
- `tests/DiffTest.elm` has golden tests that pin the wire format byte for byte. If you change what goes over the wire, update [PROTOCOL.md](PROTOCOL.md) in the same pull request.
- `tests/Reference.elm` is an executable spec of the browser patcher: it applies patches to a tree in Elm, and the fuzz tests check that applying `diff a b` to `a` always gives `b`.
- `examples/` holds runnable examples. Each is an Elm application that pulls in `../../src`, written the way an app using Jorn would be, with elm-test tests in its `tests/` folder for what its views and updates do, written with `Jorn.Dev.Simulate` and `Jorn.Dev.Query`. What needs a page or a server is tested in Node: `client/test/example.ts` uses the todos example in jsdom, `server/test/chat.ts` the chat example, and `client/test/site.ts` the pages `jorn build` makes from the site example. `examples/serve.ts` serves them, and `examples/chat.ts` is the chat example's server code.
- `cli/` is the `jorn` command. `cli/build.ts` runs a `Jorn.Static` site in Node and writes the site it describes, and `cli/dev.ts` serves it and builds it again on every change. `cli/test/build.ts` builds small sites in a temporary project, with every kind of path and asset and the mistakes the build has to stop at, and `cli/test/dev.ts` changes a copy of the example site while `jorn dev` serves it.
- `server/jorn.ts` is the server runtime. `server/test/run.ts` runs a session on its own, then pages in jsdom against a real server and real sockets. `server/test/reconnect.ts` breaks those connections on purpose, and `server/test/transports.ts` does it over server-sent events and polling. `server/test/resumable.ts` restarts the server under pages whose sessions it saves, onto a newer version of their program.
- `bench/` has the benchmarks: `bench/run.ts` renders the same table with Jorn and with elm/html in Chromium, and `bench/server.ts` measures what a session of the server runtime costs, which its limits are set by.
- `server/http.ts` is the `XMLHttpRequest` that elm/http uses on the server. `server/test/http.ts` uses it the way elm/http does, against a local HTTP server, and `server/test/http-elm.ts` runs elm/http itself in a server component.
- `client/jorn.ts` is the browser patcher. `client/test/run.ts` checks it in jsdom: unit tests for live form state and events, then thousands of random view sequences generated in Elm, checking the DOM after every patch and routing every event back through `Jorn.Internal.Event`. `client/test/runtime.ts` runs a small app through `Jorn.application` and `start`, checking batching and every kind of effect. `client/test/memo.ts` counts how often the rows of a memoized list are built. `client/test/routing.ts` clicks every kind of link in an app with URL routing and runs every navigation effect, in the page and, with `server`, on a server. `client/test/component.ts` runs components as custom elements and on a server, and `client/test/browser.ts` runs them in a real browser.

## Style

- Format with `elm-format`.
- Keep the package free of kernel code and ports. Anything that has to be JavaScript lives outside the Elm package, in `client/`, `server/` or `cli/`, and only there if Elm can't do it.
- That code is TypeScript that only adds types, with nothing TypeScript would have to compile, like enums or namespaces, so Node runs it as it is and `jorn build` gives pages the patcher by taking the types out. `tsconfig.json` holds it to that. The patcher has no dependencies, and the messages it exchanges with the program are typed in `client/jorn.ts`, named like their Elm counterparts.
- `npm run package` makes the package a release attaches: the same code compiled to JavaScript, with declarations, since Node won't run TypeScript from `node_modules`.
- Prefer plain names and short doc comments that say what a function does and anything surprising about it.
