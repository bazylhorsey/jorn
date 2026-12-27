# Jorn

**Write your UI once in Elm. Run each piece in the browser, on the server, or as a static site, and decide when you deploy, not when you write it.** Next, after 1.0: ship new versions without your users noticing.

Jorn is an attempt to build the web framework that doesn't make you choose. Most options today win on one axis by giving up another. Jorn's bet is that with the right language, you can have all of them at once.

> **Status: 1.1.** Jorn has the feature set it set out to have: functions for every element and attribute in the HTML standard, SVG 2 and MathML Core, plus a way to write any other, keyed lists, fragments, memoized subtrees, effects, an app runtime with URL routing, server-side rendering and hydration, static site builds, a dev server, and tests that query views and simulate apps without a browser. Apps run in the browser, as static sites, or on a server, in Node, Deno or Bun, that streams them to the page over websockets, server-sent events or polling, reconnects, catches up, and lets `update` call your server code. Components package an app as a custom element any page or framework can use. All of it is a pure Elm virtual DOM with a tested wire protocol and patcher. The rest of this page describes where it's going. See the [roadmap](https://github.com/bazylhorsey/jorn/blob/main/ROADMAP.md).

## What it looks like

Apps in the Elm Architecture, on a virtual DOM that is ordinary Elm data, so a `view` can be diffed anywhere: in the browser, or on a server streaming patches to the browser.

```elm
port module Main exposing (main)

import Jorn
import Jorn.Element as Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Event exposing (onClick)
import Json.Encode exposing (Value)

port toJorn : Value -> Cmd msg

port fromJorn : (Value -> msg) -> Sub msg

main : Jorn.Program () Int Msg
main =
    Jorn.simple
        { init = 0
        , update = update
        , view = view
        , ports = { toJorn = toJorn, fromJorn = fromJorn }
        }

type Msg
    = Increment

update : Msg -> Int -> Int
update Increment count =
    count + 1

view : Int -> Element Msg
view count =
    Html.button [ onClick Increment ] [ Element.text (String.fromInt count) ]
```

```js
import { start } from "./jorn.js";

start(Elm.Main, document.getElementById("app"));
```

Each click runs `update`, diffs the new view against the old one in Elm, and sends the page one patch: set the button's text.

