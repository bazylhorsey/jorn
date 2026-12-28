# Jorn wire protocol (version 2)

Everything on the wire is JSON. The format is pinned by the golden tests in `tests/DiffTest.elm`, and `tests/Reference.elm` is an executable spec of the client patcher. [`client/jorn.ts`](client/jorn.ts) is the browser implementation, tested against random diffs in `client/test/`, and types each message here, named like its Elm counterpart.

## Paths

A path is a list of child indices from the root. The root is `[]`. `[1, 0]` is the first child of the root's second child. Text nodes count as children.

## Fragments and memos

Fragments, keys and memos never appear on the wire. Before diffing or encoding, a fragment's children are spliced into its parent's child list, at any depth, and `none` (the empty fragment) disappears. Paths count the spliced children.

A view's root is always a single node. A fragment at the root becomes an empty text node if it has no children, and otherwise a `jorn-fragment` element with `style="display: contents"` holding them, even if there's only one.

A memo (`Element.memo`) is encoded as the node it builds, which is always a single node, rooted like a whole view. A memo whose dependencies didn't change gives no patches.

## Nodes

```json
{ "text": "hello" }

{ "tag": "input",
  "attrs":  { "class": "field" },
  "props":  { "value": "hi" },
  "events": { "input": { "include": ["target.value"] } } }

{ "tag": "svg", "namespace": "http://www.w3.org/2000/svg",
  "attrs": { "viewBox": "0 0 24 24" },
  "children": [ { "tag": "path", "namespace": "http://www.w3.org/2000/svg", "attrs": { "d": "M2 2h20" } } ] }
```

An element made with `Element.unsafeRawHtml` has `html` in place of `children`:

```json
{ "tag": "article", "html": "<p>Rendered <em>Markdown</em></p>" }
```

The client sets `html` as the element's `innerHTML`, without checking it. Its content is opaque: no path ever leads inside it, and patches that would change its children are protocol errors. Listeners are only installed on nodes from the wire, so events from inside the content reach Elm only through handlers on the raw element or its ancestors, with their paths.

Everything but `tag` is left out when it's empty: `namespace` for HTML, and `attrs`, `props`, `events` and `children` when there are none. A reader treats a missing field as empty, and an HTML `namespace` can also be `""`. `attrs` are strings set with `setAttribute`. `props` are JSON values assigned to the DOM object; the client ignores the names `__proto__`, `constructor` and `prototype`, so a property can't change what kind of object an element is. `events` tell the client which listeners to install and how; the handlers themselves never leave Elm. An event's options are `preventDefault`, `stopPropagation`, `include`, a list of the event's fields to send, `debounce` and `throttle`, in milliseconds, and `advanced`, and each is left out when it's false, empty or 0, so a plain handler's options are `{}` (below).

**Nothing runs script.** Elm leaves out what would run JavaScript before it sends a node or a patch, and the client applies the same rules to whatever it's sent, so a host that builds them some other way gets them too:

- An attribute whose name starts with `on`, in any case, isn't set, and neither are the `innerHTML` and `outerHTML` properties. `html` on a raw element is the one way to send unchecked HTML.
- A `javascript:` or `data:text/html` URL becomes `""` in an attribute or property that takes a URL: `action`, `background`, `cite`, `codebase`, `data`, `dynsrc`, `formaction`, `href`, `icon`, `longdesc`, `lowsrc`, `manifest`, `ping`, `poster`, `src` and `xlink:href`, matched without case, and an SVG animation's `from`, `to` and `by`. A URL's scheme is read the way browsers read it, ignoring case, spaces and control characters. In `values`, a list separated by semicolons, any such URL empties the whole list, and an `attributeName` that names an `on...` attribute becomes `""`.
- A `script` element the client creates, HTML or SVG, is marked as already started, so it never runs, even when its text or `src` changes later. Scripts already in the page's HTML are adopted as they are.
- A `load` navigation to a `javascript:` or `data:text/html` URL isn't followed.

An `iframe`'s `srcdoc` is the exception, as in elm/html: it holds a whole document, whose scripts run, with the page's origin unless the frame has `sandbox`.

A `style` declaration from `Attribute.style` can't end itself early: Elm leaves out one whose property isn't a CSS name or whose value has a `;` outside brackets and strings, a brace, or a string, comment or bracket it doesn't close, so it never adds declarations of its own.

## Mounting over existing HTML

