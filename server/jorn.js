// Jorn server runtime, for Node.
//
// Runs a compiled Jorn program (Jorn.simple or Jorn.application) on the
// server, one instance per connected page, and streams it to the page over a
// websocket in the wire format of PROTOCOL.md. The page side is `stream` in
// client/jorn.js.
//
//   import { createServer } from "node:http";
//   import { attach } from "./jorn.js";
//
//   const server = createServer(servePage);
//   attach(server, { path: "/app", program: Elm.Main });
//   server.listen(8000);
//
// `render` gives a program's first view as HTML, for the page that holds it,
// so it shows before any script has loaded. The page's `start` or `stream`
// adopts that HTML instead of rebuilding it.
//
// `session` is the part underneath: one running program and no transport,
// for hosts that move the messages themselves.
//
// Server code reaches a running session through the program's own ports:
// `attach` hands each session's ports to `onSession` as it starts.
//
// elm/http needs XMLHttpRequest, so the first session defines the one in
// http.js globally if the process has none.

import { randomUUID } from "node:crypto";
import { WebSocketServer } from "ws";
import { XMLHttpRequest } from "./http.js";

export { XMLHttpRequest };

// The version of the server mode messages in PROTOCOL.md. A page that speaks
// another one is turned away instead of half working.
const PROTOCOL = 0;

// At most one render per frame's worth of time, as in a browser. A lone event
// still renders right away, and a `beforePaint` loop can't spin the server.
const FRAME_MS = 16;

/**
 * Run `program` just long enough to get its first view, and give it back as
 * HTML, for the first load of a page. Put `html` in the element the app will
 * run in, and `title` in the page's `<title>` if the app sets one. When the
 * app starts in the page, with `start` or `stream`, it adopts this HTML:
 * every node that fits the view is kept, and only what differs is changed.
 *
 * The HTML comes from the program itself, written by `Element.toString`, so
 * it's exactly what the app's own tests and `Jorn.Static` see.
 *
 * Give it the same `flags` and `url` the app will start with in the page, so
 * its first view there is the same. For a client app, the page has to pass
 * those flags to `start`, for example from JSON in a
 * `<script type="application/json">` that the server writes next to the
 * HTML. For a server app, `attach`'s `flags` sees the same request.
 *
 * Effects `init` starts, like HTTP requests, are dropped with the program,
 * so the HTML is the view before any of them answer. Rejects if the program
 * won't start, or has no view within `timeout` milliseconds.
 *
 * @param {{ init: (options: { flags?: unknown }) => { ports: Record<string, any> } }} program
 * @param {{ flags?: unknown, url?: string, ports?: { toJorn?: string, fromJorn?: string }, timeout?: number, log?: Pick<Console, "warn"> }} options
 * @returns {Promise<{ html: string, title?: string }>}
 */
export function render(program, { flags, url, ports = {}, timeout = 5000, log = console } = {}) {
  return new Promise((resolve, reject) => {
    const { toJorn = "toJorn", fromJorn = "fromJorn" } = ports;
    let out = null;
    let into = null;
    let done = false;
    const finish = (settle) => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      out?.unsubscribe(listen);
      into?.send({ shutdown: true });
      settle();
    };
    const timer = setTimeout(() => finish(() => reject(new Error(`Jorn: the program had no view within ${timeout} ms`))), timeout);
    function listen(message) {
      if (message.error) log.warn(`Jorn: ${message.error}`);
      if (typeof message.html !== "string") return;
      const title = typeof message.title === "string" ? { title: message.title } : {};
      finish(() => resolve({ html: message.html, ...title }));
    }
    try {
      globalThis.XMLHttpRequest ??= XMLHttpRequest;
      const app = program.init(flags === undefined ? {} : { flags });
      out = app.ports?.[toJorn];
      into = app.ports?.[fromJorn];
      if (!out?.subscribe || !into?.send) {
        out = into = null;
        throw new TypeError(`Jorn: render needs a program with ports called ${toJorn} and ${fromJorn}`);
      }
      out.subscribe(listen);
      // An app with URL routing starts once it knows where the page is.
      if (typeof url === "string") into.send({ url });
      into.send({ html: true });
    } catch (error) {
      finish(() => reject(error));
    }
  });
}

/**
 * Start one instance of `program` and connect it to `send`. Hand everything
 * the page sends to `receive`, and call `close` when the page goes away.
 *
 * Throws if the program won't start, for example when `flags` don't match
 * what its `init` expects.
 *
 * The program's ports other than `toJorn` and `fromJorn` are in `ports`, for
 * server code to talk to it.
 *
 * `url` is the page's address. An app with URL routing (Jorn.Navigation)
 * starts once it has one.
 *
 * @param {{ init: (options: { flags?: unknown }) => { ports: Record<string, any> } }} program
 * @param {{ send: (message: object) => void, flags?: unknown, url?: string, ports?: { toJorn?: string, fromJorn?: string }, log?: Pick<Console, "warn"> }} options
 * @returns {{ ports: Record<string, any>, receive: (message: unknown) => void, close: () => void }}
 */