The same program runs on a server without changes, in Node, Deno or Bun. `attach` from [Jorn's server runtime](https://github.com/bazylhorsey/jorn/tree/main/server) runs one instance of it for each page, and `stream` shows it in the page over a websocket, or server-sent events or polling where websockets can't go:

```js
attach(server, { path: "/app", program: Elm.Main });
```

```js
stream(document.getElementById("app"), "/app");
```

[server/README.md](https://github.com/bazylhorsey/jorn/blob/main/server/README.md) covers the rest: flags, security, reconnects and limits, and what changes when commands run on the server.

| Module | What it does |
|---|---|
| `Jorn.Element`, `Jorn.Element.Html`, `Jorn.Attribute`, `Jorn.Event` | Build views. Ordinary Elm data, like `elm/html`. |
| `Jorn`, `Jorn.Effect` | Run an app in the page: `init`, `update`, `view`, and effects. |
| `Jorn.Patch` | Diff two views and encode the patches as JSON. |
| `Jorn.Navigation` | URL routing: `Browser.application` and `Browser.Navigation` for Jorn. |
| `Jorn.ServerComponent` | Put a server component anywhere in a page, as an element. |
| `Jorn.Static` | Describe a static site in Elm: pages from your views, and the files that go with them. |
| `Jorn.Dev.Query`, `Jorn.Dev.Simulate` | Test views and apps with `elm-test`: find elements, then click, type and submit, without a browser. |
| [`jorn.js`](https://github.com/bazylhorsey/jorn/tree/main/client) | The browser side: apply patches to the DOM and report events back. No dependencies. |
| [`jorn/server`](https://github.com/bazylhorsey/jorn/tree/main/server) | The server side: run a program on Node, Deno or Bun, one session per page, over a websocket, server-sent events or polling. |
| [`jorn`](https://github.com/bazylhorsey/jorn/tree/main/cli) | `jorn build`: write a `Jorn.Static` site to a folder that any static host serves. `jorn dev`: serve it while you work, rebuilt and reloaded on every change. |

[examples/todos](https://github.com/bazylhorsey/jorn/tree/main/examples/todos) is a complete app, written the way Jorn apps are meant to be. Underneath, the page and the program only exchange messages: events go in, and only what changed comes back out. On a server they're JSON. This is the first click on the counter above:

```
page -> app {"event":{"path":[],"name":"click","event":{}},"seen":1}
app -> page {"seq":2,"patches":[{"op":"set-text","path":[0],"text":"1"}],"instructions":[],"painted":false}
```

That's what lets the same program run on a server, with a websocket in between.

The wire format is specified in [PROTOCOL.md](https://github.com/bazylhorsey/jorn/blob/main/PROTOCOL.md).

### Using it

Add the Elm package to your app, and `elm/json` for its ports:

```
elm install bazylhorsey/jorn
elm install elm/json
```

URL routing with `Jorn.Navigation` also needs `elm/url`.

The JavaScript side comes with each [release](https://github.com/bazylhorsey/jorn/releases). `jorn.js` is the script for the page, with its types in `jorn.d.ts`. `jorn-1.1.0.tgz` is a package with that script as `jorn/client`, the server runtime as `jorn/server`, and the `jorn` command, for Node 22.18 or newer, Deno and Bun:

```
npm install https://github.com/bazylhorsey/jorn/releases/download/1.1.0/jorn-1.1.0.tgz
```

Bun installs it with `bun add` and the same address. Deno runs it once npm has installed it, since Deno can't install a package from an address.

It's written in TypeScript that only adds types, so Node, Deno and Bun run it from a clone as it is: `node path/to/jorn/cli/jorn.ts build`, after an `npm install` at the clone's root. [examples/todos](https://github.com/bazylhorsey/jorn/tree/main/examples/todos) shows the wiring, and `examples/serve.ts` runs it both ways. To build an app as a static site, see [cli/README.md](https://github.com/bazylhorsey/jorn/blob/main/cli/README.md) and [examples/site](https://github.com/bazylhorsey/jorn/tree/main/examples/site). To test views and apps with `Jorn.Dev.Query` and `Jorn.Dev.Simulate`, add `elm-explorations/test` to your `test-dependencies` and run `elm-test` as usual.

## When to use it

As of 1.0, Jorn's strength is running an app on a server, or keeping that choice open. It's a good choice for:

- **Internal tools and admin dashboards.** `update` runs on your server and asks your server code for what it needs, like a database query, with `Effect.call`, so there's no API to build, and the page needs only a small script.
- **Widgets inside an existing site.** `<jorn-server-component>` drops a server-run component into a page from any stack: a quote calculator, a booking form, a support panel. Where a proxy doesn't pass websockets on, it streams over server-sent events or polling instead.
- **Components for teams on other frameworks.** `Jorn.component` packages an app as a custom element that React, Vue or a plain page uses like a built-in one, with attributes, properties, events, slots and forms. It can run in the page or, without its slots and forms, on your server.
- **Logic that has to stay private.** In an app that runs on your server, pricing rules, exam answers or licensed features never leave it. The page sees only what they render.
- **Live status pages.** Each session fetches from your backends with `elm/http` and sends the page only what changed.
- **Apps that may move between the browser and the server.** In client mode the program runs in the page, and moving it to a server later changes how it's started, not the program. A client-mode app can also put server components in its view, so one page can mix both.
- **Live multi-user apps**, like chat. Server code reaches every open session through the program's own ports, so what one person does can reach everyone. [examples/chat](https://github.com/bazylhorsey/jorn/tree/main/examples/chat) is a chat room with a few lines of server code.
- **Content sites with interactive parts**, like blogs, docs and portfolios. `jorn build` writes a whole HTML page for every route, for search engines and the first paint, and the app adopts that HTML in the browser instead of rebuilding it. `--minify` shrinks the scripts and leaves out the parts of `jorn.js` the pages don't use, a stylesheet that imports Tailwind CSS is built with its CLI, and `jorn dev` rebuilds and reloads the page as you work. [examples/site](https://github.com/bazylhorsey/jorn/tree/main/examples/site) is a small blog built that way.

It's not a good choice, yet or at all, for:

- **Views built with elm/html libraries** like elm-ui or elm-css. They produce elm/html's `Html`, which Jorn can't render.
- **Debugging with Elm's time-travel debugger.** It only works with `Browser` programs, and Jorn's aren't.
- **Offline use, or slow and flaky connections, in server mode.** Every click is a round trip. An app that runs in the page doesn't have that limit.

**On a server, a few things change.** Handlers get only the event fields they ask for with `Event.include`, which the ones in `Jorn.Event` already do. Commands use the server's clock, time zone and network, so `Time.here` gives the server's zone and HTTP URLs must be absolute. `Browser.Dom`, `Browser.Events` and `elm/file` need a page: `Browser.Events` subscriptions never fire there, and `Browser.Dom` and `elm/file` stop the server's process. Jorn's own effects do those jobs from the page: `Effect.focus`, `Effect.scrollIntoView`, and `Effect.call` for anything else. [server/README.md](https://github.com/bazylhorsey/jorn/blob/main/server/README.md#commands-on-the-server) has the whole list.

After 1.0, Jorn widens this (see the [roadmap](#roadmap)). `jorn codecs` writes JSON encoders and decoders for your own types, with TypeScript types for the server code on the other end ([cli/README.md](https://github.com/bazylhorsey/jorn/blob/main/cli/README.md#codecs-for-your-types)). Next come sessions that survive a deploy.

## The problem, in plain terms

When you build a web app today, you make an early, expensive decision about **where your UI runs**.

- **In the browser** (React, Vue, Svelte, classic Elm). Fast, interactive, and able to work offline. But all of your UI code ships to the page, you build an API layer to talk to your server, and you keep the two sides in sync.
- **On the server** (Phoenix LiveView, Laravel Livewire, Hotwire). The server renders the UI and sends small updates, over a websocket or ordinary requests. Little client code of your own, and no API layer. But most clicks are a round trip, and where the server holds the state, as in LiveView, a deploy [can lose](https://hexdocs.pm/phoenix_live_view/deployments.html) what isn't also kept in the URL, a form or a database.
- **A mix** (React Server Components, Next.js). Pick per component. What a server component passes to a client one [has to be serializable](https://react.dev/reference/rsc/use-client#serializable-types), and keeping to that is up to you more than to the type checker.

And in most setups you also maintain some glue: REST or GraphQL schemas, serializers, versioning, and deploy choreography so old clients don't break against new servers.

## The claim

Jorn aims to do all three of these together. The first works today. The second works for apps on a server, and the rest is planned (see the [roadmap](#roadmap)). [Lamdera](https://lamdera.com) already does the second and third for Elm, on a platform of its own.

**1. Components that can run anywhere, unchanged.** The same component runs as a browser app, as a server component streaming updates, or as static HTML that wakes up in the browser. Moving it between those changes how it's started, not the program, as long as it keeps to [what works on a server](https://github.com/bazylhorsey/jorn/blob/main/server/README.md#what-runs-where). The compiler doesn't check that part: a handler that reads an event field it didn't ask for only fails on a server, which is why `start` and `Jorn.Dev.Simulate` have a strict mode that fails earlier.

**2. No API layer.** On a server, `update` runs there, next to your data, and only events and patches cross the network. For apps in the browser, the plan is to generate the code that encodes and decodes the types both sides share, so the compiler checks what crosses the network, with no REST endpoints to design and no schemas to keep in sync.

**3. Deploys that don't drop anyone.** This one is all ahead. When you ship a new version, every connected user should keep their state, moved to the new version by a migration function that the compiler checks handles every case. Lamdera does this, and Erlang can upgrade running code along with its state. In most web frameworks, it's something you'd build yourself.

The concrete bar: match the best server-component frameworks at live, server-rendered UI, Lamdera at type-safe full stack, and React at client-side apps, without making you choose between them up front.

## Why Elm makes this possible

If you've never used Elm: it's a small, purely functional language for web apps, best known for a compiler with famously friendly error messages. It has no null and no exceptions to catch: a function that can fail says so in its type, and a `case` has to cover every possibility. Programs can still crash, on `modBy 0`, a recursion too deep for the stack or a `Debug.todo`, but it's rare in practice. Its architecture also gave [Redux](https://redux.js.org/understanding/history-and-design/prior-art) some of its ideas.

The three ideas above are hard in most languages for the same reason: values can hold things that don't survive a trip over the network or a version upgrade (open connections, mutable references, closures over live state), and nothing tells you. In Elm:

- **State is mostly plain data.** Records, lists and custom types can be sent to a browser, saved, or migrated to a new version. A model can hold things that can't, like a function or a `Navigation.Key`, but its type says so, so a tool that generates encoders or migrations can turn it down before you deploy.
- **Every side effect is a value** describing what should happen, not the act of doing it. So `update` can be tested without mocks, and its effects run on whichever machine the component lives on.
- **The compiler checks all of your Elm code**, so it can check generated encoders and migrations too. What comes in from outside, through a port or as JSON, goes through a decoder, which has to say what happens when it doesn't fit.

Elm's syntax and guarantees are also, frankly, a joy. That matters: a framework is something you live in every day.

## "Isn't Elm dead?"

No. Elm went quiet for years after 0.19.1 in 2019, but [Elm 0.19.2](https://elm-lang.org/news/faster-builds) shipped in July 2026 with faster builds, [0.19.3](https://elm-lang.org/news/another-step-towards-elm-v1) followed in October, and Evan Czaplicki has laid out a path to Elm 1.0 as a series of small releases. The 0.19.3 announcement also describes his work on bringing "the Elm experience" to the server and database, with [Acadia](https://acadia.engineering) and [elm-simple-server](https://github.com/acadia-engineering/elm-simple-server).

Jorn is built to work with that direction, not around it. It needs nothing beyond what the compiler already provides, so it should keep working as Elm moves toward 1.0. CI tests it with both 0.19.1 and 0.19.3.

## For the Elm community: what this is not

**It's not a fork.** Jorn's Elm code is an ordinary package with no kernel code, playing by the package registry's rules. The pieces that can't be pure Elm (the browser patcher, the server runtime) live outside the Elm package, as elm-review's command line tool does. Everything compiles with the ordinary Elm compiler.

**It's not a replacement for `elm/html`.** If you're building a normal browser app, `elm/html` is great. Jorn has its own `Element` type because `elm/html` values are opaque: a package can't look inside one to compare it with another. Jorn's are ordinary data, so they can be compared and diffed anywhere, including on a server.

**It's not a new architecture.** It's The Elm Architecture (`init`, `update`, `view`), extended so `view` can run somewhere other than the browser.

## Jorn and Lustre

[Lustre](https://github.com/lustre-labs/lustre) is a web framework for Gleam, and Jorn wouldn't exist without it. Lustre took Elm's architecture and showed that one component can run in the browser, as a custom element or on a server. Jorn brings that back to Elm. Its API follows Lustre's, and parts of its code are derived from Lustre's (see [Standing on shoulders](#standing-on-shoulders)).

Both have a virtual DOM that's plain data, managed effects, server components, custom elements, hydration, memoized views, and tests that run without a browser. These are the main differences from Lustre 5.8, which runs on both Erlang and JavaScript:

| | Jorn | Lustre |
|---|---|---|
| **Putting an app on a server** | `attach(server, { path, program })` handles the connections and sessions. | You connect its runtime to the web server you choose. That's more code, and more control. |
| **When a connection drops** | The page gets its session back, with the state it had and the updates it missed, if it returns within 30 seconds. You can change how long. | The page reconnects by itself. Keeping its state until then is up to your server code. |
| **Where websockets are blocked** | Server-sent events and polling carry clicks and typing back to the server too, so the whole app works. | Server-sent events and polling only bring updates to the page. |
| **Static sites** | `jorn build` writes the pages and the app that takes them over in the browser, and `jorn dev` reloads them as you work. | Lustre renders views to HTML, and its dev tools bundle apps and reload them as you work. Writing the pages to files, and pairing them with an app that hydrates them, is up to you. |
| **Links from users** | `javascript:` URLs are blanked in links and other attributes that load a URL. | URLs are used as given, so check the ones your users supply. |
| **Language** | Elm's community packages can't contain JavaScript, and your own code reaches it through ports. | Gleam code can call JavaScript or Erlang directly, whichever it's compiled to. That reaches more libraries, and relies on you to give them the right types. |

Jorn is the better choice when:

- **You already write Elm.** Your models and decoders carry over as they are, and so do most packages that don't render views. Commands go through `Effect.fromCmd`, and views move from elm/html to Jorn's elements, which look much the same.
- **You want live server apps without writing the connection code.** `attach` adds them to the HTTP server you already have on Node, Deno or Bun. Resuming a session after a dropped connection, checking a page's origin, and carrying clicks and typing where websockets are blocked are built in.
- **You're building a content site with interactive parts.** `jorn build` writes each page's HTML together with the app that takes it over in the browser, and `jorn dev` reloads them as you work.
- **You want the compiler to keep `panic` out of production.** Elm's version is `Debug.todo`, and `elm make --optimize`, which `jorn build` uses, won't compile your code while it's in there. Gleam allows `panic` and `let assert` in production, which is handy when you're sure a case can't happen.

Lustre is the better choice when:

- **You want the BEAM.** Its server components can run as Erlang processes, with supervision and preemptive scheduling. Jorn's sessions share one JavaScript thread, so a slow `update` holds up the others.
- **You want one language for everything.** With Gleam on both sides, on Erlang or JavaScript, a server component can query your database directly and share types with the rest of your backend. In Jorn, that work is JavaScript or TypeScript functions, called with `Effect.call`.
- **Several people share one live component.** One Lustre runtime can serve many pages at once. Jorn runs a session for each page and passes messages between them.
- **You want something more established.** Lustre has been around since 2022, with a community and packages built around it.

The two haven't been benchmarked against each other, so this makes no claim about speed.

## How it works

```mermaid
flowchart LR
    subgraph Server["Server (Node, Deno or Bun)"]
        A["Your Elm component<br/>init / update / view"] --> D["Diff<br/>(pure Elm)"]
    end
    D -- "patches (JSON)" --> P["Browser patcher<br/>(small JS)"]
    P -- "events" --> A
    P --> DOM["The page"]
```

Your component's `view` produces a tree of plain Elm data. When state changes, Jorn compares the old tree with the new one and produces a small list of patches ("set this text," "add this attribute," "append these children"). A tiny script in the browser applies them to the page and reports user events back.

The important part: **the browser runs the exact same pipeline.** In client mode, the component runs in the browser and sends patches to the same patcher, locally. One rendering path, one protocol, everywhere. That's what makes moving a component between server and client a change to how it's started.

On the server, a small JavaScript runtime runs each connected user's session as its own instance of your Elm program. A session whose `update` or `view` throws stops without taking the others with it, though a throw while Elm runs a command [stops the process](https://github.com/bazylhorsey/jorn/blob/main/server/README.md#when-a-program-throws). The plan after 1.0 is for the runtime to snapshot each session's state and migrate it across deploys, so a lost session can start again from its last snapshot.

## Roadmap

| Version | What | Status |
|---|---|---|
| v0.0 | Pure Elm virtual DOM, diff, wire protocol, event routing, and the browser patcher | **Done** |
| v0.1 | HTML and SVG elements and attributes, keyed lists, effects, and an app runtime | **Done** |
| v0.2 | Server components: a Node runtime over a websocket, with reconnects, limits and elm/http | **Done** |
| v0.2.1 | MathML elements, raw HTML, rendering to HTML strings, and form submits with their fields | **Done** |
| v0.3 | The rest of the view layer: memoized subtrees and per-event `preventDefault` | **Done** |
| v0.4 | URL routing, static site builds, and messaging a running app from JavaScript | **Done** |
| v0.5 | Static sites: server-side rendering with hydration, minified builds, a dev server that reloads the page, and querying and simulating apps in tests | **Done** |
| v1.0 | The full feature set: components as custom elements (shadow DOM, slots, forms, lifecycle and contexts), calling server code from `update`, server components over server-sent events and polling, the server on Deno and Bun as well as Node, a dev server for apps on a server with Tailwind CSS in builds, the JavaScript written in TypeScript, and the Elm package registry | **Done** |
| v1.1 | A function for every HTML, SVG and MathML element and attribute, and codecs generated from your types | **Done** |
| After 1.1 | Sessions kept across deploys with typed migrations, and typed SQL queries | Future work |

Server components already need no API layer: `update` runs on the server, and only events and patches cross the network. Generated codecs give apps running in the browser the next best thing: the JSON they send and get back is checked against your Elm types on both ends. After 1.1, typed migrations will let a deploy keep every session. Those finish the "no API layer" and "deploys that don't drop anyone" parts of the claim above, once the full feature set is done. Throughout, the aim is for Jorn to be as fast as Elm allows, and [`bench/`](https://github.com/bazylhorsey/jorn/blob/main/bench/README.md) measures how close it is to elm/html. Feature-by-feature status is in [ROADMAP.md](https://github.com/bazylhorsey/jorn/blob/main/ROADMAP.md).

## Standing on shoulders

Jorn exists because of work it borrows from directly.

- **[Elm](https://elm-lang.org)** and The Elm Architecture, which make everything above possible.
- **[Lustre](https://github.com/lustre-labs/lustre)** for Gleam is the model for Jorn's API. The module layout (`Element`, `Attribute`, `Event`, `Effect`, `Component`, `ServerComponent`, `Dev.Query`, `Dev.Simulate`), components as custom elements, and server components over WebSocket, server-sent events or polling all follow Lustre's design. The modules that make up that API, and the custom elements in `jorn.js`, are derived from Lustre. The list is in [LICENSE](https://github.com/bazylhorsey/jorn/blob/main/LICENSE), with Lustre's copyright and license notice.
- **[Lamdera](https://lamdera.com)** proved typed client/server communication, with no schemas to write, and type-checked migrations ("Evergreen") for Elm.
- **[elm-pages](https://elm-pages.com)** proved full-stack Elm with server rendering and hydration.

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](https://github.com/bazylhorsey/jorn/blob/main/CONTRIBUTING.md) for setup and how the tests pin the wire format.

## License

[BSD-3-Clause](https://github.com/bazylhorsey/jorn/blob/main/LICENSE). Parts of Jorn are derived from [Lustre](https://github.com/lustre-labs/lustre), copyright 2022 Hayleigh Thompson, under the MIT License. The same file lists them and has Lustre's full notice.

`jorn.js` carries both licenses in a comment at its top, which `jorn build --minify` keeps, and `jorn build` puts a short notice on each compiled app. If you build with `elm make` or another minifier instead, keep the notices with what you publish: `elm make` leaves comments out of what it compiles.