A `mount` doesn't throw away what the container holds. Server-rendered HTML, a page from `jorn build`, or the view from an earlier mount is adopted: the client walks the node and the DOM together, keeps every DOM node that fits, and makes the rest match, so the result is exactly what building the node from scratch would give. Kept nodes keep their focus, selection and scroll position.

- A text node fits a DOM text node, whose text is set if it differs. An element fits a DOM element with the same namespace and tag (HTML tags ignore case). Anything else is replaced by a new node.
- The HTML parser joins adjacent text into one node and makes no node for empty text, so the client splits a DOM text node when the node's text and the next sibling's text are both in it, and adds empty ones.
- Comments are removed, and so is text that's only whitespace where the node has an element, since that's formatting. The DOM's extra children are removed, and missing ones added.
- On a kept element, attributes are set and removed to match. `value`, `checked` and `selected` are copied onto the live state only when their attribute changed, so what the user typed or clicked before the app started stays, unless the view says otherwise. A `textarea`'s content counts as its `value` attribute, since that's where HTML keeps it. A `selectedcontent` with no children in the node keeps the ones it has, since the browser copies the selected `option` into it. Then properties are set, ones the client set before and the node doesn't have are reset, and listeners are installed and removed to match.
- A raw HTML element keeps its content if it reads the same as the node's `html`, and has it replaced otherwise.

Markers aren't needed in the HTML: fragments and memos never reach the wire, and the walk mends whatever the parser did differently, like the `tbody` it puts in a `table`. HTML that Jorn didn't render is adopted the same way.

## Patches

A patch message is a JSON array of patches. **Apply them strictly in order.** The diff guarantees every path is valid at the moment its patch is applied.

| `op` | Fields | Client behavior |
|---|---|---|
| `replace` | `node` | Replace the node at `path` |
| `set-text` | `text` | Set the text node's content |
| `set-html` | `html` | Replace a raw element's content, as its `innerHTML` |
| `set-attr` | `name`, `value` | `setAttribute`, then sync live state (below) |
| `remove-attr` | `name` | `removeAttribute`, then sync live state (below) |
| `set-prop` | `name`, `value` | Assign the property |
| `remove-prop` | `name` | Reset the property (below) |
| `set-event` | `name`, `options` | Install or replace the listener with these options |
| `remove-event` | `name` | Remove the listener |
| `append` | `nodes` | Append children to the element at `path` |
| `truncate` | `length` | Remove children from index `length` onward |
| `insert` | `index`, `node` | Insert a child so it ends up at `index` (`index` equal to the child count appends) |
| `move` | `from`, `to` | Move the child at `from` so it ends up at `to`, counting with it taken out. The DOM node moves, it isn't recreated |
| `remove` | `index` | Remove the child at `index` |

**Keyed children.** `insert`, `move` and `remove` come from keyed children, which are matched by key rather than position. For one parent, the diff sends the patches that add, remove and move children first, each index valid at the moment it's applied, and only then patches aimed at the children themselves, at their final positions: its `remove` patches (highest index first), then its `move` and `insert` patches. Children that keep their keys and order at the start and the end of the list stay where they are, so adding children at the end is one `append`, removing the last ones is one `truncate`, and replacing all those after the start is a `truncate` and an `append`. Keys stay in Elm: they never appear on the wire.

**Live state.** `value` on `input`, `textarea` and `select`, `checked` on `input`, and `selected` on `option` are sent as attributes, so they appear in server-rendered HTML. Once a user has typed or clicked, the attribute no longer controls what's on screen, so after setting or removing one of these attributes the client copies it onto the live property. `value` is only written when it differs, which leaves the caret where it is. The `defaultValue`, `defaultChecked` and `defaultSelected` properties are ordinary properties: the browser reflects them into the attribute, and the client never copies them onto the live state, so they start a control without controlling it.

**Late updates.** Updates lag behind the user: the update for "Ba" can arrive after they've typed "Baz". So the client remembers the `value` and `checked` state each element had when it reported an event, and an update matching one of those is treated as an echo of the past and not written. An update to anything else, such as clearing a field, is applied. Within one patch message, an echo stays an echo, since one change can arrive as both an attribute and a property patch.