export function session(program, { send, flags, url, ports = {}, log = console } = {}) {
  if (typeof send !== "function") {
    throw new TypeError("Jorn: session needs a send function");
  }
  const { toJorn = "toJorn", fromJorn = "fromJorn" } = ports;
  globalThis.XMLHttpRequest ??= XMLHttpRequest;
  const app = program.init(flags === undefined ? {} : { flags });
  const out = app.ports?.[toJorn];
  const into = app.ports?.[fromJorn];
  if (!out?.subscribe || !into?.send) {
    throw new TypeError(`Jorn: session needs a program with ports called ${toJorn} and ${fromJorn}`);
  }

  let running = true;
  let frame = null;
  let lastFrame = -Infinity;

  function requestFrame() {
    if (frame) return;
    const wait = Math.max(0, lastFrame + FRAME_MS - performance.now());
    frame = setTimeout(() => {
      frame = null;
      lastFrame = performance.now();
      if (running) into.send({ frame: true });
    }, wait);
  }

  // Frames are kept here and errors are logged here. Only what the page
  // needs to draw, and where to take it, goes over the wire.
  function fromProgram(message) {
    if (!running) return;
    if (message.frame) requestFrame();
    if (message.error) log.warn(`Jorn: ${message.error}`);
    const title = typeof message.title === "string" ? { title: message.title } : {};
    if (message.mount) {
      send({ mount: message.mount, ...(message.painted && { painted: true }), ...(message.routing && { routing: true }), ...title });
    }
    if (message.patches) {
      send({ patches: message.patches, instructions: message.instructions ?? [], painted: message.painted === true, ...title });
    }
    if (message.navigate) send({ navigate: message.navigate });
  }
  out.subscribe(fromProgram);
  // An app with URL routing starts once it knows where the page is.
  if (typeof url === "string") into.send({ url });

  return {
    /**
     * The program's other ports, by name: `send` into the ones it subscribes
     * to, and `subscribe` to the ones it sends on. Elm leaves out ports the
     * program never uses.
     */
    ports: otherPorts(app.ports, toJorn, fromJorn),

    /**
     * Pass on a message from the page: an event, word that it painted, a
     * request for the whole view because it lost track, its new address, or
     * a link someone clicked.
     */
    receive(message) {
      if (!running || message === null || typeof message !== "object") return;
      // Only these. Frames and shutdown are the server's to decide.
      if (message.event !== undefined) into.send({ event: message.event });
      else if (message.painted === true) into.send({ painted: true });
      else if (message.remount === true) into.send({ remount: true });
      else if (typeof message.url === "string") into.send({ url: message.url });
      else if (typeof message.link === "string") into.send({ link: message.link });
    },

    /** Stop the program. Anything after this is ignored, and its ports go quiet. */
    close() {
      if (!running) return;
      running = false;
      clearTimeout(frame);
      out.unsubscribe(fromProgram);
      into.send({ shutdown: true });
    },
  };
}

/**
 * Serve `program` to pages that connect to `path` on `server`, one session
 * per page.
 *
 * `flags` decides what each session's `init` gets. It's given the HTTP
 * request that opened the socket and whatever flags the page passed to
 * `stream`, and can return a promise. The page's flags are untrusted input:
 * anyone can send anything. Without `flags`, `init` gets none.
 *
 * Browsers attach cookies to websockets from any site, so only pages from the
 * server's own origin may connect, unless `origins` lists others. Clients that
 * aren't browsers send no origin and are let in. For more, `authorize` gets
 * the request and the page's `csrfToken` before anything starts, and turns the
 * page away if it returns false.
 *
 * A page whose connection drops keeps its session for `linger` milliseconds.
 * If it comes back in time, it gets the messages it missed, or the whole view
 * when it missed too many to replay. A page that closes on purpose ends its
 * session straight away.
 *
 * `onSession` is how server code reaches the sessions. It's called as each
 * session starts, with the program's ports other than `toJorn` and
 * `fromJorn`, the flags its `init` got, and the request that opened the
 * socket. It can return a function, which is called when the session ends. If
 * it throws, the session doesn't start.
 *
 * @param {import("node:http").Server} server
 * @param {{
 *   program: object,
 *   path?: string,
 *   flags?: (context: { request: import("node:http").IncomingMessage, page: unknown }) => unknown,
 *   authorize?: (context: { request: import("node:http").IncomingMessage, csrfToken: string | undefined }) => boolean | Promise<boolean>,
 *   origins?: string[],
 *   ports?: { toJorn?: string, fromJorn?: string },
 *   onSession?: (session: { ports: Record<string, any>, flags: unknown, request: import("node:http").IncomingMessage }) => void | (() => void),
 *   heartbeat?: number,
 *   linger?: number,
 *   replay?: number,
 *   maxSessions?: number,
 *   maxMessagesPerSecond?: number,
 *   maxPayload?: number,
 *   log?: Pick<Console, "warn" | "error"> & Partial<Pick<Console, "info">>,
 * }} options
 * @returns {{ readonly sessions: number, close: () => Promise<void> }}
 */
