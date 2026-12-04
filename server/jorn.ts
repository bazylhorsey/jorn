// Jorn server runtime, for Node.
//
// Runs a compiled Jorn program (Jorn.simple, Jorn.application or
// Jorn.component) on the server, one instance per connected page, and streams
// it to the page over a websocket in the wire format of PROTOCOL.md. The page
// side is `stream` in client/jorn.ts.
//
//   import { createServer } from "node:http";
//   import { attach } from "jorn/server";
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
// http.ts globally if the process has none.

import { randomUUID } from "node:crypto";
import type { IncomingMessage, Server } from "node:http";
import type { Duplex } from "node:stream";
import { WebSocketServer, type WebSocket } from "ws";
import type { Answer, FromPage, FromProgram, Ports, Program, Resumed, ToPage, ToProgram } from "../client/jorn.ts";
import { XMLHttpRequest } from "./http.ts";

export { XMLHttpRequest };
export type { FromPage, Ports, Program, Resumed, ToPage };

// The version of the server mode messages in PROTOCOL.md. A page that speaks
// another one is turned away instead of half working.
const PROTOCOL = 2;

// At most one render per frame's worth of time, as in a browser. A lone event
// still renders right away, and a `beforePaint` loop can't spin the server.
const FRAME_MS = 16;

/** The names of the two ports Jorn talks to a program on, if they aren't `toJorn` and `fromJorn`. */
export type PortNames = { toJorn?: string; fromJorn?: string };

/** Where the runtime writes what happens. `console` will do. */
export type Log = Pick<Console, "warn" | "error"> & Partial<Pick<Console, "info">>;

/** One running program, with no transport. See `session`. */
export type Session = {
  /** The program's ports other than `toJorn` and `fromJorn`. */
  ports: Ports;
  /** Pass on a message from the page. */
  receive(message: unknown): void;
  /** A page that applied everything up to `seen` is back: what it missed. */
  resume(seen: number): Promise<Resumed>;
  /** The page connected, or its connection dropped, for a component's `onConnect` and `onDisconnect`. */
  connected(yes: boolean): void;
  /** Stop the program. */
  close(): void;
};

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
 */
