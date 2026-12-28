# Roadmap

Where Jorn is, feature by feature. The [README](README.md#roadmap) has the version-level view.

Statuses: **done** is available today. **partial** is available with a stated difference. **todo** is not started.

## Views

| Feature | Status | Notes |
|---|---|---|
| Elements with any tag (`element`) and namespaced elements (`namespaced`) | done | For custom elements, and anything the modules below don't have. |
| Text nodes | done | |
| `Element.map` | partial | Eager: walks the subtree, but not into memos, which map what they build when they build it. A fully lazy map needs kernel code, which a pure package can't use. |
| HTML element helpers | done | `Jorn.Element.Html` has every element in the HTML standard. Void elements (`br`, `img`, `input`, ...) take only attributes. |
| SVG element helpers | done | `Jorn.Element.Svg`, and SVG 2's attributes in `Jorn.Attribute.Svg`, apart from the `xlink:` and `xml:` ones it deprecates. |
| MathML element helpers | done | `Jorn.Element.MathMl`, the elements of MathML Core, and its attributes in `Jorn.Attribute.MathMl`. |
| `none`, `fragment` and `advanced` | done | Fragments are spliced into their parent before diffing, so they never appear on the wire. |
| Keyed children | done | `Jorn.Element.Keyed`. Moves DOM nodes instead of rewriting them, with the fewest moves the order allows. |
| Memoized subtrees | done | `Element.memo`, with JSON values as dependencies, compared by their encoding. While they're the same, the subtree isn't built or diffed, and events inside it don't build it either. |
| Raw HTML | done | `Element.unsafeRawHtml`, for content like rendered Markdown. The HTML isn't escaped, and its content is replaced as a whole when it changes. |
| Render to an HTML string | done | `Element.toString`, `toDocumentString` and `toReadableString`. Matches what the browser's `innerHTML` gives for the mounted view, checked against jsdom on random views. The base for server-side rendering. |

## Attributes

| Feature | Status | Notes |
|---|---|---|
| Any attribute (`attribute`) and any property (`property`) | done | |
| Nothing a view sets runs JavaScript | done | As in elm/html: `on...` attributes and the `innerHTML` and `outerHTML` properties are left out, and `javascript:` and `data:text/html` URLs become `""`, in Elm, so HTML strings, the diff and the wire agree, and again in the patcher. A `script` a view adds never runs. `Element.unsafeRawHtml` is the one way to put unchecked HTML on the page. The exception, as in elm/html, is the document in an `iframe`'s `srcdoc`, whose scripts run. |
| `class` and `classes` | done | Multiple `class` attributes on one element accumulate, and so do `style` attributes. |
| `id`, `href`, `type_`, `name`, `placeholder`, `for` | done | |
| `value`, `checked`, `disabled` | done | Encoded so server-rendered HTML and the live DOM agree. |
| Global attributes (`style`, `title`, `hidden`, `tabindex`, `lang`, `data-*`, ...) | done | `style` declarations accumulate into one attribute, like `class`. `Attribute.none` for conditionals. |
| Form, media, link, and table attributes | done | Every one in the HTML standard, with those of frames, scripts, lists and image maps. Plus `defaultValue`, `defaultChecked` and `defaultSelected` for controls you don't keep in step with your model. |
| ARIA attributes and `role` | done | One function per ARIA attribute, all taking a `String`, plus `aria` for any other. |

## Events

| Feature | Status | Notes |
|---|---|---|
| `on` and `custom` | done | Options are static, so the client can decide `preventDefault` instantly without a round trip. An option only takes a handler, so one put around anything else doesn't compile. |
| `onClick`, `onInput`, `onCheck`, `onSubmit` | done | |
| Submitting a form with its fields | done | `Event.onSubmitFields`, and `Event.formFields` for other handlers. The page collects the fields, so it works the same in server mode. File inputs are left out. |
| `preventDefault` and `stopPropagation` | done | Static, through `custom`, or decided per event with `advanced` in client mode. In server mode the answer would arrive too late, so only the static options apply. |
| Mouse, keyboard, focus, blur, and change helpers | done | Keyboard helpers include `key`, so server components get it. |
| Debounce and throttle | done | `Event.debounce` and `Event.throttle`. They run in the page, so dropped events never reach a server. |
| Only the fields a handler includes, in the page too | done | On a server, handlers get only the fields in their `Event.include`. `start`'s `strict: true` and `Simulate.strict` do the same in the page and in tests, so a decoder that reads a field it doesn't include fails before the app reaches a server. |
| Emitting custom events from a component | done | `Effect.event`, from the component's element, or from the `<jorn-server-component>` showing it. They bubble out of the shadow root. |

## Wire protocol and routing

| Feature | Status | Notes |
|---|---|---|
| Mount (encode a whole tree) | done | `Jorn.Patch.encodeElement` |
| Diff and patch encoding | done | `Jorn.Patch`, specified in [PROTOCOL.md](PROTOCOL.md) |
| Event decoding and routing | done | Built into the runtime, in both modes, and public as `Jorn.ServerComponent.decodeEvent` for hosts that route events themselves. |

## Runtime

| Feature | Status | Notes |
|---|---|---|
| App runtime (`init`, `update`, `view` programs) | done | `Jorn.simple` and `Jorn.application`, started in the page with `start` from `jorn.js`. One diff per animation frame, however many messages arrive. |
| Effects (`Effect.none`, `batch`, `map`, ...) | done | `Jorn.Effect`: Elm commands, focus and scrolling, paint timing, custom events, and functions the page registers, with `client`, or with `call`, which sends `update` what the function gives back, on a server too. Contexts go between components with `provide` and `subscribe`, by the community context protocol, so they work with other libraries' components too. |
| Browser patcher (small JavaScript) | done | [client/jorn.ts](client/jorn.ts). Checked against [tests/Reference.elm](tests/Reference.elm)'s semantics with randomized diffs in `client/test/`. |
| Server components in a page (`Jorn.ServerComponent.element`, `<jorn-server-component>`) | done | Connects while it's in the document, and keeps the connection when it moves. |
| Server runtime over a websocket (Node, Bun, Deno) | done | [server/jorn.ts](server/jorn.ts), with `stream` in the page, on Node and on Deno's and Bun's `node:http`, which CI tests all three on. Pages reconnect to their sessions and catch up, heartbeats and limits keep the server healthy, and elm/http works on the server. `session` runs a program with no transport, for a server like `Bun.serve` or `Deno.serve` to move its messages itself. |
| Components as custom elements (attributes, properties, slots, form association) | done | `Jorn.component`, defined in the page with `register` from `jorn.js`. Attributes and properties become messages, the view goes in a shadow root that takes the page's stylesheets, and the element can take part in forms, have states for `:state()`, and name parts for `::part`. `Component.prerender` writes it as HTML with a declarative shadow root, which the element takes over. A component also runs on a server, in a `<jorn-server-component>`. |
| Server-side rendering and hydration | done | `start` and `stream` adopt the HTML already in their element: nodes that fit the first view are kept and get their handlers, and only what differs is changed. Works with any HTML, from `jorn build`, a server, or elsewhere. `render` in [server/jorn.ts](server/jorn.ts) gives a program's first view as HTML. Apps pass their own flags into the page, since Jorn doesn't serialize the model. |
| Server components over server-sent events or polling | done | For hosts and proxies that don't allow websockets. `attach` serves all three, and `stream`'s `transport` or the element's `ServerComponent.transport` picks one. Sessions resume, heartbeats and limits hold, and refusals say why, as over a websocket. |
| URL routing | done | `Jorn.Navigation`, in the shape of `Browser.application` and `Browser.Navigation`: `init` gets the URL, link clicks become `onUrlRequest`, `onUrlChange` follows every change of address, and the view sets the title. Works in server mode: the page reports where it is and which links were clicked. |
| Static site build | done | `Jorn.Static` describes a site in Elm, and `jorn build` from [cli/](cli) writes it to a folder any static host serves: a page for each route from the app's own view, the app compiled, and a hash in each script's and stylesheet's URL. The app adopts each page's HTML as it starts. |
| Calling server code from `update`, like a database query | done | `Effect.call` and `Effect.client` name the work, and the host does it: functions given to `attach`'s `effects` in server mode, which get the session's flags and request, or the page's `effects` in client mode. The answer comes back to `update` as a message. |
| Messaging a running app from JavaScript | done | Through the program's own ports. `start` returns them, and `attach` hands each session's ports to server code as it starts, so a server can reach every open page. The chat example passes messages between pages this way. |

## Tooling and testing

| Feature | Status | Notes |
|---|---|---|
| Query a view (find by tag, class, id, text, ...) | done | `Jorn.Dev.Query`: selectors for tags, classes, attributes, styles and text, combined with `and`, and queries for children and descendants. `find`, `findAll` and `findPath` search a view as the page shows it, and `toReadableString` prints a query like a CSS selector. |
| Simulate an app (send messages and events, inspect model and view) | done | `Jorn.Dev.Simulate` runs an app in `elm-test`: clicks, input, submits and any event go to the element a query finds, and its handler decodes them. Effects aren't run, so a test sends what they'd bring back with `message`. |
| Dev server and build command | done | `jorn build` builds an app as a static site, and `--minify` minifies its scripts with terser, keeping only the parts of `jorn.js` the site imports. A stylesheet that imports Tailwind CSS is built with the Tailwind CLI, with the classes the views use. `jorn dev` serves it, rebuilds it on every change and reloads the page, and sends paths it's given to another server, websockets included, so an app's API and server components work through it. Settings can go in package.json. |
| JavaScript written in TypeScript, with built files on each release | done | The page's script, the server and the `jorn` command are TypeScript, which Node 22.18, Deno and Bun run as it is, and `npm run package` builds the JavaScript package each release attaches. |

## After 1.0

These build on the 1.0 feature set.

| Feature | Status | Notes |
|---|---|---|
| Generated encoders for types shared by the browser and the server | done | `jorn codecs` reads your types and writes JSON encoders and decoders for them as plain Elm, and TypeScript types for the same JSON, for server code that `Effect.call` runs. It stops at anything that isn't data, like a function in the model, and says where it is. `--check` keeps them up to date in CI. |
| Keeping sessions across a deploy | done | A `Jorn.resumable` program's sessions are saved when `attach` closes, to a store it's given, and a page that comes back to the next server, maybe running a newer version, picks up its session, with the program's `restore` in place of `init`. `jorn codecs` writes the model's encoder and decoder. A model the new decoder can't read starts its page over. |
| Session snapshots and typed migrations across deploys | done | Snapshots are done (above). `jorn codecs --new-version` keeps each version of a model's types in `migrations/`, with a typed migration from each to the next that the compiler checks, and `Codecs.Migrations` reads a model saved by any of them (#32). |
| Typed SQL queries | todo | Elm functions and decoders generated from `.sql` files and the types the database reports for them, running through server effects. Until then, a TypeScript SQL tool in a server effect, typed with the types `jorn codecs` writes, checks both ends ([cli/README.md](cli/README.md#server-code-typed)). |

## Performance

The goal is for Jorn to be as fast as Elm allows. [`bench/`](bench/README.md) renders the same table with Jorn and with elm/html through the cases framework benchmarks usually measure, and has the latest numbers. The diff skips attributes that are the same as last time, keyed children whose keys didn't change at either end of a list are diffed in place, and reordering n keyed children takes O(n log n) with the fewest moves there can be. `Element.memo` skips the parts of a view whose dependencies didn't change, so in a long list where one item changes, only that item is built and diffed.
