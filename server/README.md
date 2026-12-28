# server/jorn.ts

The server side of Jorn. It runs a Jorn program on Node, Deno or Bun, one instance per connected page, and streams it to the page over a websocket, or server-sent events or long polling where websockets can't go, in [Jorn's wire protocol](../PROTOCOL.md). The page side is `stream` in [jorn.js](../client).

Your program doesn't change. A `Jorn.simple` or `Jorn.application` program that runs in the page with `start` runs here as it is.

## Serving an app

```js
import { createServer } from "node:http";
import { createRequire } from "node:module";
import { attach } from "jorn/server";

const { Elm } = createRequire(import.meta.url)("./build/main.js");

const server = createServer(servePage); // whatever serves your HTML and jorn.js
attach(server, {
  path: "/app",
  program: Elm.Main,
  flags: ({ request, page }) => loadUser(request), // optional, and can be async
});
server.listen(8000);
```

And in the page:

```js
import { stream } from "./jorn.js";

stream(document.getElementById("app"), "/app");
```

Or put it anywhere in a page, or in a Jorn app's view, as an element, with `Jorn.ServerComponent.element` and `defineServerComponent` from `jorn.js`:

```html
<jorn-server-component route="/app"></jorn-server-component>
```

It's `jorn/server` in the package each release attaches, which brings its one dependency, [ws](https://github.com/websockets/ws). It needs Node 22.18 or newer, Deno or Bun:

```
npm install https://github.com/bazylhorsey/jorn/releases/download/1.1.0/jorn-1.1.0.tgz
```

From a clone of this repository, run `npm install` at its root, and import this file, which Node runs as it is.

### On Deno and Bun

`attach` takes a `node:http` server, which Deno and Bun both have, so the same code runs on them: `deno run -A server.js` or `bun server.js`. Bun installs the package with `bun add` and the same address. Deno can't install a package from an address, so install it with npm, and Deno runs what's in `node_modules`. From a clone, both run this file as it is, as Node does. CI runs the server's tests on Deno 2.9 and Bun 1.4.