export function attach(
  server,
  {
    program,
    path = "/",
    flags,
    authorize,
    origins = [],
    ports,
    onSession,
    heartbeat = 30_000,
    linger = 30_000,
    replay = 256,
    maxSessions = Infinity,
    maxMessagesPerSecond = 100,
    maxPayload = 1 << 20,
    log = console,
  } = {},
) {
  if (!program || typeof program.init !== "function") {
    throw new TypeError("Jorn: attach needs a compiled program, like Elm.Main");
  }
  const sockets = new WebSocketServer({ noServer: true, maxPayload });
  const allowed = new Set(origins);
  const live = new Map(); // session id -> Session, connected or waiting for its page
  const info = (line) => log.info?.(line);
  let counter = 0;

  function upgrade(request, socket, head) {
    if (new URL(request.url, "http://localhost").pathname !== path) return; // Someone else's.
    const origin = request.headers.origin;
    if (origin !== undefined && !allowed.has(origin) && !sameOrigin(origin, request)) {
      log.warn(`Jorn: refused a connection from ${origin}`);
      socket.end("HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n");
      return;
    }
    sockets.handleUpgrade(request, socket, head, (ws) => sockets.emit("connection", ws, request));
  }
  server.on("upgrade", upgrade);

  // Dead connections don't always say so. Browsers answer pings on their
  // own, so a socket that missed one is gone.
  const pulse = setInterval(() => {
    for (const socket of sockets.clients) {
      if (socket.missedPing) {
        socket.reason = "it stopped answering";
        socket.terminate();
      } else {
        socket.missedPing = true;
        socket.ping();
      }
    }
  }, heartbeat);
  pulse.unref?.();

  // One running program and the page it's drawing, if any. Its id is the
  // page's key to it when it reconnects, so it's random and never logged.
  class Session {
    constructor(socket) {
      this.id = randomUUID();
      this.name = `session ${++counter}`;
      this.socket = socket;
      this.seq = 0;
      this.sent = []; // The last `replay` messages, for a page that reconnects.
      this.expiry = null;
      this.program = null;
      this.ended = null; // What onSession asked to have called at the end.
      this.url = undefined; // Where the page last said it was.
      live.set(this.id, this);
    }

    send(message) {
      const text = JSON.stringify({ seq: ++this.seq, ...message });
      this.sent.push({ seq: this.seq, text });
      if (this.sent.length > replay) this.sent.shift();
      // While the page is away the message waits in `sent` for it to come back.
      if (this.socket && this.socket.readyState === this.socket.OPEN) this.socket.send(text);
    }

    resume(socket, seen, url) {
      if (this.socket) {
        // The page reconnected before its old socket noticed it was dead.
        this.socket.reason = "the page reconnected";
        this.socket.terminate();
      }
      clearTimeout(this.expiry);
      this.socket = socket;
      const missed = this.sent.filter((message) => message.seq > seen);
      const replayable = Number.isInteger(seen) && seen <= this.seq && (seen === this.seq || missed[0]?.seq === seen + 1);
      info(`Jorn: ${this.name} resumed${replayable ? `, ${missed.length} messages behind` : ", too far behind to catch up, so it gets the whole view"}`);
      if (replayable) for (const message of missed) socket.send(message.text);
      else this.program.receive({ remount: true });
      // The page may have moved while it was away, with the back button.
      if (typeof url === "string" && url !== this.url) this.address(url);
    }

    address(url) {
      this.url = url;
      this.program.receive({ url });
    }

    // The page's socket closed. Wait for it to come back, unless it said goodbye.
    detach(socket, code) {
      if (this.socket !== socket) return;
      this.socket = null;
      if (code === 1000 || code === 1001 || socket.refused || linger <= 0) {
        this.end(socket.reason ?? "the page closed");
      } else {
        info(`Jorn: ${this.name} lost its page (${socket.reason ?? `code ${code}`}), waiting ${linger} ms for it to come back`);
        this.expiry = setTimeout(() => this.end("the page didn't come back"), linger);
      }
    }

    end(reason) {
      clearTimeout(this.expiry);
      this.socket = null; // So its socket closing later doesn't wait for a page.
      live.delete(this.id);
      try {
        this.ended?.();
      } catch (error) {
        log.error(`Jorn: ${this.name}'s onSession cleanup failed: ${error?.message ?? error}`);
      }
      this.program?.close();
      info(`Jorn: ${this.name} ended: ${reason}`);
    }
  }

  sockets.on("connection", (socket, request) => {
    let current = null;
    let joined = false;
    // A token bucket: bursts of up to twice the rate are fine.
    let tokens = 2 * maxMessagesPerSecond;
    let lastRefill = performance.now();

    // Turned away on purpose, so there's nothing to wait for.
    function refuse(code, reason) {
      socket.reason = reason;
      socket.refused = true;
      socket.close(code, reason);
    }

    socket.on("pong", () => (socket.missedPing = false));

    socket.on("message", async (data, isBinary) => {
      socket.missedPing = false;
      const now = performance.now();
      tokens = Math.min(2 * maxMessagesPerSecond, tokens + ((now - lastRefill) * maxMessagesPerSecond) / 1000);
      lastRefill = now;
      if (tokens < 1) {
        log.warn(`Jorn: ${current?.name ?? "a page"} sent more than ${maxMessagesPerSecond} messages a second`);
        refuse(1008, "Too many messages");
        return;
      }
      tokens -= 1;

      let message;
      try {
        message = JSON.parse(isBinary ? Buffer.from(data).toString() : data.toString());
      } catch {
        refuse(1007, "Messages must be JSON");
        return;
      }

      if (joined) {
        if (message?.ping === true) socket.send(JSON.stringify({ pong: true }));
        else if (typeof message?.url === "string") current?.address(message.url);
        else current?.program?.receive(message);
        return;
      }
      // The first message says which protocol the page speaks, carries its
      // flags, and names its session if it's coming back to one.
      const join = message?.join;
      if (join?.protocol !== PROTOCOL) {
        refuse(1002, `Expected a join for protocol ${PROTOCOL}`);
        return;
      }
      joined = true;
      try {
        const csrfToken = typeof join.csrfToken === "string" ? join.csrfToken : undefined;
        if (authorize && !(await authorize({ request, csrfToken }))) {
          refuse(1008, "Not allowed");
          return;
        }
        if (socket.readyState !== socket.OPEN) return;

        const known = typeof join.session === "string" ? live.get(join.session) : undefined;
        if (known) {
          current = known;
          known.resume(socket, join.seen, join.url);
          return;
        }
        if (live.size >= maxSessions) {
          log.warn(`Jorn: turned a page away, ${maxSessions} sessions is the most allowed`);
          refuse(1013, "Too many sessions");
          return;
        }

        const value = flags ? await flags({ request, page: join.flags }) : undefined;
        if (socket.readyState !== socket.OPEN) return;
        // A page coming back to a session that's gone gets a new one, and a
        // fresh mount replaces whatever it was showing.
        current = new Session(socket);
        current.send({ session: current.id });
        if (typeof join.url === "string") current.url = join.url;
        try {
          current.program = session(program, { flags: value, url: current.url, ports, log, send: (out) => current.send(out) });
          const ended = onSession?.({ ports: current.program.ports, flags: value, request });
          if (typeof ended === "function") current.ended = ended;
        } catch (error) {
          current.program?.close();
          live.delete(current.id);
          current = null;
          throw error;
        }
        info(`Jorn: ${current.name} started${join.session ? ", in place of one that had ended" : ""}`);
      } catch (error) {
        log.error(`Jorn: couldn't start a session: ${error?.message ?? error}`);
        refuse(1011, "The session couldn't start");
      }
    });

    socket.on("close", (code) => current?.detach(socket, code));
    socket.on("error", (error) => log.warn(`Jorn: ${error.message}`));
  });

  return {
    /** How many sessions are running, counting ones waiting for their page to come back. */
    get sessions() {
      return live.size;
    },

    /** Stop accepting pages, and end every session. */
    close() {
      server.off("upgrade", upgrade);
      clearInterval(pulse);
      for (const current of [...live.values()]) current.end("the server is closing");
      for (const socket of sockets.clients) socket.terminate();
      return new Promise((resolve) => sockets.close(() => resolve()));
    },
  };
}

// A program's ports apart from the two Jorn talks to it on.
function otherPorts(ports, toJorn, fromJorn) {
  return Object.fromEntries(Object.entries(ports).filter(([name]) => name !== toJorn && name !== fromJorn));
}

function sameOrigin(origin, request) {
  try {
    return new URL(origin).host === request.headers.host;
  } catch {
    return false;
  }
}
