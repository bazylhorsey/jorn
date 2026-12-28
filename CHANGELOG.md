# Changelog

## Unreleased

- Sessions that survive a deploy (#45). A program made with the new `Jorn.resumable` gives an `encode` and a `decoder` for its model, which `jorn codecs` writes, and a `restore`, which a session picked up after a restart runs in place of `init`, with its new flags, to start again what was in flight. `attach` takes `snapshots`, a store with `get`, `set` and `delete`, like a `Map` or the new `fileSnapshots(folder)`, and `close` saves each resumable session's model there before it ends them. A page that reconnects to the next server, which may run a newer version, gets its session back, with its model read by the new version's decoder, and the snapshot is deleted. A model the decoder can't read starts over from `init`, and the log says where the decoder failed. `session` takes `restore` and has `snapshot()` and `restored`, for hosts that move the messages themselves. Calling `close` again gives the same promise. A program now hears `fresh` or `restore` from its host when it starts (see PROTOCOL.md), and the wire protocol is unchanged.

## 1.1.0 (2026-12-27)

A function for every HTML, SVG and MathML element and attribute, JSON codecs written from your own types, and the license notices for the code derived from Lustre, which 1.0.2 and earlier left out. The Elm package's API only has additions.

- Every element and attribute in the HTML standard, SVG 2 and MathML Core has a function, apart from the `xlink:` and `xml:` attributes that SVG 2 deprecates. New in `Jorn.Attribute`: `allow`, `allowfullscreen`, `sandbox`, `srcdoc` and `objectData` for frames and objects, `async`, `defer` and `nomodule` for scripts in a page's HTML, `kind`, `srclang` and `default` for tracks, `start` and `reversed` for lists, `low`, `high` and `optimum` for meters, `shape` and `coords` for image maps, `imagesrcset`, `imagesizes` and `color` for links, `label`, `switch`, `wrap`, `itemref`, `headingoffset`, `headingreset`, `customelementregistry`, `shadowrootslotassignment` and `shadowrootcustomelementregistry`. `Jorn.Attribute.Svg` gets `maskType`, `timelinebegin` and `playbackorder`, and `Jorn.Element.MathMl` gets `a` and `maction`.
- `Jorn.Attribute.MathMl` is new, with MathML's own attributes, like `display`, `stretchy` and `linethickness`.
- `Html.selectedcontent` shows the selected `option` in the button of a `select` you style yourself. The browser fills it in, and the page now leaves what it put there alone when it takes over HTML or renders the whole view again.
- `jorn codecs` writes JSON encoders and decoders for your own types, as plain Elm in `generated/Codecs/`, and TypeScript types for the same JSON in `generated/codecs.d.ts` (#56). It reads your Elm with elm-syntax, so there's nothing to annotate: give it types like `Main.Model`, or modules, and it covers everything they refer to, packages' types included. Anything that can't be encoded, like a function, a command or an opaque type, stops it with the path to the field that holds it, and a module can supply its own `encodeX` and `xDecoder` for a type. `--check` fails when the files are out of date, for CI. Types listed under `codecs` in `package.json` are written by `jorn build` and `jorn dev` before they build. The package has it as `jorn/codecs`. cli/README.md has the JSON for each kind of type, and how a server effect's function takes the TypeScript types.
- Every copy of Jorn carries Lustre's copyright and MIT license notice, since parts of Jorn are derived from it. `LICENSE` has it in full, with a list of those parts: the modules whose API follows Lustre's, and the custom elements in `jorn.js`. `jorn.js` has both licenses at its top, `jorn build` keeps them there when it minifies, and puts a short notice on each compiled app. Each release has `LICENSE` attached too. The `jorn` command's package has the licenses of the Elm packages compiled into it, in `cli/LICENSES`.
- `Static.compile` takes TypeScript as well as Elm. A `.ts` or `.mts` file is compiled by taking its types out, as `jorn build` already does with `client/jorn.ts`, so a site's own scripts, like the `start` call that hands a page to its app, can have types with nothing to install. Only types come out, so on Node and Deno an `enum` or a `namespace` stops the build with a message, and nothing is bundled. The paths it quotes from the root get `?v=` and a hash, as strings in a page's inline scripts do, so its `import { start } from "/jorn.js"` loads the `jorn.js` the page was built with, and a path the site doesn't have is a warning. `--minify` minifies it as a module, and a minified `jorn.js` keeps what it imports, but not what it only imports as a type.
- The docs are checked against the code, and against the source and docs of the projects they mention. The README no longer says that Elm programs can't crash, that all Elm state is plain data, or that Jorn would be first to do what Lamdera already does, says which of its goals are still ahead, and describes Livewire, Hotwire, LiveView and Lamdera as they work. The module docs correct when `Component.onFormDisabled` fires, that a component gets the page's styles by default, that `Effect.subscribe` can come before its provider, and that only Firefox skips the cache for `Navigation.reloadAndSkipCache`. `register` is in client/README.md.

## 1.0.2 (2026-12-04)

The `jorn` command gets smaller output and moves its logic into Elm. The Elm package is the same as 1.0.1's apart from the README, whose links now point at this release's files.

- `jorn build --minify` keeps only what a site imports from `jorn.js` (#116). It reads the scripts in the site's pages, and the HTML and scripts it copies or writes, for named imports like `import { start } from "/jorn.js"`, and terser leaves out the rest. A site whose pages only start apps no longer ships the code for components and server components, so `jorn.js` goes from about 11 KB to about 7 KB gzipped. It stays whole when something loads it without naming what it uses, like `import * as`, `import()` or a script's `src`, and the build log says which, and why.
- The `jorn` command's logic is Elm now, in `cli/elm`: its arguments, the usage and the `jorn` section of `package.json`, checking what a site sends and planning where each file goes, reading what a site imports from `jorn.js`, and checking `jorn dev`'s proxies. The package comes with it compiled, and a clone compiles it the first time it runs. The TypeScript that's left reads and writes files, runs elm, terser and Tailwind, and serves. `cli/config.ts` is gone. Its tests are in elm-test.

## 1.0.1 (2026-12-04)

The first release with the JavaScript package, `jorn-1.0.1.tgz`, and `jorn.js` with its types on it. The Elm package is the same as 1.0.0's apart from the README, whose links now point at these files.

- `attach` limits a page to 1,000 messages a second again, with bursts of twice that, unless you set `maxMessagesPerSecond`. v0.5 limited it to 100, and 1.0.0 not at all. Every session runs on one thread, so a page sending nonstop slows every other session, and past the limit its connection closes with code 1008. `Infinity` turns the limit off, and the other limits stay off unless you set them.
- 1.0.0's release came out without its files: releases here are immutable, and the release workflow tried to add them once it was published, which GitHub refuses. Pushing a version's tag now runs the workflow, which publishes the release itself with the files already on it.

## 1.0.0 (2026-12-04)

The full feature set: components as custom elements, server components over websockets, server-sent events or polling that can call your server code, on Node, Deno or Bun, effects that answer, events routed against the view the page saw, and the JavaScript in TypeScript. It's the first version on the Elm package registry, and from here on each release's version follows `elm diff`.

### Components

- `Jorn.component` packages an app as a custom element, and `register` in `jorn.js` defines it under a name of your choice, so any page or framework uses it like a built-in element (#24, #25, #26, #27). Attributes and properties become messages with `Component.onAttributeChange` and `Component.onPropertyChange`, what the element starts with goes through `update` before the first view, and `Effect.event` talks back. The view goes in a shadow root that adopts the page's stylesheets by default, with slots, parts and `exportparts`. `formAssociated` makes the element take part in forms, with `setFormValue`, the form callbacks as messages, and custom states for `:state()`. `onConnect`, `onDisconnect` and `onAdopt` are messages, and `Component.prerender` writes the element with its first view in a declarative shadow root, which the element takes over. The same program runs on a server in a `<jorn-server-component>`, which passes on the attributes and properties the component listens for.
- Contexts: `Effect.provide`, `Effect.subscribe` and `Effect.unsubscribe` pass values like a theme down a tree of components without threading them through attributes, in any app (#28). They follow the community context protocol, so they work with other libraries' components too, and across the browser and server boundary.

### Server components

- Server-sent events and long polling, for hosts and proxies that don't pass websockets on (#44). `stream` takes `transport: "sse"` or `"polling"`, and `ServerComponent.transport` sets it on a `<jorn-server-component>`. `attach` serves all three on the same path, with the same resumes, heartbeats, origin check, `authorize` and limits, and its new `poll` option sets how long a poll waits.
- A server component's `update` can call server code, like a database, with the effects it already has. `attach` takes `effects`, functions by name, and an `Effect.call` or `Effect.client` that names one runs on the server, once, with the session's `flags` and the `request` that opened its connection. What it returns reaches `update` as a page's answer would. Names the server doesn't have still go to the page.
- Events are routed against the view the page showed when they fired, not the program's newest one, so a click that lands while a patch is on its way reaches what the user clicked. The program numbers what it sends, keeps its recent views and the messages a page that reconnects may have missed, and the server runtime only moves messages.
- `render` gets a program's first view as HTML from the program itself, written by `Element.toString`, so there's one HTML writer.
- The wire protocol is version 2: nodes and event options leave out what's empty, which halves big patches. A page loaded before a deploy is turned away when it reconnects, and needs a reload.
- The server runtime runs on Deno and Bun as well as Node, on their `node:http`, and so does the `jorn` command (#23). CI runs the server's and the command's tests on all three. `session`, which has no transport, lets a server like `Bun.serve` or `Deno.serve` move the messages itself.
- A session whose program throws stops on its own. Its page starts over in a new session, every other session carries on, and `session`'s new `onCrash` gets the error. Before, the exception ended the process, and every session with it. A throw while Elm runs a command still leaves the Elm runtime the sessions share stuck, so then the process stops with the error, for whatever runs it to start it again.
- `attach` limits nothing a page does unless you set `maxSessions`, `maxMessagesPerSecond`, `maxPayload` or the new `maxBuffered`, which takes a page that doesn't read what it's sent for gone. Every session runs on one thread, so a server open to anyone should set them, or limit pages in a proxy in front of it. server/README.md has what sessions and events cost, measured by the new `bench/server.ts`, to set them by. `maxMessagesPerSecond` doesn't count the `painted` messages the server asks for, since the server sets their pace. A session's own memory stays bounded: `maxReplayBytes` keeps at most 1 MiB of messages for a page that comes back, and a program keeps at most 1,024 calls waiting for an answer, and 32 views. `transports` says which ways pages may connect, and log lines quote at most 1,000 characters of what a page sent.
- Pages recover from more of what goes wrong with a connection. One that doesn't open within two heartbeats is given up, like a kept-alive connection the network dropped, which a browser can reuse. A request the browser sends twice, as HTTP clients do when a connection dies before the answer, doesn't run its events twice or lose a poll's messages, since sends are numbered and polls count what they got. And a page that misses a message reconnects for it.

### Effects and events

- `Effect.call` runs a function the page registered and turns what it returns, or what its promise resolves to, into a message. A `CallError` says when nobody registered the function, it threw or rejected, or its value didn't decode. It works the same in the page and on a server, and answers that are ready while the page is away arrive once it's back.
- Event options type-check. They take an `Event.Listener`, which only a handler is, so `Event.debounce 300 (Attribute.class "x")` doesn't compile any more. Attributes carry a phantom type, `Attr kind msg`, and `Attribute msg` is `Attr () msg`, so code that uses `Attribute` doesn't change.
- `start` takes `strict: true`, and `Simulate.strict` does the same in tests: handlers get only the event fields they `include`, as on a server, so a decoder that reads a field it doesn't include fails where it's written.
- `Event.onDoubleClick`, and `Simulate.typing`, `Simulate.change` and `Simulate.check`.
- A field shows what `update` made of a change, as with elm/html. When `update` turns a change down, like a letter in a field that takes only digits, or a box the model won't tick, the field goes back to what the view says once the program has handled its events, so typing ahead of a slow server isn't undone. A field the view leaves alone stays the user's.

### Safety

- Nothing a view sets runs JavaScript, as with elm/html, apart from the document in an `iframe`'s `srcdoc`, which elm/html runs too: give that frame `sandbox` when the HTML comes from outside. Attributes named `on...` and the `innerHTML` and `outerHTML` properties are left out, a `javascript:` or `data:text/html` URL becomes `""` wherever the browser would follow or load it, SVG animations can't set either, and a `script` element a view adds never runs. The patcher applies the same rules to whatever it's sent. `Element.unsafeRawHtml` stays the one way to put unchecked HTML on the page itself.
- `Navigation.load` doesn't follow a `javascript:` or `data:text/html` address, in the program or in the page.
- `Attribute.style` leaves out a declaration that would add others of its own: one whose property isn't a CSS name, or whose value ends it early with a `;` or a brace, or leaves a string, comment or bracket open.
- Element and attribute names a browser would refuse are left out, an element with its children, in the page and in HTML, so a name from outside can't stop an app. `Html`, `Svg` and `MathMl`'s own elements and `Attribute`'s own attributes skip the check.
- The HTML writer writes `<!--` in a script's text as `\u003C!--`, which means the same in JavaScript and JSON, so a value in a JSON-LD block can't make the browser read the rest of the page as script.
- A page's answer reaches the program only for a call the page was sent, so a page can't answer for a server effect.
- `jorn dev` answers only to local names, `localhost`, names ending in `.localhost`, IP addresses and `--host`, so a site can't point a name of its own at your computer and read what `jorn dev` serves.

### Elements, attributes and docs

- `Jorn.Attribute.Svg` has functions for SVG's attributes, and `Attribute.cite` is new.
- Every exposed value has docs, the main functions have examples, and CONTRIBUTING.md has the release steps, with `elm diff` (#33).
- The README describes 1.0, and server/README.md what changes when an app runs on a server: the server's clock and time zone, absolute URLs for HTTP, and `Browser.Dom`, `Browser.Events` and elm/file, which need a page. `Browser.Dom` tasks, `File.Select` and `File.Download` throw on a server and stop the Node process, so the README points to the effects that do those jobs from the page.

### Static sites and the jorn command

- `jorn dev --proxy /api=http://localhost:3000/api` sends requests under a path to another server, websockets included, so an app with server components runs under `jorn dev` next to its own server (#55).
- A `jorn` section in package.json holds the command's settings, and flags win over it (#55).
- A stylesheet that imports `tailwindcss` is built with the Tailwind CLI on its way into the site, with the classes the views use, and `jorn dev` builds it again on every change (#81).
- `Jorn.Static` checks page and asset paths and adds content hashes to URLs itself, on the view instead of the HTML.
- `jorn dev`'s proxy gives the other server its own `Host`, with `jorn dev`'s in `X-Forwarded-Host`, and a page of `jorn dev`'s reaches it with the other server's origin, so `attach`'s origin check lets it in.

### Performance

- Keyed lists skip the children that are the same at both ends, appending and removing at the end take one patch, and reordering takes as few moves as there can be, in O(n log n). An element's unchanged attributes are skipped. `bench/` compares Jorn with elm/html in Chromium, where Jorn went from 1.4 to 4.5 times elm/html's time to 1.1 to 1.8 times, without memos.

### JavaScript

- The patcher, the server runtime and the `jorn` command are TypeScript that only adds types, so Node 22.18 and newer, Deno and Bun run it as it is (#61). A release attaches the package, `jorn-1.0.0.tgz`, compiled to JavaScript with types: `jorn/client`, `jorn/server`, `jorn/build`, `jorn/dev` and the `jorn` command. It attaches `jorn.js` for pages too.
- Each example has an elm-test suite, written with `Jorn.Dev.Simulate` and `Jorn.Dev.Query`, and the Node tests keep only what needs a page or a server.
- The repository builds and tests with Elm 0.19.3, which npm installs, and CI checks 0.19.1 as well. The package takes any Elm 0.19. CI runs on Node 22, 24 and 26, and the tests that need a real browser in Chromium, Firefox and WebKit.

### Breaking changes

- Protocol version 2. Pages loaded before you deploy 1.0 need a reload.
- `Patch.encodeHtml` is `Patch.encodeElement`, since what it gives is JSON.
- A field whose change `update` turns down goes back to what the view says. For a field that's the user's to fill, set `Attribute.defaultValue` or `defaultChecked` rather than `value` or `checked`.
- `attach` no longer limits a page to 100 messages a second and 1 MiB a message. Set `maxMessagesPerSecond` and `maxPayload` to keep those limits.
- Element and attribute names a browser would refuse are left out of views and of HTML.
- A view whose root is a fragment with one child is wrapped in its `jorn-fragment`, as one with more children is, in the page and in HTML.
- Code that wraps an event option around something typed `Attribute msg` has to type it `Attr listener msg`, and choosing between an option and `identity` no longer gives something an element's list takes. The `Event.Listener` docs show both fixes.
- The JavaScript is TypeScript, so `client/jorn.js`, `server/jorn.js` and the `.mjs` files of the `jorn` command are `.ts` files. A Node project installs the package from a release instead of importing the repository's files, and a page gets `jorn.js` from a release or from `jorn build`.
- Attributes and properties that would run JavaScript are dropped (see Safety).

### Fixed

- The messages a program sent in one update reached the page last first. Two navigations from one update went in the wrong order, and on a server an `init` that navigated never showed its first view.
- An included event field holding `NaN` or `Infinity`, like an empty number field's `valueAsNumber`, now arrives as `null`, as it does from a server.
- `jorn dev`'s proxy lets go of the other server's answer when the page leaves, so a server behind it hears that an event stream's page went away.
- Over a websocket, what a page sent straight after its join, like a click as it came back to its session, could arrive in the same packet and be dropped before the server had found the session. It now waits for the join.
- What the page can't apply no longer stops every program compiled into the same file, which share one Elm scheduler. A property the element won't take is skipped with a warning, a client effect or context subscriber that throws is reported like an uncaught exception and the next instruction still runs, and a patch that doesn't fit makes the page ask for the whole view, in client mode too.
- Events and patches count only Jorn's own nodes, so a node another script adds, like a browser extension's, doesn't send a click to the wrong handler.
- A root fragment's second child coming or going no longer replaces its first, with its focus, scroll and what the user typed. A `Navigation.application`'s body is such a fragment, so a banner appearing above a form was enough.
- HTML of a `pre`, `textarea` or `listing` whose content starts with a newline keeps it, since the browser's parser drops the first.

## v0.5 (2026-11-30)

For static sites: hydration, minified builds, a dev server that reloads the page, and testing views and apps without a browser.

- `Jorn.Dev.Query` finds elements in a view, for tests (#29). Selectors match a tag, a namespaced tag, an attribute, a class, an inline style, an `id`, a `data-*` or `aria-*` attribute, a `data-test-id`, or an element's text, which includes the text of inline children, and `and` combines them. Queries find matching elements anywhere, among the children of what another query finds, or anywhere under it. `find` and `findAll` give elements in page order, `findPath` gives where the first one is as the path the page reports events with, `has` and `matches` answer yes or no, and `toReadableString` writes a query like a CSS selector. A view is searched as the page shows it, with fragments spliced, memos built and keys taken off.
- `Jorn.Dev.Simulate` runs an app in a test, without a browser (#30). `simple` and `application` take the `init`, `update` and `view` an app gives `Jorn.simple` and `Jorn.application`, and `start` runs one with its flags. `click`, `input`, `submit` and `event` send an event to the first element a query finds, which its handler decodes as it would in the page, and `message` sends a message, standing in for what an effect would bring back, since effects aren't run. `model` and `view` show where the app is, and `history` lists what happened, with a `Problem` for an event that found no element, no handler, or a handler that couldn't decode it.
- `jorn dev` builds a static site, serves it, and builds it again and reloads open pages whenever a file it's made from changes (#55). It serves the folder the way a static host does, with `index.html` for folders and `404.html` for missing pages, and keeps the last good build up when a change doesn't compile. `--host` and `--port` say where it listens, on port 1234 by default. `dev` in `cli/dev.mjs` does the same from code.
- `jorn build --minify` minifies the scripts it writes, each compiled Elm program and `jorn.js`, with terser and the settings the Elm guide recommends, which takes a compiled program to around a quarter of its size (#55). Hashes in the pages are of the minified files. It finds `terser` the way it finds `elm`, and it's off by default. `build` in `cli/build.mjs` takes `minify` and `terser`.
- Server-side rendering and hydration (#31). `start` and `stream` adopt the HTML already in their element instead of replacing it: the first view keeps every node that fits it, adds its handlers, and changes only what differs, so a page from `jorn build` or a server comes to life without being rebuilt, and what the user typed before the script loaded stays. Any HTML works, including HTML Jorn didn't render: the client mends what the HTML parser did differently, like adjacent text it joined, empty text it dropped and the `tbody` it adds, and replaces what doesn't fit. No markers in the HTML and no change to Elm code. A remount after a reconnect adopts the page's DOM the same way, so focus and scroll stay. `render` in `server/jorn.js` gives a program's first view as HTML, for servers that render pages. Jorn doesn't serialize the model: an app passes the flags its first view came from, for example as JSON in the page. PROTOCOL.md describes adoption. The randomized client tests now start a third of their cases from a view's own HTML and a third from another view's HTML, and check the server's HTML reads the same as `Element.toString`'s. The example site's test checks every page is adopted without a node replaced, and the todos test on a server starts from `render`'s HTML.
- Fixed: a server component's program sending something while its page was away, between a dropped connection and the reconnect, crashed the server. The message now waits for the page like any other.

## v0.4 (2026-10-22)

Routing and static sites: URL routing, static site builds, and talking to a running app through its own ports.

- Code outside a running app can talk to it through the program's own ports (#53). `start` returns the program's ports other than `toJorn` and `fromJorn`, as `Elm.Main.init` would, and so does `session`. `attach` takes `onSession`, called with each session's ports, the flags its `init` got, and the request that opened the socket as the session starts. A function it returns is called when the session ends, and if it throws, the session doesn't start. A stopped program ignores its ports. Nothing changes on the wire.
- `Jorn.Navigation` gives apps URL routing, in the shape of `Browser.application` and `Browser.Navigation` (#54). `Navigation.application` makes a program whose `init` gets the URL and a `Key`, whose `view` gives a `Document` with the page's title, and which hears `onUrlRequest` when someone clicks a link in the app and `onUrlChange` when the address changes. `pushUrl`, `replaceUrl`, `back` and `forward` take the `Key`, and `load`, `reload` and `reloadAndSkipCache` leave the app. The page is where the address lives: it tells the program where it is, takes over clicks on links in the app's element the way elm/browser does, and runs navigation as soon as `update` asks, reporting the address it lands on. In server mode the page sends its address when it joins, and a page that reconnects after moving tells its session. Only apps that import `Jorn.Navigation` need `elm/url`. `Jorn.simple` and `Jorn.application` are unchanged, and share their runtime with it.
- `Jorn.Static` and `jorn build` turn an app into a static site that any static host serves as it is, like GitHub Pages (#68). A site is a small Elm program of its own. `Static.site` lists its pages, each a whole HTML document from a view, and its assets: files and folders to copy, Elm programs to compile, and files of text, like a sitemap. `Static.view` gives what an app made with `Jorn.Navigation.application` shows at any URL, so the pages can come from the app's routes, and one app runs as a client app or builds as a site. `node cli/jorn.mjs build` compiles the site, runs it in Node, and writes each page to its path, as `about/index.html` for `"/about/"`. It copies `client/jorn.js` to `/jorn.js`, and adds a hash of each script and stylesheet to the URLs that pages refer to it by, so a returning visitor never gets new HTML with an old script. It checks every path before it writes anything, and only replaces the last build once the new one is whole. A site can be served from a folder of its domain, like a GitHub project page. In the browser, `start` mounts the app over each page's HTML from the same view, so nothing changes on screen.
- `examples/chat` is a chat room as a server component: each page has its own session, and a few lines of server code pass what one says to all of them through two ports. CI runs it with three pages.
- `examples/site` is a small blog, built as a static site from its routes, with a description, canonical link and Open Graph tags on every page, JSON-LD for posts, and a sitemap. CI builds it with `jorn build`, checks its hashes and tags, and opens every page in jsdom, where the app has to mount without changing anything and then take over the links.

## v0.3 (2026-10-21)

Views and events: memoized subtrees, and handlers that decide `preventDefault` and `stopPropagation` for each event.

- `Event.advanced` makes a handler whose decoder decides, for each event, whether to call `preventDefault` and `stopPropagation`, for cases like preventing the default only when Enter is pressed (#8). It decodes a `Handler`, the message with the two decisions, the way elm/html's `custom` does. The decisions add to the handler's options, which still apply. It's for client mode: the page asks the program as the event fires, and the program answers before the listener returns. In server mode the answer would come too late, so the page doesn't ask, only the options apply, and the message still arrives. On the wire an advanced handler's options have `"advanced": true`, left out otherwise, so every other handler encodes as before.
- `Element.memo` makes part of a view that's only built again when its dependencies change, like elm/html's `lazy` (#11). The dependencies are JSON values, compared by their encoding, since Elm can't compare values of different types. While they're the same, Jorn doesn't call the function or diff what it built, and routing an event into it doesn't build it either: the runtime keeps each memo as it was last built. When they change, it's built once. A memo stands for one node, and changes nothing on the wire. `Element.map` stops at a memo, which maps what it builds when it builds it. The todos example memoizes its items, and a new client test counts how often each row of a 100-row list is built.

## v0.2.1 (2026-10-19)

View additions: MathML elements, raw HTML, rendering a view to an HTML string, and form submits with their fields.

- `Jorn.Element.MathMl` has functions for MathML Core's elements, except `a` and `maction`, in the MathML namespace (#14).
- `Element.unsafeRawHtml` makes an element whose content is a string of HTML, for content like rendered Markdown (#12). The HTML is set as the element's `innerHTML` without being escaped. The element's own attributes and handlers diff as usual, and new HTML replaces the old as a whole, with a new `set-html` patch. A raw node has `html` in place of `children` on the wire, and the patcher refuses any patch aimed inside it.
- `Event.onSubmitFields` handles a form's submission with its fields, as `( name, value )` pairs in the order the browser would submit them, including the button that submitted it (#52). The page collects them, so a server component gets them too, and `Event.formFields` decodes them for any handler that includes `"formFields"`. File inputs are left out.
- `Element.toString` renders a view as HTML, written the way the browser's `innerHTML` writes the mounted view (#15). `toDocumentString` adds `<!doctype html>`, and `toReadableString` indents it for tests and debugging. Text and attribute values are escaped, handlers and properties are left out except the default values the browser reflects into attributes, and tag or attribute names the browser would refuse are dropped. The client tests check every random view's string against jsdom's serialization of the mounted view.

## v0.2 (2026-10-19)

Server components: run an app on a Node server and stream it to the page over a websocket, with reconnects, limits, debounced and throttled events, and elm/http on the server.

- Server mode (#19). `server/jorn.js` runs a `Jorn.simple` or `Jorn.application` program on Node, one instance per connected page, and `stream` in `client/jorn.js` shows it in the page over a websocket. The program doesn't change: commands run on the server, and patcher instructions and `Effect.client` run in the page. `attach` serves a program on a path of an HTTP server, only to pages from the same origin unless you list others, and `session` runs one instance for hosts that move the messages themselves. The socket messages are specified in PROTOCOL.md.
- `Jorn.ServerComponent` (#20). `element` puts a server component in a page as a `<jorn-server-component>`, with its `route`, `flags` and `csrfToken`, and `script` loads the client for pages that don't have it. `defineServerComponent` in `client/jorn.js` defines the element: it connects while it's in the document and keeps its connection when moved. A component talks to the page around it with `Effect.event`, which bubbles out of the element. `decodeEvent` turns an event from the page into a message, for hosts that do their own routing. `attach` takes an `authorize` function, which gets the page's CSRF token.
- `Event.debounce` and `Event.throttle` (#9). They run in the page before anything is sent, so a fast typist doesn't send every keystroke over the socket. `preventDefault` and `stopPropagation` still apply to every event. A held event goes before any event that fires after it, so submitting a form sends the debounced typing first. On the wire they're two optional fields of an event's options, left out when unused, so every other handler encodes as before.
- Reconnects, heartbeats and limits (#21). A page whose connection drops reconnects with backoff and resumes its session: the server replays the messages it missed, or sends the whole view if it missed too many, and a page whose session has ended gets a fresh one, never a stale view. A page that can't apply a patch asks for the whole view. The server pings every socket and the page pings a quiet server, so connections that die silently are found. `attach` takes `linger`, `replay`, `heartbeat`, `maxSessions` and `maxMessagesPerSecond`, and logs when sessions start, resume and end, and why. The container's `data-jorn-connection` attribute says whether the page is `connecting`, `open`, `reconnecting` or `closed`.
- HTTP on the server (#22). `elm/http` works in server mode. It needs the browser's `XMLHttpRequest`, so the first session defines one built on `fetch` when the process has none. It covers everything elm/http uses: every kind of body, headers, statuses, redirects, bytes, timeouts, progress and cancelling. Requests come from the server, so their URLs must be absolute and they carry no cookies. `server/README.md` lists what else is different on the server, such as `Time.here` giving the server's time zone.
- `examples/serve.mjs` also runs the todos app on the server, at `examples/todos/server.html`. CI runs the todos checks in both modes.
- The patcher ignores property names and event fields that lead to a prototype (`__proto__`, `constructor`, `prototype`). Setting `__proto__` on an element used to replace its prototype and break the page. A path step that isn't a child index is now a protocol error.
- CI runs with a read-only token.

## v0.1 (2026-10-18)

Client apps: the full HTML and SVG vocabulary, attributes and ARIA, keyed lists, fragments, effects, and an app runtime.

- Public modules reorganized around what things are instead of mirroring `elm/html` (#1). `Jorn.Html` is now `Jorn.Element`, its element helpers are in `Jorn.Element.Html`, `Jorn.Html.Attributes` is `Jorn.Attribute`, and `Jorn.Html.Events` is `Jorn.Event`.
- Renames: `node` to `element`, `nodeNS` to `namespaced`, the `Html` type to `Element`, and `classList` to `classes`.
- Event options are now attributes of the handler: `Event.preventDefault (onSubmit Submit)`. Options on one handler merge, and an option around anything that isn't a handler is ignored.
- Event routing moved from `Jorn.Event` to `Jorn.Internal.Event`. It becomes public with the server component API.
- The restructure doesn't change the wire protocol. The golden tests in `tests/DiffTest.elm` still pass byte for byte.
- `Element.none` renders nothing, and `Element.fragment` groups siblings without a wrapper element (#2). Both are resolved before diffing, so the wire protocol is unchanged.
- `Element.advanced` builds an element with full control over its namespace, tag, and how its tags are written as HTML (`Normal`, `Void` or `SelfClosing`).
- `Jorn.Element.Keyed`: children matched by key instead of position (#10). Reordering, inserting or removing items moves the existing DOM nodes, so focus and typed input stay with the right item. Three new patch ops, `insert`, `move` and `remove`, documented in PROTOCOL.md. Unkeyed views produce exactly the same patches as before.
- `Jorn.Element.Html` has a function for every standard HTML element (#3), 114 in all. Void elements take only attributes, so `Html.input [ ... ] []` is now `Html.input [ ... ]`. `Html.svg` and `Html.math` start their own namespaces.
- `Jorn.Element.Svg` has a function for every SVG element, in the SVG namespace (#13).
- Global attributes in `Jorn.Attribute` (#4): `none`, `style`, `styles`, `title`, `lang`, `dir`, `data`, `tabindex`, `hidden`, `inert`, and the editing, popover, command and microdata attributes. Several `style` attributes on one element now accumulate into one, the way `class` does, including ones set with `attribute "style"`.
- Element attributes in `Jorn.Attribute` for links, resources, media, forms, meta, templates, tables and dates (#5). Boolean ones reset the DOM property by its own spelling (`readonly` resets `readOnly`). `selected` keeps an option's live selection in step like `checked` does, and `defaultValue`, `defaultChecked` and `defaultSelected` start a control without controlling it.
- `role`, a generic `aria`, and one function per ARIA attribute in `Jorn.Attribute` (#6). They all take a `String`, since ARIA values are tokens like `"mixed"` or `"page"`.
- Event helpers for mouse, keyboard, focus, blur and change (#7), and a `key` decoder. Each helper includes exactly the event fields it decodes, so server mode sends only those.
- `Jorn.Effect` (#17): effects as values. `none`, `batch`, `map`, `fromCmd` for ordinary Elm commands, `focus`, `blur` and `scrollIntoView`, `beforePaint` and `afterPaint`, `event` to dispatch a DOM event from the app's container, and `client` to call a JavaScript function the page registered. The patcher instructions are specified in PROTOCOL.md.
- `Jorn.simple` and `Jorn.application` run an app in the page (#16): mount, route events, update, diff and patch, with one render per animation frame. Your app declares two ports and `start` from `client/jorn.js` does the rest. `connect` is still there for hosting a program yourself.
- The patcher no longer reports events the browser fires because of a patch, like the `blur` Chrome sends when a patch removes the focused element. They used to reach the app with a path into the updated view.
- `examples/todos` replaces `examples/counter` (#18): a complete app on `Jorn.application` showing keyed lists, forms, effects, SVG and ARIA. CI builds it and uses it in jsdom.

## v0.0 (2026-10-10)

First public release. The foundation layer.

- `Jorn.Html`, `Jorn.Html.Attributes`, `Jorn.Html.Events`: a virtual DOM that is ordinary Elm data, with the same shape as `elm/html`.
- `Jorn.Patch`: diff two views into an ordered list of patches and encode them, or a whole tree, as JSON.
- `Jorn.Event`: decode an event reported by the client and route it to the handler that produced it.
- `client/jorn.js`: the browser patcher. Applies patches to the DOM, keeps live form state in step, and reports events back, either as JSON for a server or as live events for Elm running in the page.
- Wire protocol version 0, specified in [PROTOCOL.md](PROTOCOL.md) and pinned by golden tests.
- [examples/counter](examples/counter): the full mount, event, diff loop, in a browser page and headless in Node.

Not yet on the Elm package registry. The registry requires a package's first published version to be 1.0.0, which is why `elm.json` already says `1.0.0`.