To serve pages with `Bun.serve` or `Deno.serve` instead, run each page's program with `session`, which has no transport, and move its messages over that server's websockets yourself (see [API](#api) and [PROTOCOL.md](../PROTOCOL.md#server-mode)).

## HTML on first load

`render` runs a program just long enough to get its first view, and gives it back as HTML, so the page shows the app before any script has loaded, and search engines read it. Give it the flags and the address the app will start with:

```js
import { render } from "jorn/server";

const { html, title } = await render(Elm.Main, { flags: await loadUser(request), url: pageUrl });
// <div id="app">${html}</div>, and <title>${title}</title> if your app sets one
```

When the app starts in the page, `stream` (or `start`, for an app that runs in the page) adopts that HTML: it keeps every node that fits the view, adds the event handlers, and changes only what differs, so nothing on screen is rebuilt and anything the user typed in the meantime stays.

For an app that runs on the server, `attach`'s `flags` sees the same request, so its first view is the same. For an app that runs in the page, write the flags into the page next to the HTML, for example as JSON in a `<script type="application/json">`, and pass them to `start`. Jorn doesn't serialize the model: flags are what makes the first view, so they are what the page needs. Escape `<` in that JSON as `\u003c`, so a value can't close the script tag.

Effects `init` starts, like HTTP requests, are dropped with the program, so the HTML is the view before any of them answer. The page's app starts its own, as usual.

## What runs where

- `update`, `view`, subscriptions and Elm commands (HTTP, time, random, tasks) run on the server. [Commands on the server](#commands-on-the-server) says what that changes.
- `Effect.call` and `Effect.client` with a name that `attach`'s `effects` has run on the server: see [Calling server code](#calling-server-code).
- Focus, blur, scrolling, `Effect.event`, and other `Effect.client` and `Effect.call` effects run in the page, right after the patches they arrived with. Register their functions with `stream`'s `effects`. A call's answer comes back over the socket, and one that's ready while the connection is down waits for the page to reconnect to its session. It comes from the page, so treat it like an event: input from the user.
- Messages that arrive close together are rendered once, at most once every 16 ms, so a burst of events costs one diff, as it does in the browser.
- Event handlers only get the event fields they ask for with `Event.include`. The helpers in `Jorn.Event` already ask for what they decode. In the page, a handler gets the whole event, so a decoder that reads a field it doesn't include works there and fails here. To catch that while you work, start the app in the page with `start`'s `strict: true`, and test it with `Jorn.Dev.Simulate.strict`: both give handlers only the fields they include.

## Commands on the server

Commands run where the program runs, so its requests, clock and randomness are the server's.

- **HTTP** works through `elm/http` as it does in the page. `elm/http` needs the browser's `XMLHttpRequest`, so the first session defines one built on `fetch` ([http.ts](http.ts)), unless the process already has one. The requests are made by your server, not the visitor's browser, which changes three things:
  - URLs must be absolute. There's no page to resolve `/api/todos` against, so a relative URL fails with `Http.BadUrl`. Pass your API's address in the flags.
  - Requests carry no cookies, so `Http.riskyRequest` is the same as `Http.request`. To call an API as the visitor, have `flags` take what you need from the request that opened the socket, and send it with `Http.header`.
  - They can reach anything your server can, including addresses on your private network. Build URLs from values you trust, not from what a visitor typed.
- **Time** is the server's. `Time.now` and `Time.every` work as usual, but `Time.here` gives the server's time zone. If your view shows local times, pass the page's offset in the flags (`-new Date().getTimezoneOffset()`, in minutes) and make a zone with `Time.customZone`.
- **Random** works as usual, seeded from the server's clock.
- **`Browser.Dom`, `Browser.Events` and `elm/file`** need a page. On the server, `Browser.Events` subscriptions never fire, and `Browser.Dom` tasks, `File.Select` and `File.Download` throw an error that stops the process, and every session with it (see [When a program throws](#when-a-program-throws)). Jorn's own effects do those jobs from the page: `Effect.focus`, `Effect.blur` and `Effect.scrollIntoView`, and `Effect.call` with a function the page registers for anything else, like measuring an element or picking a file.
- `Debug.log` prints on the server.

## URL routing

An app made with `Jorn.Navigation.application` runs on the server like any other. The page sends its address when it connects, so the session's `init` gets the URL, and after that the page reports every change of address and every link someone clicks, and runs the navigation the app asks for. A page that reconnects after moving, say with the back button while it was offline, tells its session where it is now. Each navigation costs a round trip, since the page changes the address and the server hears where it landed.

## Flags and security

`flags` decides what each session's `init` gets. It receives the HTTP request that opened the socket, so it can read cookies or the URL, and `page`, the flags the page passed to `stream`. Treat `page` as untrusted: anyone can open a socket and send anything. If `flags` throws or the flags don't fit `init`, the socket closes and the error is logged.

Browsers send cookies with a websocket from any site, so `attach` only accepts pages from the server's own origin. If your pages are served from somewhere else, list them in `origins: ["https://example.com"]`. Clients that aren't browsers send no origin and are let in, since they can't carry a visitor's cookies. The check compares the host in the page's `Origin` header with the request's `Host` header, not the scheme, so behind a proxy that changes `Host`, list your site in `origins`.

A page can fire any handler in the last 32 views it was sent, not only the one on screen, since a patch and a click can cross on their way. So a button you've stopped showing someone can still be pressed for a little while, by a page that wasn't sent the patch yet or by someone sending messages by hand. Check in `update` that the user may do what a message asks, as any server checks a request, rather than counting on the view not offering it.

For more than that, give `attach` an `authorize` function. It gets the request and the CSRF token the page sent (from `stream`'s `csrfToken` or the element's `csrf-token`), runs before `flags`, and closes the socket if it returns false:

```js
attach(server, {
  path: "/app",
  program: Elm.Main,
  authorize: ({ request, csrfToken }) => csrfToken === tokenFor(request),
});
```

## Talking to sessions

Server code reaches a running session through the program's own ports, the ones it declares besides `toJorn` and `fromJorn`. `onSession` is called as each session starts, with those ports, the flags its `init` got, and the request that opened the socket. What it returns, if it's a function, is called when the session ends:

```js
const everyone = new Set();

attach(server, {
  path: "/chat",
  program: Elm.Main,
  flags: ({ request }) => ({ name: userFor(request) }),
  onSession({ ports, flags }) {
    const say = (text) => {
      for (const other of everyone) other.hear.send({ name: flags.name, text });
    };
    ports.say.subscribe(say);
    everyone.add(ports);
    return () => {
      everyone.delete(ports);
      ports.say.unsubscribe(say);
    };
  },
});
```

That's a chat room: `say` is a port the program sends on when someone posts, and `hear` one it subscribes to. [examples/chat](../examples/chat) is the whole thing. A session lasts as long as its page, through reconnects, so `onSession` runs once per page. If it throws, the session doesn't start and the socket closes, as when `flags` throws.

`session` returns the same ports, for hosts that run sessions themselves. Elm leaves out ports the program never uses, and a closed session ignores its ports.

## Without websockets

Some hosts and proxies don't pass websockets on. For those, a page can use server-sent events, which bring the server's messages down one long response and send the page's back in POSTs, or long polling, which asks for news in requests the server holds until there is some, and works wherever HTTP does:

```js
stream(document.getElementById("app"), "/app", { transport: "sse" }); // or "polling"
```

```html
<jorn-server-component route="/app" transport="polling"></jorn-server-component>
```

`attach` takes all three unless you list the ones it should in `transports`, like `transports: ["websocket"]`. A page that asks for server-sent events or polling where they aren't listed is turned away, and stays closed. A websocket that isn't listed is refused before it opens, which looks to the page like a server it can't reach, so it keeps trying: give `stream` a transport your server takes.

`attach` serves all three on the same `path`, and nothing else changes: sessions resume after drops, and the origin check, `authorize` and the limits apply as they do to sockets. The requests go to `path` with a `jorn` parameter, which `attach` answers before your server's own request handlers see them, so attach it once they're in place, as `createServer(handler)` does. A poll waits up to `poll` milliseconds (25 seconds) for something to send. Browsers open at most six HTTP/1.1 connections to a server, and each page's event stream or waiting poll holds one, so serve them over HTTP/2 if people open many pages at once.

## Calling server code

`update` reaches server code, like a database, with `Effect.call`, which sends `update` the answer, or `Effect.client`, which doesn't. Give `attach` the functions by name in `effects`:

```js
attach(server, {
  path: "/app",
  program: Elm.Main,
  flags: ({ request }) => ({ user: userFor(request) }),
  effects: {
    posts: (page, { flags }) => db.query("select title, body from posts where author = $1 limit 20 offset $2", [flags.user, page * 20]),
  },
});
```

```elm
Effect.call "posts" (Encode.int page) (Decode.list post) GotPosts
```

Each function gets the effect's payload, and a context with the session's `flags` and the `request` that opened its connection, which is where to find who the user is. What it returns, or what its promise resolves to, reaches `update` as JSON, and an error it throws or a promise that rejects is a `Failed`, as with a call the page answers. It runs once, on the server, and never reaches the page, even when the page reconnects or asks for the whole view. Names `effects` doesn't have go to the page, so one program can query a database and read the clipboard. A payload is built by your program, but what's in it may come from the user, so check it as you would any input.

`session` takes `effects` too, and gives them `flags`.

## Dropped connections and limits

A page whose connection drops reconnects by itself and resumes its session. The session waits `linger` milliseconds for it (30 seconds by default), and the program keeps its last `replay` messages (256), up to `maxReplayBytes` of them (1 MiB), to catch the page up. A page that missed more gets the whole view again. A page that closes on purpose, or a tab that closes, ends its session straight away.

The server pings every socket every `heartbeat` milliseconds (30 seconds) and drops one that didn't answer the last ping, and a page that's polling and doesn't ask again within that time, so dead connections don't hold sessions forever.

| Option | Default | |
|---|---|---|
| `linger` | `30_000` | How long a session waits for its page to reconnect, in ms. 0 ends it at once |
| `replay` | `256` | How many recent messages a session keeps for a reconnecting page |
| `maxReplayBytes` | `1 MiB` | How much of them, as JSON, it keeps. Past that, the oldest go |
| `heartbeat` | `30_000` | How often to ping each socket, in ms |
| `poll` | `25_000` | How long a poll waits for something to send, in ms |
| `maxSessions` | no limit | More pages than this, counting the sessions waiting for theirs, are told to try later (close code 1013) |
| `maxMessagesPerSecond` | `1_000` | A page that sends faster than this, with bursts of up to twice it, is disconnected (close code 1008). The `painted` messages the server asks for don't count. `Infinity` turns it off |
| `maxPayload` | no limit | A bigger message disconnects the page |
| `maxBuffered` | no limit | A page that doesn't read what it's sent, with more than this waiting for it, is taken for gone. It gets what it missed when it reconnects |
| `transports` | all three | The ways pages may connect: `"websocket"`, `"sse"` and `"polling"` |

Each session gets a number in the logs. `attach` logs to `log.info` when a session starts, resumes or ends and why, and to `log.warn` and `log.error` when something goes wrong, quoting at most 1000 characters of what a page sent. Pass your own `log` to send these elsewhere.

Every session runs on the one JavaScript thread, so a page sending nonstop slows every other session. That's the one limit `attach` sets unless you change it: a page sending more than 1,000 messages a second is disconnected. It sets none of the other three unless you do, and leaves the rest of protecting the server to you, as with a server you write yourself: one huge message also slows every session, and a server that runs out of memory stops with every session on it. A server open to anyone should set them, or limit pages in a proxy in front of it. [`bench/server.ts`](../bench#the-server) measures what sessions cost, to set them by, with the todos example holding 20 todos.

A session takes about 80 KiB of memory when it has only mounted, and about 230 KiB once it keeps as many messages to replay and views as it ever does, so 4,000 take under 1 GiB. A bigger model or view takes more, and JavaScript can't measure one session's memory, so the limit counts sessions: measure a session of your own program, and set `maxSessions` to what your server holds. Node gives its heap a share of the machine's memory: `node -p "v8.getHeapStatistics().heap_size_limit"` says how much, in bytes, and `--max-old-space-size` changes it.

Events are cheap next to the frames they cause, and a session renders at most one frame every 16 ms. A page typing as fast as it can costs the server about 18 µs of CPU an event. One typing 60 times a second, with a frame for each, keeps 5% of a core busy, and one at 1,000 a second 9%, about the same as at 250, while one sending as fast as it can keeps a whole core busy. Browsers send scroll and pointer move events once a frame of the screen at most, so even on a 240 Hz screen, a page with a couple of handlers for them stays well under 1,000 a second. So the default turns away only a page that floods the server, and what it lets through costs about what the frames do. `maxPayload` needs room for the biggest message a page sends: its join, with the flags the page passes, and its events, with the fields they include.

A session's own memory stays bounded whatever you set: a page that comes back gets at most `replay` and `maxReplayBytes` of what it missed, and a program keeps at most 1,024 calls waiting for the page's answers and its last 32 views, to route late events by.

## Keeping sessions across a deploy

A restart ends every session, and a page that reconnects to the new server starts over from `init`. A program made with `Jorn.resumable` can carry on instead. Give `attach` somewhere to keep `snapshots`, and close it when the server is told to stop:

```js
import { attach, fileSnapshots } from "jorn/server";

const app = attach(server, {
  path: "/app",
  program: Elm.Main,
  snapshots: fileSnapshots("./sessions"),
});

process.once("SIGTERM", async () => {
  await app.close();
  process.exit(0);
});
```

`close` saves each resumable session's model, as the program's `encode` writes it, under the session's id, and then ends the sessions. Their pages reconnect by themselves, to whichever server is up next, which may run a newer version of the program, and keep trying, every five seconds at most, however long it takes to start. A page that names a saved session gets a new session that picks up from it: the new version's `decoder` reads the model, and its `restore` gets it, with what `flags` gives the new session, in place of `init`. The page gets the whole view and carries on. The snapshot is deleted once its page is back.

Only the model is saved, so work that was in flight when the server stopped, like an HTTP request or a call, is lost, and so are contexts: `restore` is where to start them again. A model the new `decoder` can't read, because its type changed in a way the decoder doesn't handle, starts its page over from `init`, and the log says where the decoder failed, without the model. To carry a model across a change to its type, have `jorn codecs` keep the versions of the model, with a typed migration from each to the next, and use the `encode` and `decoder` it writes for them: see [Versions of a model](../cli/README.md#versions-of-a-model). What a page sends while the server is saving is lost, as in any restart, and a program that isn't resumable has nothing to save.

`snapshots` takes any store with `get(id)`, `set(id, json)` and `delete(id)`, each of which can return a promise: a `Map`, which keeps them while the process lives, `fileSnapshots(folder)`, which writes each one to its own file in `folder`, readable only by the server's user, or a table in your database, for servers on more than one machine. A snapshot holds what's in the model, so keep it as private as the model is. One whose page never comes back stays until the store lets it go, so give the store an expiry if it has one, or clear old files out of the folder. `close` waits at most a second for each session's model, and saves them all at once.

## When a program throws

Elm code can throw: `modBy 0` does, and so does a recursion too deep for the stack, which a large enough message from a page can set off. When `update` or `view` throws on a page's message, on a frame, or on a message server code sends into a port, only that session stops. The error is logged, the page reconnects and starts over in a new session, and every other session carries on. `session` hands the error to `onCrash`. What a subscriber to one of the program's ports throws is logged, and the session carries on.

A throw while Elm runs a command, like `update` with a task's result or an HTTP response, happens inside the Elm runtime that every session of the program shares, and leaves it stuck. Then the process stops with the error, so whatever runs it can start it again. `Browser.Dom` tasks and `elm/file` stop it the same way.

## API

| | |
|---|---|
| `attach(server, { program, path, flags, authorize, origins, ports, onSession, effects, transports, linger, replay, maxReplayBytes, heartbeat, poll, maxSessions, maxMessagesPerSecond, maxPayload, maxBuffered, snapshots, log })` | Serve `program` to pages that connect to `path` on an HTTP server, over websockets, server-sent events or polling. Leaves other requests alone. Returns `{ sessions, close() }`. `close()` gives a promise, and with `snapshots` it saves the resumable sessions before it ends them. |
| `render(program, { flags, url, ports, timeout, log })` | The program's first view as HTML: a promise of `{ html, title }`, with `title` only for an app that sets one. Rejects if the program won't start, or has no view within `timeout` milliseconds (5000). An app with URL routing needs `url`. |
| `session(program, { send, flags, url, restore, ports, replay, maxReplayBytes, effects, log, onCrash })` | Start one instance of `program` with no transport. `send` gets each message for the page, and the same as JSON. Hand the page's messages to `.receive(message)` and call `.close()` when it goes away. `url` is the page's address, which an app with URL routing needs to start. `.ports` are the program's own ports. Every message for the page but `handled` has a `seq`. With `replay`, the program keeps that many of the last ones, up to `maxReplayBytes` of them, and `.resume(seen)` gives a promise of what a page that comes back after applying `seen` should get before anything newer: `{ messages, remounted }`. If the program throws, the session stops and `onCrash` gets the error. `.snapshot()` gives a promise of a `Jorn.resumable` program's model and address, `{ model, url }`, or `undefined` for any other program, and `restore` starts a new session from one, with the program's `restore` in place of `init`. `.restored` is a promise of whether it did. For hosts that move the messages themselves. |
| `fileSnapshots(folder)` | A store for `attach`'s `snapshots` that keeps each session's snapshot in its own file in `folder`, made when it's first needed. A file is written whole or not at all, and only the server's user can read it. |
| `XMLHttpRequest` | The one the first session defines for `elm/http` when the process has none. Set `globalThis.XMLHttpRequest` to it yourself if something needs it before then. |

If your program's ports aren't called `toJorn` and `fromJorn`, pass `ports: { toJorn: "...", fromJorn: "..." }`.

## Tests

`test/run.ts` runs a session on its own, then pages in jsdom against a real server over real sockets: batching, every kind of effect, separate sessions, and the refusals. `test/reconnect.ts` puts a TCP proxy between the pages and the server and silences or cuts it, including halfway through a patch, to check that pages resume, catch up, remount or start over, that heartbeats find silent connections, and that the limits hold. `test/transports.ts` does the same over server-sent events and polling, and checks what the server answers each kind of request. `test/http.ts` uses the `XMLHttpRequest` the way `elm/http` does, against a local HTTP server, and `test/http-elm.ts` runs `elm/http` itself in a server component. `test/resumable.ts` saves the sessions of a `Jorn.resumable` program, on its own and through `attach`, and picks them up after a restart onto a newer version, from a `Map` and from files, then checks what happens when a model can't be read, or can through a migration, a program isn't resumable, or a store fails. Its programs use the codecs `jorn codecs` writes, which `test/elm/generated` keeps, and the versions of a model in `test/elm/migrations`. `test/chat.ts` runs the chat example with three pages, and `test/stuck.ts` is a program that throws while Elm runs a command, which `test/run.ts` starts to check that the process stops and says why. `client/test/example.ts server` runs the todos example on the server, and `client/test/routing.ts server` an app with URL routing. CI runs them on Node, Deno and Bun. See [CONTRIBUTING.md](../CONTRIBUTING.md) for how to run them.
