# client/jorn.ts

The browser side of Jorn. It applies [Jorn's wire protocol](../PROTOCOL.md) to the DOM and reports events back. One small ES module, no dependencies.

Pages load it as `jorn.js`, which is this file with its types taken out. Types are all the TypeScript adds. Each release attaches `jorn.js`, with its types in `jorn.d.ts`, and has it in its package as `jorn/client`, and `jorn build` writes it into every site.

## Starting an app

For an app built with `Jorn.simple` or `Jorn.application`, `start` is all the page needs:

```js
import { start } from "./jorn.js";

const app = start(Elm.Main, document.getElementById("app"), {
  flags: { user: "Ada" }, // what your init expects
  effects: {
    copy: (text) => navigator.clipboard.writeText(text), // for Effect.client
    readClipboard: () => navigator.clipboard.readText(), // Effect.call gets what it resolves to
  },
});

app.shutdown(); // stop the program and empty the container
```

The program has to declare two ports, `toJorn` and `fromJorn` (see the `Jorn` module). If yours have other names, pass `ports: { toJorn: "...", fromJorn: "..." }`.

The container can already hold the app's HTML, as each page from `jorn build` does (see [cli/](../cli)). `start` mounts the app over it, and when the app's view at that address is the same, nothing changes on screen.

## Talking to a running app

The page talks to a running app the way it would to any Elm program: through the program's own ports. Any port it declares besides `toJorn` and `fromJorn` is in `app.ports`, as it would be from `Elm.Main.init`:

```elm
port notify : (Value -> msg) -> Sub msg

port saved : Value -> Cmd msg
```

```js
const app = start(Elm.Main, document.getElementById("app"));

app.ports.notify.send({ text: "New version available" }); // into the program
app.ports.saved.subscribe((draft) => localStorage.setItem("draft", JSON.stringify(draft))); // out of it
```

Elm leaves out ports the program never uses. After `shutdown`, the program ignores its ports.

When the program runs on a server, the page can't reach its ports. Server code can, with `attach`'s `onSession` (see [server/](../server#talking-to-sessions)).

## URL routing

An app made with `Jorn.Navigation.application` owns the page's address. `start` and `stream` need nothing extra for it: the page tells the app where it is, and once the app says it routes, the page takes over clicks on links inside the container and the browser's back and forward buttons, and sets `document.title` from the view.

A click is left to the browser when a handler already prevented its default, when a modifier key or a button other than the main one was used, when the link has a `target` or `download` attribute, or when the link is inside a `<jorn-server-component>` in the app. Links outside the container aren't touched.

The app's address is always the browser's: `pushUrl` and the rest change the address, and the page reports where it landed. Routing needs an `http` or `https` address, so serve the page rather than opening it as a file.

## Showing an app that runs on a server

When the same program runs on a server with [Jorn's server runtime](../server), `stream` connects the page to it:

```js
import { stream } from "./jorn.js";

const app = stream(document.getElementById("app"), "/app", {
  flags: { theme: "dark" },                           // sent to the server, which decides whether to use them
  csrfToken,                                          // optional, for the server's authorize check
  effects: { copy: (text) => navigator.clipboard.writeText(text) }, // Effect.client still runs here
});

app.close(); // disconnect and empty the container
```

A relative address is resolved against the page, and `http` becomes `ws`. `csrfToken` goes to the server's `authorize` check.

If the connection drops, or doesn't open within two heartbeats, the page reconnects, backing off up to five seconds between tries, and picks up its session where it left off: the server sends what it missed, or the whole view if that's too much. A message that goes missing on the way brings the page back the same way. If a patch doesn't fit the page, because something else changed the DOM, the page asks for the whole view, and if that doesn't fit either, it waits for the next one rather than asking again, until it reconnects. Clicks and other events during a disconnect are lost, but anything typed stays in its field. If the page has to start a new session, for example because the server restarted, it sends its flags again. Pass `flags` as a function to send what's current rather than what was there when the page loaded. Style the waiting state with the container's `data-jorn-connection` attribute, which is `connecting`, `open`, `reconnecting` or `closed`:

```css
[data-jorn-connection="reconnecting"] { opacity: 0.5; pointer-events: none; }
```

The page only applies patches and sends events back: `update`, `view` and commands run on the server, and focus, scrolling and `Effect.client` run here.

## Server components as elements

`defineServerComponent` defines `<jorn-server-component>`, the element `Jorn.ServerComponent.element` makes. Each one streams the component at its `route` into itself while it's in the document:

```html
<jorn-server-component route="/chat" flags='{"room":"elm"}'></jorn-server-component>

<script type="module">
  import { defineServerComponent } from "./jorn.js";

  defineServerComponent({ effects: { copy: (text) => navigator.clipboard.writeText(text) } });
</script>
```

It disconnects when it's removed, and moving it, for example in a keyed list, keeps the connection. Its `transport` attribute is `websocket`, the default, `sse` or `polling`, as for `stream`. Changing its `route`, `flags`, `csrf-token` or `transport` reconnects. Events from `Effect.event` bubble out of it, so the page or an enclosing Jorn app can listen for them.

## Components as elements

`register` defines a custom element for a component made with `Jorn.component`, under a name of your choice:

```html
<my-counter count="5"></my-counter>

<script type="module">
  import { register } from "./jorn.js";

  await register(Elm.Counter, "my-counter", {
    effects: { copy: (text) => navigator.clipboard.writeText(text) },
  });
</script>
```

Every element with that name runs its own copy of the program from when it's first added to the page, with its view in the element's shadow root. The attributes, properties, lifecycle and form callbacks that the component listens for become messages (see the `Jorn.Component` module). The program describes itself before the element is defined, so `register` returns a promise, which resolves once it is. Elements already in the page start then, and one that `Component.prerender` wrote takes over the view in it. The promise rejects if the program isn't a component, and `register` throws if the name isn't a custom element's or is taken.

## Hosting a program yourself

`connect` is the lower level: it applies what you give it and reports events, and you move the messages. `start` and `stream` are built on it.

```js
import { connect } from "./jorn.js";

const jorn = connect(document.getElementById("app"), {
  send: (event) => socket.send(JSON.stringify(event)),
});

jorn.mount(tree);    // once, with the output of Jorn.Patch.encodeElement
jorn.patch(patches); // after every update, with the output of Jorn.Patch.encode
```

`send` receives `{ path, name, event }`, the message the client event decoder reads, and for an event from a form field, a number counting up. Once your program has handled that event, and its view since is on the page, call `jorn.handled(number)`, and a field whose change it turned down shows the view's value again.

## Two modes

- **Server mode** (the default). Events are reduced to plain JSON holding only the fields each handler asked for with `include`, so they can go over a socket. `stream` uses this mode.
- **Client mode**, `connect(container, { send, raw: true })`. Your Elm program runs in the same page, so `event` is the live event object and decoders can read anything on it. `start` uses this mode, unless you pass it `strict: true`. Then it uses server mode's events, so a decoder that reads a field it doesn't include fails in the page as it would on a server. Turn it on for an app that also runs on a server.

## API

| | |
|---|---|
| `start(program, container, { flags, effects, ports, strict })` | Run a compiled Jorn program in `container`. Returns `{ ports, shutdown() }`, where `ports` are the program's own ports. With `strict: true`, handlers get only the event fields they include, as on a server. |
| `stream(container, url, { flags, csrfToken, effects, heartbeat, transport })` | Show a program running on a server in `container`, over a websocket, or with `transport: "sse"` or `"polling"` where websockets can't go. Sends the page's address when it connects. Returns `{ close() }`. |
| `register(program, name, { effects, ports, strict })` | Define a custom element called `name` for a program made with `Jorn.component`. The options are `start`'s, for every element with that name. Returns a promise that resolves once the element is defined. |
| `defineServerComponent({ effects })` | Define `<jorn-server-component>`. Only the first call counts. |
| `connect(container, { send, decide, raw, effects, answer, context, internals, forms })` | Take over `container`, an element or a shadow root. The root of your view is its child from here on, and the first mount adopts what it holds. `effects` maps names to the functions `Effect.client` and `Effect.call` can call, and `answer` gets each call's answer for the program, as `{ call, value }`, `{ call, error }` or `{ call, missing }`. `decide`, for a program in the same page, answers handlers made with `Event.advanced` with `{ preventDefault, stopPropagation }`, before it returns. `context` gets the value of each context the program subscribes to, as `{ context: { key, value } }`. `internals` are a component's `ElementInternals`, for its form value and states, and `forms: false` is for a host that takes no part in forms. |
| `.mount(node)` | Render a whole tree. Whatever the container holds, like server-rendered HTML or an earlier mount, is adopted: nodes that fit the view are kept, and the rest is made to match. |
| `.patch(patches)` | Apply patches strictly in order. Throws on a patch that doesn't fit the page, which means the page and the server have drifted apart. |
| `.run(instructions)` | Run patcher instructions from `Jorn.Effect` (focus, scroll, custom events, named effects and calls), in order. Call it after the patches they came with. One that throws, or one this page doesn't know, doesn't stop the rest. |
| `.contexts({ provide, subscribe })` | Provide and subscribe to exactly these contexts, as the `contexts` of a whole view says. |
| `.connected(yes)` | The container was added to the page or moved in it (`true`), or taken out (`false`). What it subscribes to is asked for again from where it is. |
| `.handled(field)` | The program has handled every field event numbered up to `field`, and its view since is on the page. Fields whose changes it turned down show what the view says again. `start` and `stream` call it for you. |
| `.nodeAt(path)` | The DOM node at a path, or `null`. |
| `.unmount()` | Empty the container. |

## Behavior worth knowing

- `preventDefault` and `stopPropagation` are applied synchronously when the event fires, from the options Elm sent ahead of time. A handler made with `Event.advanced` can add to them per event, but only in client mode, where `start` asks the program as the event fires. In server mode the answer would come too late, so only the options apply.
- `debounce` and `throttle` hold events back in the page, so dropped ones are never sent. An event that isn't held goes after the held ones that fired before it.
- Paths are worked out when an event fires, so they're correct for whatever is on screen.
- Paths count only the nodes Jorn put on the page. A node another script adds among them, like a browser extension's or a widget's in an element the view leaves empty, doesn't send an event to the wrong handler, and patches leave it where it is. A whole view clears such nodes out, since it makes the container exactly the view. A node of Jorn's that another script takes away still throws paths off, until the page asks for the whole view.
- Events the browser fires because of a patch, like the `blur` Chrome sends when a patch removes the focused element, aren't reported. They aren't the user's doing.
- `value`, `checked` and `selected` attributes are mirrored onto the live properties, so updates still show after a user has typed or clicked. `value` is only written when it changed, so the caret stays put.
- Updates that arrive late, after the user has typed or clicked further, don't overwrite what's on screen: an update matching a value the user already reported is treated as an echo. Anything else, like clearing a field after a submit, is applied.
- A change `update` turns down doesn't stay on screen, as with elm/html. A field that takes only digits goes back when someone types a letter, a box the model won't tick is unticked, and a radio button it won't choose gives way to the one before. That happens once the program says it has handled the field's events, so typing ahead of a slow server isn't undone.
- What the page can't apply never reaches Elm. A property the element won't take, like a read-only one, is skipped with a warning. A client effect or a context subscriber that throws is reported like any uncaught exception, and the instructions after it still run. A patch that doesn't fit what's on screen makes the page ask the program for the whole view, in either mode, and skip patches until it comes. If the whole view doesn't fit either, the page waits for the next one rather than asking again. Elm keeps one work queue for every program compiled into the same file, and an exception thrown back into it would stop them all.
- Nothing it's sent runs JavaScript, apart from the document in an `iframe`'s `srcdoc`, as with elm/html: give that frame `sandbox` when the HTML comes from outside. It skips `on...` attributes and the `innerHTML` and `outerHTML` properties, empties `javascript:` and `data:text/html` URLs, won't load one for `Navigation.load`, and creates each `script` element a view adds already marked as started, so it never runs. Those are the rules Elm applies before sending, and [PROTOCOL.md](../PROTOCOL.md#nodes) lists them. Scripts in the page's own HTML run as usual.

## Tests

`test/run.ts` runs in jsdom: unit tests for live form state and events, then thousands of random view sequences generated in Elm, checking the DOM after every patch and routing every event back through the event router. `test/runtime.ts` runs a small app through `Jorn.application` and `start`. `test/routing.ts` clicks every kind of link in an app with URL routing and runs every navigation effect, in the page or, with `server`, on a server. `test/memo.ts` counts how often the rows of a memoized list are built, `test/component.ts` runs components as elements and on a server, and `test/example.ts` and `test/site.ts` use the example apps. `test/browser.ts` runs components and server components in a real browser, Chromium, Firefox or WebKit, with Playwright. See [CONTRIBUTING.md](../CONTRIBUTING.md) for how to run them.