**Changes turned down.** When `update` turns down a change, the view doesn't change, so no patch comes, and the field would go on showing it. So the page numbers each event from a field that has live state, its element's or its target's, as `field`, counting up from 1, and once the program has run `update` with that event and rendered, it sends `{ "handled": k }` with the last number it has had, after that render's patches. Then each field with no newer event of its own on its way shows what the view says again, `value` and `checked`, and for a `select`, its options' `selected`: the property the view sets, or else the attribute (`true` for `checked` and `selected` when present). A field the view sets neither for is the user's, and so is a file input's value. Choosing a radio button unchecks another, so the rest of its group, the radio buttons with the same `name` and form, is put back too. Like an update, this writes `value` only when it differs.

**Resetting a property.** If the element's tag has the property natively, it goes back to its value on a freshly created element of that tag, unless an attribute of the same name is present, in which case it follows the attribute (`true` for boolean properties). Any other property is deleted.

## Patcher instructions

Effects that have to touch the DOM travel as instructions, applied in order right after the patches they arrive with, so they can refer to elements those patches created. Elements are found by `id`, within the root node of the container (its document or shadow root).

| `effect` | Fields | Client behavior |
|---|---|---|
| `focus` | `id` | `focus()` the element |
| `blur` | `id` | `blur()` the element |
| `scroll-into-view` | `id` | `scrollIntoView()` the element |
| `event` | `name`, `detail` | Dispatch a `CustomEvent` from the container, or a component's element, that bubbles and is composed |
| `client` | `name`, `payload` | Call the function the page registered under `name`, with `payload` |
| `call` | `id`, `name`, `payload` | The same, and send back what the function gives (below) |
| `provide` | `key`, `value` | Provide `value` under `key` to the elements inside the container that ask for it, and send it to those that subscribed (see [Contexts](#contexts)) |
| `subscribe` | `key` | Ask the elements above for `key`, and send the program each value it gets (see [Contexts](#contexts)) |
| `unsubscribe` | `key` | Stop listening for `key` |
| `form-value` | `value` | Set a component's form value with its element's `ElementInternals.setFormValue`: a string, or `null` for none |
| `state` | `name`, `on` | Add a custom state to a component's element, for CSS `:state()`, or remove it when `on` is `false` |

An `id` that matches nothing, or a `client` name nobody registered, is reported with a console warning and skipped, and so is a `form-value` or `state` for an element that can't have one.

**Calls.** A `call` is numbered by the program with `id`, counting up from 1. The page runs the function straight away, like `client`, and answers once it's done, never before `run` returns, with one of these:

```json
{ "call": 3, "value": { "width": 320 } }
{ "call": 3, "error": "Permission denied" }
{ "call": 3, "missing": true }
```

`value` is what the function returned, or what its promise resolved to, as `JSON.stringify` writes it, in both modes: `undefined` becomes `null`, and something JSON can't hold is an `error`. `error` is the message of what it threw or its promise rejected with, and `missing` means no function has that name. The program turns the answer into the app's message and forgets the call, so a second answer, or one for an `id` it isn't waiting on, is ignored. In server mode the answer comes from the page, so treat it like an event: input from the user.

## Events, client to Elm

```json
{ "path": [1, 0], "name": "input", "event": { "target": { "value": "hi" } } }
```

The client applies `preventDefault` and `stopPropagation` synchronously from the listener's options, then builds `event` from the dotted paths in `include`, skipping any path that goes through `__proto__`, `constructor` or `prototype`. When Elm runs in the same page (client mode), the client can pass the live event object instead, and `include` doesn't matter. Events the browser fires as a result of applying patches, like the `blur` some browsers send when a patch removes the focused element, are not reported. In client mode, `Jorn.application` routes each event to the handler that produced it. Hosts that route events themselves can use `Jorn.ServerComponent.decodeEvent`.

**Form fields.** `formFields` in `include` isn't a field of the event: the client builds it. It finds the form, which is the event's target or the form the target belongs to, and sends the fields that form would submit as a list of `[name, value]` pairs, in order, with the button that submitted it last. Fields that are disabled, unchecked or have no name are left out, the way the browser leaves them out of a submission, and so are file inputs, since their contents can't be sent as text. An event with no form gets an empty list. In client mode the client adds `formFields` to the live event object, so the same decoder works in both modes.

```json
{ "path": [], "name": "submit", "event": { "formFields": [["email", "a@b.c"], ["plan", "pro"]] } }
```

**Deciding per event.** A handler made with `Event.advanced` has `"advanced": true` in its options: its decoder decides, for each event, whether to call `preventDefault` and `stopPropagation`, on top of what the options say. The browser needs to know before the listener returns, so the client can only ask when the program runs in the same page. In client mode it asks right after the static options, before the event is sent or held (see the client mode runtime, below), and applies a yes at once. If the handler's decoder fails, the answer is no. In server mode the answer would arrive after the browser has acted on the event, so the client doesn't ask: only the static options apply, and the event is sent as usual. A server never sees the question.

**Debounce and throttle.** They run in the client, after `preventDefault` and `stopPropagation`, which still apply to every event. With `debounce`, the client holds the latest event back until none has fired for that long, then sends it. With `throttle`, it sends the first event straight away and holds the latest of the rest until the interval ends, which starts the next interval. With both, `throttle` caps how long `debounce` holds an event. A held event's fields are copied when it fires and its path is worked out when it's sent, and it's dropped if its element or handler is gone by then. Any event the client sends goes after the held events that fired before it, so a submit never overtakes debounced typing.

## Client mode runtime

A `Jorn.simple`, `Jorn.application`, `Jorn.resumable` or `Jorn.Navigation.application` program running in the page talks to `start` in `jorn.js` through its two ports. Apps never see these messages. They're listed here for anyone hosting a program some other way.

Program to page, on `toJorn`:

| Message | Page behavior |
|---|---|
| `{ "seq": n, "mount": node }` | Render the first view |
| `{ "frame": true }` | Send `{ "frame": true }` back on the next animation frame |
| `{ "seq": n, "patches": [...], "instructions": [...], "painted": bool }` | Apply the patches, then run the instructions. If `painted` is `true`, send `{ "painted": true }` back once both are done |
| `{ "seq": n, "mount": node, "painted": bool }` | The answer to `remount`. Render the view, and send `{ "painted": true }` back if `painted` is `true` |
| `{ "seq": n, "navigate": instruction }` | Change the address (see [URL routing](#url-routing)) |
| `{ "html": "...", "title": "..." }` | The answer to `html`: the view as HTML, written by `Element.toString`, with the title if the program sets one |
| `{ "resumed": { "messages": [...], "remounted": bool } }` | The answer to `resume` (see [Server mode](#server-mode)) |
| `{ "component": description }` | The answer to `describe` (see [Components](#components)): what a component's element passes on, or `null` for a program that isn't a component |
| `{ "error": "..." }` | Log it. The program got an event or message it couldn't read |
| `{ "handled": k }` | The program has run `update` with every field event up to `k`, and the page has the view since. Put back the fields whose changes it turned down (see [Changes turned down](#patches)) |
| `{ "snapshot": { "model": ..., "url": "..." } }` | The answer to `snapshot`: the model, as the program's `encode` writes it, and the address the program is at. `null` for a program that isn't resumable, or hasn't started |
| `{ "restored": bool }` | The answer to `restore`: whether the program picked up the model |
| `{ "pong": true }` | The answer to `ping` |

A program with URL routing adds `"routing": true` to every `mount`, and `"title": "..."` to a `mount` and to any `patches` message whose view changed the title. The page sets `document.title` to it.

**Numbering.** Every message the page applies, `mount`, `patches` and `navigate`, has a `seq`, counting up from 1, and the program sends them in that order, even several at once. The page remembers the last one it applied, as `seen`, from just before it applies a message, so events that its instructions cause belong to it. Every `event` and `decide` carries `seen`, and the program routes it against the view the page showed then, which may not be its newest: patches can be on their way when the user clicks, through a port or over a network. The program keeps the views it sent recently, and lets go of the ones before `seen` once an event arrives, since events arrive in order. An event from a view it no longer keeps is dropped with an `error`. An event without `seen`, from a host that doesn't send one, goes to the newest view.

Page to program, on `fromJorn`:

| Message | Program behavior |
|---|---|
| `{ "url": "..." }` | Sent once when the page starts the program, and again whenever the address changes. A program with URL routing starts with the first, and gets `onUrlChange` for the rest. A component starts with the first too. Others ignore it |
| `{ "event": { "path", "name", "event" }, "seen": n, "field": k }` | Route the event to its handler in the view the page showed, and run `update`. With `field`, from a field with live state, ask for a frame, and send `{ "handled": k }` after its patches |
| `{ "decide": { "path", "name", "event" }, "seen": n, "reply": object }` | Run the handler's decoder, but not `update`, and answer through `reply` before `send` returns (below) |
| `{ "link": "..." }` | Someone clicked a link (see [URL routing](#url-routing)) |
| `{ "frame": true }` | Run `beforePaint` messages, diff once, and send the patches and instructions |
| `{ "painted": true }` | Run `afterPaint` messages |
| `{ "remount": true, "seen": n }` | Send the whole view again, as `mount`. `seen` is the message the page couldn't apply, which it skipped with every message after it, so the program follows the `mount` with a `patches` message holding the calls from those, which the page never ran. Without `seen`, it sends only the `mount` |
| `{ "call": n, ... }` | The answer to a call (see [Calls](#patcher-instructions)). Run `update` with the message it makes |
| `{ "context": { "key": "...", "value": ... } }` | The value of a context the program subscribed to. Run `update` with the message its decoder makes, if it still listens for `key` |
| `{ "describe": true }` | Answer with `component`, started or not |
| `{ "attribute": { "name": "...", "value": ... } }` | A component's element has this attribute now, or not, with `null`. Run `update` with the message the component's decoder for it makes, if it has one |
| `{ "property": { "name": "...", "value": ... } }` | The same for a property |
| `{ "lifecycle": "connect" }`, `"disconnect"`, `"adopt"` | A component's element was added to the page, taken out, or moved to another document. In server mode the server sends `connect` and `disconnect`, when the page connects and when its connection drops |
| `{ "formReset": true }`, `{ "formRestore": "..." }`, `{ "formAutofill": "..." }`, `{ "formDisabled": bool }` | What a form-associated component's element hears from its form |
| `{ "html": true }` | Send the view as HTML. `render` in the server runtime asks for it, for the first load of a page |
| `{ "keep": n }` | Keep the last `n` messages for the page, so a page that reconnects can be sent what it missed. The server sends it first. Without it, none are kept |
| `{ "fresh": true }` | Start from `init`. Every host sends it, or `restore`, when it starts a program, before anything but `keep`. A `Jorn.resumable` program waits for one of the two, and others take it as nothing new |
| `{ "restore": { "model": ..., "url": "..." }, "url": "..." }` | Instead of `fresh`: carry on from a model a `snapshot` gave, maybe from an older version of the program. Its `decoder` reads `model`, and its `restore` gets it in place of `init`, at the address in the snapshot. The outer `url` is where the page is now, which the program then gets as it would any `url`, if it differs. Answer with `restored`. A model the decoder can't read starts the program fresh at the outer `url`, with an `error` saying where the decoder failed, and so does a program that isn't resumable |
| `{ "snapshot": true }` | Answer with `snapshot` |
| `{ "resume": n }` | A page that applied everything up to `seq` `n` is back. Answer with `resumed` (see [Server mode](#server-mode)) |
| `{ "ping": true }` | Answer with `pong`, in any state. After a program throws, the server sends it to check that the Elm runtime still runs: a throw while Elm ran a command leaves the runtime stuck for every program in the same compiled file, and then nothing answers |
| `{ "shutdown": true }` | Stop, and ignore everything after except `ping` |

A `Jorn.resumable` program that hears something else first, from a host older than these messages, starts fresh, and then takes the message.

The program asks for a frame only when something changed, and every message that arrives before the frame is handled before its one diff, so a burst of events costs one render.

**Answering `decide`.** The answer to an advanced handler's question can't go back as a message on `toJorn`: after each batch of commands, Elm's ports wait for the event loop to come round before handing over the next, and the browser's listener can't wait. A port's `send` runs `update` before it returns, though, so the program answers by reading `reply`, an object the page makes with a getter for each field: reading `reply.preventDefault` means prevent the default, and reading `reply.stopPropagation` means stop propagation. It reads neither for no. The event itself follows as an ordinary `event`, right away or once debounce and throttle let it go.

## URL routing

A program made with `Jorn.Navigation.application` owns the page's address. The page is where the address lives, so the program learns it from the page and asks the page to change it:

- The page sends `{ "url": location.href }` when it starts the program. The program runs `init` with that URL, so it sends nothing before then. An address that isn't `http` or `https` can't be read as a URL, and the program reports an `error` and doesn't start.
- Once a `mount` says `"routing": true`, the page takes over clicks on links (`a` elements with an `href`) inside the container, and listens for `popstate`. It leaves a click alone if a handler already called `preventDefault`, a modifier key or a button other than the main one was used, the link has a `target` or `download` attribute, or the link is inside a `<jorn-server-component>` within the container. For the rest it calls `preventDefault` and sends `{ "link": href }`, with `href` resolved against the page. The program compares it with the current address and gives the app `Internal` with the URL if the protocol, host and port match, and `External` with the string otherwise.
- `navigate` instructions go out as soon as `update` returns them, not with the next frame's patches, and the page reports the address it ends up at with `{ "url": ... }`. So the URL the app sees is always the browser's.

| `navigate` | Page behavior |
|---|---|
| `{ "push": url }` | `history.pushState`, then report the address |
| `{ "replace": url }` | `history.replaceState`, then report the address |
| `{ "go": n }` | `history.go(n)`. The `popstate` that follows reports the address |
| `{ "load": url }` | `location.assign(url)`, leaving the app, unless it's a `javascript:` or `data:text/html` URL |
| `{ "reload": skipCache }` | `location.reload()` |

A navigation the browser refuses, such as pushing an address on another site, is reported with a console warning.

## Server mode

The same program can run on a server instead, in Jorn's server runtime, with `stream` from `jorn.js` on the page, or a `<jorn-server-component>` element, which calls `stream` for itself. The program's messages are the ones above. The server answers `frame` itself, at most once every 16 ms, and logs `error`, so neither goes over the wire. Everything else travels as one JSON text message per websocket message, or over HTTP, as [below](#server-sent-events-and-polling).

Page to server:

| Message | Server behavior |
|---|---|
| `{ "join": { "protocol": 2, "flags": ..., "csrfToken": "...", "session": "...", "seen": n, "url": "..." } }` | Must be first. Start a session for this page, or resume the one named by `session`. Everything but `protocol` is optional, and the server decides what to do with `flags` and `csrfToken`. `url` is the page's address: a new session's program gets it as its first `url`, and a resumed one gets it if it differs from the last address the page reported, since the page may have moved while it was away |
| `{ "event": { "path", "name", "event" }, "seen": n, "field": k }` | Pass it to the program. `event` holds only the fields in the handler's `include`, `seen` is the last `seq` the page applied, and `field` numbers the events from fields |
| `{ "painted": true }` | Pass it to the program |
| `{ "remount": true, "seen": n }` | The page couldn't apply message `n`. Pass it to the program, which sends the whole view again, and the calls the page skipped |
| `{ "call": n, ... }` | The answer to a call. Pass it to the program |
| `{ "context": { "key", "value" } }` | The value of a context the program subscribed to. Pass it to the program |
| `{ "attribute": { "name", "value" } }`, `{ "property": { "name", "value" } }` | What the component's `<jorn-server-component>` was given (see [Components](#components)). Pass it to the program |
| `{ "url": "..." }`, `{ "link": "..." }` | Pass it to the program (see [URL routing](#url-routing)) |
| `{ "ping": true }` | Answer `{ "pong": true }` |

Anything else from the page is ignored. Server to page, numbered by the program as in client mode (`session`, `handled` and `pong` have no `seq`):

| Message | Page behavior |
|---|---|
| `{ "session": "..." }` | First in every session, new or resumed. A new id means a new session: keep it, to resume with, start counting `seen` again, and drop answers to calls from the old one. The same id means the session is still there: send the answers that waited while the page was away |
| `{ "seq": n, "mount": node, "painted": bool }` | Render the whole view, adopting what's there (below). If `painted` is `true`, send `{ "painted": true }` back |
| `{ "seq": n, "patches": [...], "instructions": [...], "painted": bool }` | As in client mode: apply, run, and send `{ "painted": true }` back if asked |
| `{ "seq": n, "navigate": instruction }` | As in client mode: change the address, and report it |
| `{ "handled": k }` | As in client mode: put back the fields whose changes the program turned down. It isn't kept for a page that reconnects, since the next one says the same and more |
| `{ "pong": true }` | Nothing. It only shows the server is there |

`mount` and `patches` carry `routing` and `title` as in client mode, and `mount` carries `component` and `contexts`.

The server tells the program `{ "lifecycle": "connect" }` when a page starts a session, and again when it resumes one, and `{ "lifecycle": "disconnect" }` when a page's connection drops and the session waits for it. Only a component listens for them.

The program sends `mount` with `painted` when it answers `remount`, so `afterPaint` messages waiting on patches the page never applied still run.

A `client` or `call` instruction that names one of the server's own effects runs on the server, the first time the program sends it, and is taken out of the message before it goes to the page. The server answers a call to the program as a page would. A call the program sends again, after a remount, or in messages a page catches up on, doesn't run again.

**Reconnecting.** When a socket drops without a close from either side on purpose, the session waits for its page for a while (30 seconds by default). A page that reconnects sends a `join` with its `session` and `seen`, the last `seq` it applied. The server sends the program `{ "resume": seen }`, and the program answers with `resumed`: the messages after `seen`, if it still keeps every one of them (the last 256 by default), or else a fresh `mount`, numbered next, with `remounted` set. The server sends the page its `session` again, then what's in `messages`, in order, before anything newer. Until then it sends the page nothing, since anything the program sent meanwhile is among them. A remount comes with the calls in the messages the page missed, which it never ran. The page ignores a message whose `seq` it has already applied. If the session is gone, the page gets a new one, with a new `session` message and a fresh mount, so it never keeps showing a view nobody is updating. Events the user causes while the page is disconnected are lost. Answers to calls aren't: the page keeps the ones that are ready while it's away, and sends them once the server says it's back in the same session. Until then, after it joins, it sends none, so an answer can't reach a new session's call of the same number. For the same reason, `stream` gives each call a number of the page's own while it runs, and puts the program's back on the answer. A page that closes its socket with 1000 or 1001 ends its session straight away.

**Restarts.** A server that keeps snapshots asks each session for its `snapshot` when it closes, and keeps the ones it gets under the session's id. A page that joins with a `session` the new server doesn't run, but has a snapshot for, gets a new session that starts with `restore` in place of `fresh`, with the `url` the page joined with, and the snapshot is deleted. The page sees what it sees whenever its session is gone: a new `session` id, so it starts counting `seen` again, and a fresh `mount`, of the picked up model. `fresh`, `restore` and `snapshot` never travel over the wire, and from a page they're ignored like the rest.

**Heartbeats.** The server pings every socket (with websocket ping frames, every 30 seconds by default) and drops one that hasn't answered the last ping. The page sends `{ "ping": true }` when it hasn't heard from the server for a while, and reconnects if no answer comes. A connection that hasn't opened after two of the page's heartbeats is given up too, like a kept-alive one the network dropped without a word, which a browser can reuse.

**Gaps.** The numbers count up by one, so a patch or a navigation numbered past the next one means a message went missing on the way. The page reconnects, as after a drop, and the session sends it again. A `mount` needs nothing from before it.

The server closes the socket with 1002 if the first message isn't a `join` for a protocol it speaks, 1007 if a message isn't JSON, 1008 if it won't let the page in or the page sends too many messages (the `painted` messages the server asked for don't count), 1009 if a message is too big, 1013 if it's running as many sessions as it allows, and 1011 if the session can't start. A page doesn't reconnect after 1002, 1007 or 1008. A websocket that comes from an origin the server doesn't take is refused before it opens, with HTTP status 403, and so is one to a server that doesn't take websockets, with 404. A browser doesn't tell the page why, so it keeps trying, as when the server can't be reached.

### Server-sent events and polling

Where websockets can't go, a page can make HTTP requests to the same path instead, each with a `jorn` parameter. The messages are the same.

| Request | Server behavior |
|---|---|
| `POST ?jorn=join&transport=sse` or `transport=polling`, with the `join` message as its body | Join, as a websocket's first message does, and answer `{ "link": "..." }`. The link names this connection, and the page's other requests carry it as `link`. A page that's turned away gets `{ "closed": { "code": n, "reason": "..." } }` instead, with the code a socket would close with and an HTTP status for it: 400 for 1002, 403 for 1008, 413 for 1009, 500 for 1011 and 503 for 1013 |
| `GET ?jorn=events&link=...` | For `sse`, an event stream of the server's messages, one per event, in its `data` line. Comments keep it open: `: open` first, so proxies pass it on, and `: ping` every heartbeat |
| `GET ?jorn=poll&link=...&got=n` | For `polling`, a JSON array of the server's messages, answered as soon as there are any, or empty after 25 seconds. The page asks again straight away. `got` counts the answers on this link that held messages, as the page received them. If the server sent more, one went missing, and it answers `[{ "closed": { "code": 1006, "reason": "" } }]` and drops the link, so the page comes back for what it missed |
| `POST ?jorn=send&link=...&n=k`, with a JSON array of messages as its body | Take the page's messages, in order, and answer 204, or 410 once the link is closed. A body over the size limit gets 413 and closes the link with 1009. The page sends one of these at a time, so its messages arrive in order, and puts up to 16 KiB of messages in each, or one bigger message. `n` numbers them on this link, from 1, and one the server already took is answered 204 and not taken again |

A link the server closes gets `{ "closed": { "code": n, "reason": "..." } }` as its last message, with the code it would close a socket with, and its requests get 410 from then on, as an unknown link's do. A link is lost, as a socket that drops is, when its event stream closes or no poll comes for a heartbeat. Closing a connection over HTTP says nothing, so a page that leaves on purpose sends `{ "bye": true }` first, which ends its session straight away, as closing a socket with 1000 does.

An HTTP client can send a request again when its connection dies before any of the answer arrives, a POST included, which is why sends are numbered and polls count. Without `n` or `got`, the server takes every send and doesn't check polls.

Bodies go as `text/plain`, and the requests have no headers of their own, so a page on another site that the server allows makes them without a preflight. Its requests carry cookies, as a websocket's do.

## Components

A program made with `Jorn.component` runs in each element of a custom element that `register` in `jorn.js` defines. A whole view from it carries a description of the component, which `describe` also answers with:

```json
{ "attributes": ["count", "disabled"], "properties": ["items"], "formAssociated": false, "openShadowRoot": true, "delegatesFocus": false, "adoptStyles": true }
```

`register` starts the program once without its address, so it doesn't start, and asks it to `describe` itself, since an element's observed attributes and whether it's form-associated are fixed when it's defined. Then it stops that program and defines the element. Each element attaches a shadow root as the description says, unless it has a declarative one from HTML, and starts its own program in it when it's first added to the page. Before the program's `url`, the element sends the attributes and properties it was given, which a waiting component applies after `init`, so its first view shows them. From then on it sends every change, its lifecycle, and its form callbacks. The element's properties are accessors on its prototype, and a property set before the element was defined is set again through them.

A `<jorn-server-component>` showing a component on a server reads the description from each `mount`. It watches the component's attributes on itself, defines its properties on itself, and sends their values after each `mount` and after the server says it resumed the session, and every change in between. It has no shadow root and no part in forms, and its own `ElementInternals` hold the component's states.

## Contexts

Contexts follow the [context protocol](https://github.com/webcomponents-cg/community-protocols/blob/main/proposals/context.md) for web components. To subscribe, the page dispatches a `context-request` event from the program's element, the container or the component's element, that bubbles and is composed, with the key as `context`, the element as `contextTarget`, a `callback`, and `subscribe` set to `true`. The first element above that provides the key stops the event and calls `callback` with the value and a function to unsubscribe, and calls it again whenever the value changes. The page sends each value to the program, `null` for `undefined`. Only answers to the latest request for a key count. A component's element lets go of its providers when it's taken out of the page and asks again when it's added back.

Elements start in any order, so a request can come before its provider. When the page starts providing a key, it dispatches a `context-provider` event from the program's element, bubbling and composed, with the key as `context`, and a request nobody has answered yet is made again then.

The page listens for `context-request` events on the container, or on the component's shadow root, which also hears the requests of the elements in its slots, and answers those for keys the program provides, but not the program's own requests.

A whole view carries every context the program provides and every key it subscribes to, left out when there are none:

```json
{ "seq": 1, "mount": { ... }, "contexts": { "provide": { "theme": "dark" }, "subscribe": ["user"] } }
```

The page provides and subscribes to exactly those, dropping the rest, so after a remount or a new session it has what the program has. In server mode values travel as JSON.

## Semantics worth knowing

Within one element, the last attribute, property, or handler with a given name wins, except `class` and `style`, which accumulate: classes joined with spaces like `elm/html`, and style declarations joined with semicolons. The client only ever sees the joined attribute.

Changing only a handler's message (same event name and options) produces no patch. Decoders stay in Elm, and an event is routed against the view the page showed when it fired (see [Numbering](#client-mode-runtime)), which has the new handler even when no patch was sent. A memo whose dependencies didn't change is kept as it was built, handlers included, so events inside it are routed through those.

`Element.map` is eager: it walks the subtree and wraps every decoder. `elm/html` makes it lazy with kernel code, which a pure package can't do. It doesn't walk into a memo, which maps what it builds when it builds it.