export function render(
  program: Program,
  {
    flags,
    url,
    ports = {},
    timeout = 5000,
    log = console,
  }: { flags?: unknown; url?: string; ports?: PortNames; timeout?: number; log?: Pick<Console, "warn"> } = {},
): Promise<{ html: string; title?: string }> {
  return new Promise((resolve, reject) => {
    const { toJorn = "toJorn", fromJorn = "fromJorn" } = ports;
    let out: Ports[string] | null = null;
    let into: Ports[string] | null = null;
    let done = false;
    const finish = (settle: () => void) => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      out?.unsubscribe(listen);
      into?.send({ shutdown: true } satisfies ToProgram);
      settle();
    };
    const timer = setTimeout(() => finish(() => reject(new Error(`Jorn: the program had no view within ${timeout} ms`))), timeout);
    function listen(message: FromProgram) {
      if ("error" in message && message.error) log.warn(`Jorn: ${message.error}`);
      if (!("html" in message) || typeof message.html !== "string") return;
      const { html } = message;
      const title = typeof message.title === "string" ? { title: message.title } : {};
      finish(() => resolve({ html, ...title }));
    }
    try {
      globalThis.XMLHttpRequest ??= XMLHttpRequest as unknown as typeof globalThis.XMLHttpRequest;
      const app = program.init(flags === undefined ? {} : { flags });
      out = app.ports?.[toJorn] ?? null;
      into = app.ports?.[fromJorn] ?? null;
      if (!out?.subscribe || !into?.send) {
        out = into = null;
        throw new TypeError(`Jorn: render needs a program with ports called ${toJorn} and ${fromJorn}`);
      }
      out.subscribe(listen);
      // An app with URL routing starts once it knows where the page is.
      if (typeof url === "string") into.send({ url } satisfies ToProgram);
      into.send({ html: true } satisfies ToProgram);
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
 * Every message for the page has a `seq`, counting up from 1. With `replay`,
 * the program keeps that many of the last ones, so `resume` can catch up a
 * page that reconnects.
 */
export function session(
  program: Program,
  {
    send,
    flags,
    url,
    ports = {},
    replay = 0,
    log = console,
  }: { send: (message: ToPage) => void; flags?: unknown; url?: string; ports?: PortNames; replay?: number; log?: Pick<Console, "warn"> },
): Session {
  if (typeof send !== "function") {
    throw new TypeError("Jorn: session needs a send function");
  }
  const { toJorn = "toJorn", fromJorn = "fromJorn" } = ports;
  globalThis.XMLHttpRequest ??= XMLHttpRequest as unknown as typeof globalThis.XMLHttpRequest;
  const app = program.init(flags === undefined ? {} : { flags });
  const out = app.ports?.[toJorn];
  const into = app.ports?.[fromJorn];
  if (!out?.subscribe || !into?.send) {
    throw new TypeError(`Jorn: session needs a program with ports called ${toJorn} and ${fromJorn}`);
  }
  const tell = (message: ToProgram) => into.send(message);

  let running = true;
  let frame: ReturnType<typeof setTimeout> | null = null;
  let lastFrame = -Infinity;
  const resuming: ((resumed: Resumed) => void)[] = []; // Waiting for the program's answer, in order.

  function requestFrame() {
    if (frame) return;
    const wait = Math.max(0, lastFrame + FRAME_MS - performance.now());
    frame = setTimeout(() => {
      frame = null;
      lastFrame = performance.now();
      if (running) tell({ frame: true });
    }, wait);
  }

  // Frames are kept here and errors are logged here. Only what the page
  // applies, numbered by the program, goes over the wire.
  function fromProgram(message: FromProgram) {
    if (!running) return;
    if ("frame" in message) requestFrame();
    if ("error" in message && message.error) log.warn(`Jorn: ${message.error}`);
    if ("resumed" in message) resuming.shift()?.(message.resumed);
    if ("seq" in message && Number.isInteger(message.seq)) send(message);
  }
  out.subscribe(fromProgram);
  if (replay > 0) tell({ keep: replay });
  // An app with URL routing starts once it knows where the page is.
  if (typeof url === "string") tell({ url });

  return {
    /**
     * The program's other ports, by name: `send` into the ones it subscribes
     * to, and `subscribe` to the ones it sends on. Elm leaves out ports the
     * program never uses.
     */
    ports: otherPorts(app.ports ?? {}, toJorn, fromJorn),

    /**
     * Pass on a message from the page: an event, word that it painted, a
     * request for the whole view because it lost track, its new address, a
     * link someone clicked, the answer to a call, the value of a context, or
     * what a component's element was given.
     */
    receive(received) {
      if (!running || received === null || typeof received !== "object") return;
      const message = received as Record<string, unknown>;
      // Only these. Frames, lifecycle and shutdown are the server's to decide.
      if (message.event !== undefined) {
        const event = message.event as Extract<ToProgram, { event: unknown }>["event"];
        tell(Number.isInteger(message.seen) ? { event, seen: message.seen as number } : { event });
      } else if (message.painted === true) tell({ painted: true });
      else if (message.remount === true) tell(Number.isInteger(message.seen) ? { remount: true, seen: message.seen as number } : { remount: true });
      else if (typeof message.url === "string") tell({ url: message.url });
      else if (typeof message.link === "string") tell({ link: message.link });
      else if (Number.isInteger(message.call)) tell(answerOf(message));
      else if (named(message.context, "key")) tell({ context: { key: message.context.key, value: message.context.value ?? null } });
      else if (named(message.attribute, "name") && (typeof message.attribute.value === "string" || message.attribute.value === null)) {
        tell({ attribute: { name: message.attribute.name, value: message.attribute.value as string | null } });
      } else if (named(message.property, "name")) tell({ property: { name: message.property.name, value: message.property.value ?? null } });
    },

    connected(yes) {
      if (running) tell({ lifecycle: yes ? "connect" : "disconnect" });
    },

    /**
     * A page that applied everything up to `seen` is back. Resolves to what
     * it should be sent before anything newer: the messages it missed, if the
     * program still has them all, or else the whole view (`remounted`).
     * Messages the program sends before it resolves are in it too.
     */
    resume(seen) {
      if (!running) return Promise.resolve({ messages: [], remounted: false });
      return new Promise((resolve) => {
        resuming.push(resolve);
        tell({ resume: Number.isInteger(seen) ? seen : -1 });
      });
    },

    /** Stop the program. Anything after this is ignored, and its ports go quiet. */
    close() {
      if (!running) return;
      running = false;
      if (frame) clearTimeout(frame);
      out.unsubscribe(fromProgram);
      tell({ shutdown: true });
      for (const resolve of resuming.splice(0)) resolve({ messages: [], remounted: false });
    },
  };
}

// An object with a string under `field`, like `{ "key": "theme", ... }`.
function named<F extends string>(value: unknown, field: F): value is Record<F, string> & Record<string, unknown> {
  return typeof value === "object" && value !== null && typeof (value as Record<string, unknown>)[field] === "string";
}

// An answer to a call, with only what an answer can hold.
function answerOf(message: Record<string, unknown>): Answer {
  const call = message.call as number;
  if (message.missing === true) return { call, missing: true };
  if (typeof message.error === "string") return { call, error: message.error };
  return { call, value: message.value ?? null };
}

/** What `attach` is given. See `attach`. */
export type AttachOptions = {
  program: Program;
  path?: string;
  flags?: (context: { request: IncomingMessage; page: unknown }) => unknown;
  authorize?: (context: { request: IncomingMessage; csrfToken: string | undefined }) => boolean | Promise<boolean>;
  origins?: string[];
  ports?: PortNames;
  onSession?: (session: { ports: Ports; flags: unknown; request: IncomingMessage }) => void | (() => void);
  heartbeat?: number;
  linger?: number;
  replay?: number;
  maxSessions?: number;
  maxMessagesPerSecond?: number;
  maxPayload?: number;
  log?: Log;
};

// A page's socket, and what the runtime notes about it.
type PageSocket = WebSocket & { missedPing?: boolean; reason?: string; refused?: boolean };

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
 */
export function attach(
  server: Server,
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
  }: AttachOptions,
): { readonly sessions: number; close: () => Promise<void> } {
  if (!program || typeof program.init !== "function") {
    throw new TypeError("Jorn: attach needs a compiled program, like Elm.Main");
  }
  const sockets = new WebSocketServer({ noServer: true, maxPayload });
  const allowed = new Set(origins);
  const live = new Map<string, Live>(); // session id -> Live, connected or waiting for its page
  const info = (line: string) => log.info?.(line);
  let counter = 0;

  function upgrade(request: IncomingMessage, socket: Duplex, head: Buffer) {
    if (new URL(request.url ?? "/", "http://localhost").pathname !== path) return; // Someone else's.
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
    for (const socket of sockets.clients as Set<PageSocket>) {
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
  class Live {
    id = randomUUID();
    name = `session ${++counter}`;
    socket: PageSocket | null;
    joining: PageSocket | null = null; // A page that's back, waiting for what it missed.
    expiry: ReturnType<typeof setTimeout> | undefined = undefined;
    program: Session | null = null;
    ended: (() => void) | null = null; // What onSession asked to have called at the end.
    url: string | undefined = undefined; // Where the page last said it was.

    constructor(socket: PageSocket) {
      this.socket = socket;
      live.set(this.id, this);
    }

    // While the page is away, the program keeps what it sends, to replay.
    send(message: ToPage) {
      if (this.socket && this.socket.readyState === this.socket.OPEN) this.socket.send(JSON.stringify(message));
    }

    async resume(socket: PageSocket, seen: unknown, url: unknown) {
      for (const old of [this.socket, this.joining]) {
        if (old) {
          // The page reconnected before its old socket noticed it was dead.
          old.reason = "the page reconnected";
          old.terminate();
        }
      }
      clearTimeout(this.expiry);
      // Nothing goes to the page until it has what it missed, in order.
      this.socket = null;
      this.joining = socket;
      const { messages, remounted } = await this.program!.resume(seen as number);
      if (this.joining !== socket) return;
      this.joining = null;
      this.socket = socket;
      info(`Jorn: ${this.name} resumed${remounted ? ", too far behind to catch up, so it gets the whole view" : `, ${messages.length} messages behind`}`);
      // The page holds its answers to calls until it knows its session is
      // still here.
      this.send({ session: this.id });
      for (const message of messages) this.send(message);
      // The page may have moved while it was away, with the back button.
      if (typeof url === "string" && url !== this.url) this.address(url);
      this.program?.connected(true);
    }

    address(url: string) {
      this.url = url;
      this.program?.receive({ url });
    }

    // The page's socket closed. Wait for it to come back, unless it said goodbye.
    detach(socket: PageSocket, code: number) {
      if (this.socket !== socket && this.joining !== socket) return;
      this.socket = null;
      this.joining = null;
      if (code === 1000 || code === 1001 || socket.refused || linger <= 0) {
        this.end(socket.reason ?? "the page closed");
      } else {
        info(`Jorn: ${this.name} lost its page (${socket.reason ?? `code ${code}`}), waiting ${linger} ms for it to come back`);
        this.expiry = setTimeout(() => this.end("the page didn't come back"), linger);
        this.program?.connected(false);
      }
    }

    end(reason: string) {
      clearTimeout(this.expiry);
      this.socket = null; // So its socket closing later doesn't wait for a page.
      this.joining = null;
      live.delete(this.id);
      try {
        this.ended?.();
      } catch (error) {
        log.error(`Jorn: ${this.name}'s onSession cleanup failed: ${(error as Error)?.message ?? error}`);
      }
      this.program?.close();
      info(`Jorn: ${this.name} ended: ${reason}`);
    }
  }

  sockets.on("connection", (socket: PageSocket, request: IncomingMessage) => {
    let current: Live | null = null;
    let joined = false;
    // A token bucket: bursts of up to twice the rate are fine.
    let tokens = 2 * maxMessagesPerSecond;
    let lastRefill = performance.now();

    // Turned away on purpose, so there's nothing to wait for.
    function refuse(code: number, reason: string) {
      socket.reason = reason;
      socket.refused = true;
      socket.close(code, reason);
    }

    socket.on("pong", () => (socket.missedPing = false));

    socket.on("message", async (data: Buffer | ArrayBuffer | Buffer[], isBinary: boolean) => {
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

      let message: Record<string, unknown> | null;
      try {
        message = JSON.parse(isBinary ? Buffer.concat(toBuffers(data)).toString() : data.toString());
      } catch {
        refuse(1007, "Messages must be JSON");
        return;
      }

      if (joined) {
        if (message?.ping === true) socket.send(JSON.stringify({ pong: true } satisfies ToPage));
        else if (typeof message?.url === "string") current?.address(message.url);
        else current?.program?.receive(message);
        return;
      }
      // The first message says which protocol the page speaks, carries its
      // flags, and names its session if it's coming back to one.
      const join = message?.join as Record<string, unknown> | undefined;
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
        const started = new Live(socket);
        current = started;
        started.send({ session: started.id });
        if (typeof join.url === "string") started.url = join.url;
        try {
          started.program = session(program, { flags: value, url: started.url, ports, replay, log, send: (out) => started.send(out) });
          const ended = onSession?.({ ports: started.program.ports, flags: value, request });
          if (typeof ended === "function") started.ended = ended;
          started.program.connected(true);
        } catch (error) {
          started.program?.close();
          live.delete(started.id);
          current = null;
          throw error;
        }
        info(`Jorn: ${started.name} started${join.session ? ", in place of one that had ended" : ""}`);
      } catch (error) {
        log.error(`Jorn: couldn't start a session: ${(error as Error)?.message ?? error}`);
        refuse(1011, "The session couldn't start");
      }
    });

    socket.on("close", (code: number) => current?.detach(socket, code));
    socket.on("error", (error: Error) => log.warn(`Jorn: ${error.message}`));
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
function otherPorts(ports: Ports, toJorn: string, fromJorn: string): Ports {
  return Object.fromEntries(Object.entries(ports).filter(([name]) => name !== toJorn && name !== fromJorn));
}

function sameOrigin(origin: string, request: IncomingMessage) {
  try {
    return new URL(origin).host === request.headers.host;
  } catch {
    return false;
  }
}

// A binary message, as ws gives it: one buffer, a list of fragments, or an
// ArrayBuffer.
function toBuffers(data: Buffer | ArrayBuffer | Buffer[]): Buffer[] {
  if (Array.isArray(data)) return data;
  return [Buffer.isBuffer(data) ? data : Buffer.from(data)];
}
