// Jorn server runtime, for Node, Deno and Bun.
//
// Runs a compiled Jorn program (Jorn.simple, Jorn.application or
// Jorn.component) on the server, one instance per connected page, and streams
// it to the page in the wire format of PROTOCOL.md, over a websocket, or with
// server-sent events or long polling where websockets aren't allowed. The
// page side is `stream` in client/jorn.ts.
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
// `attach` hands each session's ports to `onSession` as it starts. And the
// program reaches server code, like a database, with `Effect.call` and
// `Effect.client`, which run the functions in `attach`'s `effects`.
//
// elm/http needs XMLHttpRequest, so the first session defines the one in
// http.ts globally if the process has none.

import { randomUUID } from "node:crypto";
import { mkdir, readFile, rename, rm, writeFile } from "node:fs/promises";
import type { IncomingMessage, Server, ServerResponse } from "node:http";
import { join as joinPath } from "node:path";
import type { Duplex } from "node:stream";
import { WebSocketServer, type WebSocket } from "ws";
import type { Answer, FromPage, FromProgram, Instruction, Port, Ports, Program, Resumed, Snapshot, ToPage, ToProgram, Transport } from "../client/jorn.ts";
import { XMLHttpRequest } from "./http.ts";

export { XMLHttpRequest };
export type { FromPage, Ports, Program, Resumed, Snapshot, ToPage };

// The version of the server mode messages in PROTOCOL.md. A page that speaks
// another one is turned away instead of half working.
const PROTOCOL = 2;

// At most one render per frame's worth of time, as in a browser. A lone event
// still renders right away, and a `beforePaint` loop can't spin the server.
const FRAME_MS = 16;
// The most calls a session remembers sending the page. Its answer to any other
// call is dropped.
const ASKED = 1024;
// How long `close` waits for a session's model before saving the others.
const SAVE_MS = 1000;
// What `randomUUID` makes, and so every session's id. A page's join names
// one, and it's checked before a store sees it.
const SESSION_ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

/** The names of the two ports Jorn talks to a program on, if they aren't `toJorn` and `fromJorn`. */
export type PortNames = { toJorn?: string; fromJorn?: string };

/** Where the runtime writes what happens. `console` will do. */
export type Log = Pick<Console, "warn" | "error"> & Partial<Pick<Console, "info">>;

/**
 * Server code a program runs with `Effect.call` or `Effect.client`, by name.
 * It gets the effect's payload and the flags the session's `init` got, and
 * the request that opened the connection when `attach` runs it. What it
 * returns, or what its promise resolves to, goes back to `update` as JSON.
 */
export type ServerEffect = (payload: any, context: { flags: unknown; request?: IncomingMessage }) => unknown;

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
  /** A `Jorn.resumable` program's model and address, to start it again from. Undefined for any other. */
  snapshot(): Promise<Snapshot | undefined>;
  /** Whether the program picked up the model in `restore`. */
  restored: Promise<boolean>;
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
      if ("error" in message && message.error) log.warn(`Jorn: ${clip(message.error)}`);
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
      into.send({ fresh: true } satisfies ToProgram);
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
 * Every message for the page has a `seq`, counting up from 1, except
 * `handled`, which says which field events the program has had. With
 * `replay`, the program keeps that many of the last numbered ones, so `resume`
 * can catch up a page that reconnects, but no more than `maxReplayBytes` of
 * them together: past that, the oldest go. `send` gets each message as JSON
 * too.
 *
 * A program can throw, with `modBy 0` or a recursion too deep for the
 * stack. Then this session stops, as if closed, and `onCrash` gets the error.
 * Other sessions carry on.
 *
 * A `Jorn.resumable` program can be saved and started again, maybe as a newer
 * version: `snapshot` gives its model and address, and a new session given
 * that as `restore` carries on from it, with the program's `restore` in place
 * of `init`. `url` is where the page is now. `restored` says whether the
 * program took the model: one whose decoder can't read it starts over, and
 * so does a program that isn't resumable, and either says why in the log.
 */
export function session(
  program: Program,
  {
    send,
    flags,
    url,
    restore,
    ports = {},
    replay = 0,
    maxReplayBytes = 1 << 20,
    effects = {},
    log = console,
    onCrash,
  }: {
    send: (message: ToPage, json: string) => void;
    flags?: unknown;
    url?: string;
    restore?: Snapshot;
    ports?: PortNames;
    replay?: number;
    maxReplayBytes?: number;
    effects?: Record<string, ServerEffect>;
    log?: Pick<Console, "warn">;
    onCrash?: (error: unknown) => void;
  },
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

  let running = true;
  let started = false;
  let failed = false; // While it started, so `session` throws.
  let failure: unknown;

  function tell(message: ToProgram) {
    try {
      into!.send(message);
    } catch (error) {
      crash(error);
    }
  }

  // The program threw. Only this session stops.
  function crash(error: unknown) {
    if (!running) return;
    // A throw while Elm ran a command, like update with a task's result,
    // happens inside the Elm runtime, which every session of the program
    // shares, and leaves it stuck. Nothing can run again, so the process
    // stops, as it would for a throw in a timer. The ping goes first: a
    // stopped program hears nothing.
    stuck().then((yes) => {
      if (!yes) return;
      log.warn("Jorn: the Elm runtime every session shares is stuck after that throw, so the process has to stop");
      setImmediate(() => {
        throw error;
      });
    });
    stop();
    if (!started) {
      failed = true;
      failure = error;
      return;
    }
    log.warn(`Jorn: the program threw, so its session stopped: ${messageOf(error)}`);
    try {
      onCrash?.(error);
    } catch (more) {
      log.warn(`Jorn: onCrash threw: ${messageOf(more)}`);
    }
  }

  // Whether the Elm runtime has stopped running: it answers a ping if it
  // runs. A port hands over its next command once its last batch's timer has
  // fired, which is before these.
  function stuck(): Promise<boolean> {
    let answered = false;
    const listen = (message: FromProgram) => {
      if ("pong" in message) answered = true;
    };
    out!.subscribe(listen);
    try {
      into!.send({ ping: true } satisfies ToProgram);
    } catch {
      // One that throws at a ping isn't running.
    }
    const after = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms).unref?.());
    return after(100)
      .then(() => answered || after(2000))
      .then(() => {
        out!.unsubscribe(listen);
        return !answered;
      });
  }

  function stop() {
    running = false;
    if (frame) clearTimeout(frame);
    out!.unsubscribe(fromProgram);
    try {
      into!.send({ shutdown: true } satisfies ToProgram);
    } catch {
      // It threw already, so it has nothing left running.
    }
    for (const resolve of resuming.splice(0)) resolve({ messages: [], remounted: false });
    for (const resolve of saving.splice(0)) resolve(undefined);
    settle(false);
  }
  let frame: ReturnType<typeof setTimeout> | null = null;
  let lastFrame = -Infinity;
  const resuming: ((resumed: Resumed) => void)[] = []; // Waiting for the program's answer, in order.
  const saving: ((snapshot: Snapshot | undefined) => void)[] = []; // The same, for snapshots.
  let settle: (yes: boolean) => void = () => {};
  const restored = new Promise<boolean>((resolve) => {
    settle = (yes) => {
      settle = () => {};
      resolve(yes);
    };
  });
  if (restore === undefined) settle(false);
  let lastSeq = 0; // The newest message whose server effects have run.
  let lastCall = 0; // The newest call seen, since the program sends calls the page skipped again.
  // The calls the page was sent and hasn't answered, oldest first. Only these
  // take an answer from the page, so it can't answer for a server effect.
  const asked = new Set<number>();

  function ask(id: number) {
    asked.delete(id);
    asked.add(id);
    if (asked.size > ASKED) asked.delete(asked.values().next().value as number);
  }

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
  // applies, numbered by the program, goes over the wire, and word of which
  // field events the program has handled. This runs inside
  // the Elm runtime, which every session of the program shares, and a throw
  // there would stop them all, so nothing gets out.
  function fromProgram(message: FromProgram) {
    if (!running) return;
    try {
      if ("frame" in message) requestFrame();
      if ("error" in message && message.error) log.warn(`Jorn: ${clip(message.error)}`);
      if ("snapshot" in message) saving.shift()?.(message.snapshot ?? undefined);
      if ("restored" in message) settle(message.restored === true);
      if ("resumed" in message) {
        const { messages, remounted } = message.resumed;
        // A remount is new: the whole view, and the calls again.
        if (remounted) for (const each of messages) kept(JSON.stringify(each));
        resuming.shift()?.({ messages: messages.map(serverSide), remounted });
      }
      if ("seq" in message && Number.isInteger(message.seq)) {
        const page = serverSide(message as ToPage);
        const json = JSON.stringify(page);
        kept(json);
        send(page, json);
      }
      // Not kept: a later one says the same and more.
      if ("handled" in message && Number.isInteger(message.handled)) send({ handled: message.handled }, JSON.stringify({ handled: message.handled }));
    } catch (error) {
      crash(error);
    }
  }

  // The sizes of the messages the program keeps to replay, oldest first. If
  // together they come to more than `maxReplayBytes`, the program lets the
  // oldest go: a page that missed that much gets the whole view instead.
  const sizes: number[] = [];
  let keptBytes = 0;
  function kept(json: string) {
    if (replay <= 0) return;
    const size = Buffer.byteLength(json);
    sizes.push(size);
    keptBytes += size;
    while (sizes.length > replay) keptBytes -= sizes.shift()!;
    if (keptBytes <= maxReplayBytes) return;
    while (sizes.length && keptBytes > maxReplayBytes) keptBytes -= sizes.shift()!;
    tell({ keep: sizes.length });
    tell({ keep: replay });
  }

  // Calls and client effects that name one of `effects` run here, the first
  // time the program sends them, and don't go to the page. A message the
  // page is sent again, or a call the program sends again after a remount,
  // doesn't run them again.
  function serverSide<M extends ToPage>(message: M): M {
    if (!("instructions" in message) || !message.instructions?.length) return message;
    const fresh = message.seq > lastSeq;
    if (fresh) lastSeq = message.seq;
    const kept: Instruction[] = [];
    for (const instruction of message.instructions) {
      if (instruction.effect !== "call" && instruction.effect !== "client") kept.push(instruction);
      else if (!Object.hasOwn(effects, instruction.name)) {
        if (instruction.effect === "call") {
          lastCall = Math.max(lastCall, instruction.id);
          ask(instruction.id);
        }
        kept.push(instruction);
      } else if (instruction.effect === "client") {
        if (fresh) run(instruction.name, instruction.payload).catch((error) => log.warn(`Jorn: the server effect ${instruction.name} failed: ${messageOf(error)}`));
      } else if (fresh && instruction.id > lastCall) {
        lastCall = instruction.id;
        const { id, name } = instruction;
        run(name, instruction.payload).then(
          (value) => running && tell(answerOf(returned(id, name, value))),
          (error) => running && tell({ call: id, error: messageOf(error) }),
        );
      }
    }
    return kept.length === message.instructions.length ? message : { ...message, instructions: kept };
  }

  function run(name: string, payload: unknown): Promise<unknown> {
    return new Promise((resolve) => resolve(effects[name](payload, { flags })));
  }
  out.subscribe(fromProgram);
  if (replay > 0) tell({ keep: replay });
  if (restore !== undefined) {
    // The program goes back to where the page was, and hears where it is now.
    tell(typeof url === "string" ? { restore, url } : { restore });
  } else {
    tell({ fresh: true });
    // An app with URL routing starts once it knows where the page is.
    if (typeof url === "string") tell({ url });
  }
  started = true;
  if (failed) throw failure;

  return {
    /**
     * The program's other ports, by name: `send` into the ones it subscribes
     * to, and `subscribe` to the ones it sends on. Elm leaves out ports the
     * program never uses. A throw in the program stops this session, and a
     * throw in a subscriber is logged, so neither reaches other sessions.
     */
    ports: guardPorts(otherPorts(app.ports ?? {}, toJorn, fromJorn), crash, log),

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
        tell({
          event,
          ...(Number.isInteger(message.seen) ? { seen: message.seen as number } : {}),
          ...(Number.isInteger(message.field) ? { field: message.field as number } : {}),
        });
      } else if (message.painted === true) tell({ painted: true });
      else if (message.remount === true) tell(Number.isInteger(message.seen) ? { remount: true, seen: message.seen as number } : { remount: true });
      else if (typeof message.url === "string") tell({ url: message.url });
      else if (typeof message.link === "string") tell({ link: message.link });
      else if (Number.isInteger(message.call)) {
        if (asked.delete(message.call as number)) tell(answerOf(message));
      }
      else if (named(message.context, "key")) tell({ context: { key: message.context.key, value: message.context.value ?? null } });
      else if (named(message.attribute, "name") && (typeof message.attribute.value === "string" || message.attribute.value === null)) {
        tell({ attribute: { name: message.attribute.name, value: message.attribute.value as string | null } });
      } else if (named(message.property, "name")) tell({ property: { name: message.property.name, value: message.property.value ?? null } });
    },

    connected(yes) {
      if (running) tell({ lifecycle: yes ? "connect" : "disconnect" });
    },

    /**
     * A `Jorn.resumable` program's model, as its `encode` writes it, and the
     * address it's at, to start it again from with `restore`. Undefined for
     * a program that isn't resumable, or has stopped.
     */
    snapshot() {
      if (!running) return Promise.resolve(undefined);
      return new Promise((resolve) => {
        saving.push(resolve);
        tell({ snapshot: true });
      });
    },

    restored,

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
      if (running) stop();
    },
  };
}

// An object with a string under `field`, like `{ "key": "theme", ... }`.
function named<F extends string>(value: unknown, field: F): value is Record<F, string> & Record<string, unknown> {
  return typeof value === "object" && value !== null && typeof (value as Record<string, unknown>)[field] === "string";
}

// What a server effect gave back, as JSON, as a page would send it.
function returned(call: number, name: string, value: unknown): Record<string, unknown> {
  try {
    const json = JSON.stringify(value);
    return { call, value: json === undefined ? null : JSON.parse(json) };
  } catch (error) {
    return { call, error: `what ${name} gave back can't be sent as JSON: ${messageOf(error)}` };
  }
}

// What a log line quotes, which the page may have sent, cut to a length
// that can't fill the log.
function clip(text: string, length = 1000): string {
  return text.length > length ? `${text.slice(0, length)}… (${text.length - length} more characters)` : text;
}

// An error's message, or whatever was thrown, as text.
function messageOf(error: unknown): string {
  if (typeof error === "string") return error;
  if (error instanceof Error) return error.message;
  try {
    return JSON.stringify(error) ?? String(error);
  } catch {
    return String(error);
  }
}

// An answer to a call, with only what an answer can hold.
function answerOf(message: Record<string, unknown>): Answer {
  const call = message.call as number;
  if (message.missing === true) return { call, missing: true };
  if (typeof message.error === "string") return { call, error: message.error };
  return { call, value: message.value ?? null };
}

/**
 * Where `attach` keeps sessions' snapshots while the server restarts, by
 * session id. A `Map` will do within one process, and `fileSnapshots` keeps
 * them in a folder. Each method can return a promise.
 */
export type SnapshotStore = {
  get(id: string): string | null | undefined | Promise<string | null | undefined>;
  set(id: string, snapshot: string): unknown;
  delete(id: string): unknown;
};

/**
 * A `SnapshotStore` that keeps each snapshot as a file in `folder`, made when
 * it's first needed. A file is written whole or not at all, and only the
 * server's user can read it.
 */
export function fileSnapshots(folder: string): SnapshotStore {
  const file = (id: string) => {
    if (!SESSION_ID.test(id)) throw new Error(`Jorn: ${JSON.stringify(clip(id, 100))} isn't a session id`);
    return joinPath(folder, `${id}.json`);
  };
  return {
    async get(id) {
      try {
        return await readFile(file(id), "utf8");
      } catch (error) {
        if ((error as NodeJS.ErrnoException).code === "ENOENT") return undefined;
        throw error;
      }
    },
    async set(id, snapshot) {
      await mkdir(folder, { recursive: true, mode: 0o700 });
      const temporary = `${file(id)}.${randomUUID()}.tmp`;
      await writeFile(temporary, snapshot, { mode: 0o600 });
      await rename(temporary, file(id));
    },
    async delete(id) {
      await rm(file(id), { force: true });
    },
  };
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
  effects?: Record<string, ServerEffect>;
  heartbeat?: number;
  linger?: number;
  replay?: number;
  maxReplayBytes?: number;
  poll?: number;
  transports?: Transport[];
  maxSessions?: number;
  maxMessagesPerSecond?: number;
  maxPayload?: number;
  maxBuffered?: number;
  snapshots?: SnapshotStore;
  log?: Log;
};

// A page's connection as its session sees it: a websocket, or a series of
// HTTP requests for server-sent events or polling. And what the runtime
// notes about it.
type Link = {
  /** Whether a message can be sent. One over HTTP waits for the page's next request. */
  readonly open: boolean;
  send(text: string): void;
  /** Turn the page away, or let it go, with a websocket close code it understands. */
  close(code: number, reason: string): void;
  /** Drop it without a word. */
  terminate(): void;
  reason?: string; // Why it closed, for the log.
  refused?: boolean; // Turned away on purpose, so there's nothing to wait for.
  /** Whether the page may send another message, by `maxMessagesPerSecond`. */
  allow(): boolean;
  /** How many `painted` messages the server asked for and hasn't had yet. */
  paints: number;
};

// A page's websocket, and whether it answered the last ping.
type PageSocket = WebSocket & { missedPing?: boolean; link?: Link };

/**
 * Serve `program` to pages that connect to `path` on `server`, one session
 * per page.
 *
 * `flags` decides what each session's `init` gets. It's given the HTTP
 * request that opened the connection and whatever flags the page passed to
 * `stream`, and can return a promise. The page's flags are untrusted input:
 * anyone can send anything. Without `flags`, `init` gets none.
 *
 * Browsers attach cookies to websockets from any site, so only pages from the
 * server's own origin may connect, unless `origins` lists others. Clients that
 * aren't browsers send no origin and are let in. For more, `authorize` gets
 * the request and the page's `csrfToken` before anything starts, and turns the
 * page away if it returns false.
 *
 * Pages connect with a websocket, or, where a host or proxy doesn't allow
 * those, with server-sent events or long polling, as `stream`'s `transport`
 * says. Those are HTTP requests to `path` with a `jorn` parameter, which
 * `attach` answers before the server's own request handlers see them, so
 * attach it once they're in place, as `createServer(handler)` does. A poll
 * waits up to `poll` milliseconds for something to send. Browsers open only
 * six HTTP/1.1 connections to a server, and an event stream or a waiting poll
 * holds one, so serve them over HTTP/2 if people open many pages at once.
 *
 * `transports` lists the ways pages may connect, all three by default. A
 * page that asks for another is turned away.
 *
 * A page whose connection drops keeps its session for `linger` milliseconds.
 * If it comes back in time, it gets the messages it missed, or the whole view
 * when it missed more than the last `replay` messages, or more than
 * `maxReplayBytes` of them. A page that closes on purpose ends its session
 * straight away.
 *
 * Every session runs on one thread, and a page sending nonstop would slow
 * every other one, so `attach` closes a page that sends more than
 * `maxMessagesPerSecond` messages a second: 1,000 unless you set it, with
 * bursts of up to twice that. The `painted` messages the server asks for
 * don't count, and `Infinity` turns the limit off. The other limits are off
 * unless you set them: `maxSessions` running at once, counting ones waiting
 * for their page, `maxPayload` bytes in a message from a page, and
 * `maxBuffered` bytes waiting to go to a page that isn't reading them. A page
 * past `maxBuffered` is taken for gone, and gets what it missed when it
 * reconnects. A server open to anyone should set them, or limit pages in a
 * proxy in front of it. server/README.md has what sessions and events cost,
 * to set them by.
 *
 * `onSession` is how server code reaches the sessions. It's called as each
 * session starts, with the program's ports other than `toJorn` and
 * `fromJorn`, the flags its `init` got, and the request that opened the
 * connection. It can return a function, which is called when the session
 * ends. If it throws, the session doesn't start.
 *
 * `effects` is server code the program calls by name with `Effect.call` or
 * `Effect.client`, like a database query: each gets the payload, the
 * session's flags and the request that opened the connection, and what it
 * gives back goes to `update`. Names it doesn't have go to the page, as
 * before.
 *
 * With `snapshots`, sessions of a `Jorn.resumable` program outlive the
 * server. `close` saves each one's model there before it ends them, and a
 * page that comes back to the next server, maybe running a newer version,
 * picks up its session from its snapshot, which is then deleted. Call
 * `close` when the server is told to stop, as on SIGTERM, and use a store
 * that outlives the process, like `fileSnapshots` or a database. A snapshot
 * whose page never comes back stays until the store lets it go, so give the
 * store an expiry if it has one. Snapshots hold what's in the model, so keep
 * them as private as the model is.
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
    effects = {},
    heartbeat = 30_000,
    linger = 30_000,
    replay = 256,
    maxReplayBytes = 1 << 20,
    poll = 25_000,
    transports = ["websocket", "sse", "polling"],
    maxSessions = Infinity,
    maxMessagesPerSecond = 1_000,
    maxPayload = Infinity,
    maxBuffered = Infinity,
    snapshots,
    log = console,
  }: AttachOptions,
): { readonly sessions: number; close: () => Promise<void> } {
  if (!program || typeof program.init !== "function") {
    throw new TypeError("Jorn: attach needs a compiled program, like Elm.Main");
  }
  // ws takes 0 for no limit.
  const sockets = new WebSocketServer({ noServer: true, maxPayload: Number.isFinite(maxPayload) ? maxPayload : 0 });
  const allowed = new Set(origins);
  const live = new Map<string, Live>(); // session id -> Live, connected or waiting for its page
  const links = new Map<string, HttpLink>(); // link id -> a page's connection over HTTP
  const info = (line: string) => log.info?.(line);
  let counter = 0;
  let stopped = false;
  let closing = false; // Saving sessions, so what pages send now would be lost.
  let closed: Promise<void> | undefined; // What `close` gives, however often it's called.

  // A saved session, for a page coming back after a restart. A store that
  // fails, or holds something Jorn didn't write, means starting over.
  async function recall(id: string): Promise<Snapshot | undefined> {
    if (!snapshots || !SESSION_ID.test(id)) return undefined;
    try {
      const text = await snapshots.get(id);
      if (typeof text !== "string") return undefined;
      const saved = JSON.parse(text);
      if (saved?.jorn === 1 && typeof saved.snapshot?.url === "string" && "model" in saved.snapshot) {
        return { model: saved.snapshot.model, url: saved.snapshot.url };
      }
      log.warn("Jorn: a saved session isn't one Jorn wrote, so its page starts over");
    } catch (error) {
      log.warn(`Jorn: couldn't read a saved session, so its page starts over: ${messageOf(error)}`);
    }
    return undefined;
  }

  async function forget(id: string) {
    try {
      await snapshots?.delete(id);
    } catch (error) {
      log.warn(`Jorn: couldn't delete a saved session: ${messageOf(error)}`);
    }
  }

  // Each resumable session's model, under the id its page comes back with.
  async function save() {
    let count = 0;
    await Promise.all(
      [...live.values()].map(async (current) => {
        try {
          const snapshot = await within(SAVE_MS, current.program?.snapshot());
          if (!snapshot) return;
          await snapshots!.set(current.id, JSON.stringify({ jorn: 1, saved: Date.now(), snapshot }));
          count++;
        } catch (error) {
          log.warn(`Jorn: couldn't save ${current.name}: ${messageOf(error)}`);
        }
      }),
    );
    if (count) info(`Jorn: saved ${count} session${count === 1 ? "" : "s"} for their pages to pick up after the restart`);
  }

  // A browser says where a page is from. Only this server's pages, and the
  // ones `origins` lists, get in.
  function foreign(request: IncomingMessage) {
    const origin = request.headers.origin;
    if (origin === undefined || allowed.has(origin) || sameOrigin(origin, request)) return false;
    log.warn(`Jorn: refused a connection from ${clip(origin)}`);
    return true;
  }

  function upgrade(request: IncomingMessage, socket: Duplex, head: Buffer) {
    if (stopped || new URL(request.url ?? "/", "http://localhost").pathname !== path) return; // Someone else's.
    if (!transports.includes("websocket")) {
      socket.end("HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n");
      return;
    }
    if (foreign(request)) {
      socket.end("HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n");
      return;
    }
    sockets.handleUpgrade(request, socket, head, (ws) => sockets.emit("connection", ws, request));
  }
  server.on("upgrade", upgrade);

  // Server-sent events and polling come as requests to `path` with a `jorn`
  // parameter. Everything else goes to the server's own handlers, as before.
  const handlers = server.listeners("request") as ((request: IncomingMessage, response: ServerResponse) => void)[];
  server.removeAllListeners("request");
  server.on("request", (request: IncomingMessage, response: ServerResponse) => {
    const url = new URL(request.url ?? "/", "http://localhost");
    if (!stopped && url.pathname === path && url.searchParams.has("jorn")) {
      overHttp(request, response, url).catch((error) => {
        log.error(`Jorn: ${(error as Error)?.message ?? error}`);
        answer(response, 500, { error: "Something went wrong" });
      });
      return;
    }
    for (const handler of handlers) handler.call(server, request, response);
  });

  // Dead connections don't always say so. Browsers answer pings on their
  // own, so a socket that missed one is gone. Proxies close connections
  // that go quiet, so event streams get a comment now and then.
  const pulse = setInterval(() => {
    for (const socket of sockets.clients as Set<PageSocket>) {
      if (socket.missedPing) {
        if (socket.link) socket.link.reason = "it stopped answering";
        socket.terminate();
      } else {
        socket.missedPing = true;
        socket.ping();
      }
    }
    for (const link of links.values()) link.keepAlive();
  }, heartbeat);
  pulse.unref?.();

  // A token bucket for one page's messages: bursts of up to twice the rate
  // are fine.
  function limiter(): () => boolean {
    if (!Number.isFinite(maxMessagesPerSecond)) return () => true;
    let tokens = 2 * maxMessagesPerSecond;
    let last = performance.now();
    return () => {
      const now = performance.now();
      tokens = Math.min(2 * maxMessagesPerSecond, tokens + ((now - last) * maxMessagesPerSecond) / 1000);
      last = now;
      if (tokens < 1) return false;
      tokens -= 1;
      return true;
    };
  }

  // Whether a page that sent this message is over its limit, and so turned
  // away. A `painted` the server asked for is free, since the server sets
  // their pace, and everything else counts.
  function tooFast(link: Link, name: string | undefined, message: Record<string, unknown> | null) {
    if (message?.painted === true && link.paints > 0) {
      link.paints--;
      return false;
    }
    if (link.allow()) return false;
    log.warn(`Jorn: ${name ?? "a page"} sent more than ${maxMessagesPerSecond} messages a second`);
    refuse(link, 1008, "Too many messages");
    return true;
  }

  // Turned away on purpose, so there's nothing to wait for.
  function refuse(link: Link, code: number, reason: string) {
    link.reason = reason;
    link.refused = true;
    link.close(code, reason);
  }

  // One running program and the page it's drawing, if any. Its id is the
  // page's key to it when it reconnects, so it's random and never logged.
  class Live {
    id = randomUUID();
    name = `session ${++counter}`;
    socket: Link | null;
    joining: Link | null = null; // A page that's back, waiting for what it missed.
    expiry: ReturnType<typeof setTimeout> | undefined = undefined;
    program: Session | null = null;
    ended: (() => void) | null = null; // What onSession asked to have called at the end.
    url: string | undefined = undefined; // Where the page last said it was.

    constructor(socket: Link) {
      this.socket = socket;
      live.set(this.id, this);
    }

    // While the page is away, the program keeps what it sends, to replay.
    send(message: ToPage, json = JSON.stringify(message)) {
      if (!this.socket?.open) return;
      if ("painted" in message && message.painted) this.socket.paints++;
      this.socket.send(json);
    }

    async resume(socket: Link, seen: unknown, url: unknown) {
      for (const old of [this.socket, this.joining]) {
        if (old && old !== socket) {
          // The page reconnected before its old connection noticed it was dead.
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

    // The page's connection closed. Wait for it to come back, unless it said goodbye.
    detach(socket: Link, code: number) {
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

    // Its program threw. The page gets a new session when it reconnects.
    crashed() {
      const page = this.socket ?? this.joining;
      this.end("its program threw");
      if (page) refuse(page, 1011, "The session stopped");
    }

    end(reason: string) {
      clearTimeout(this.expiry);
      this.socket = null; // So its connection closing later doesn't wait for a page.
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

  // The page's first message says which protocol it speaks, carries its
  // flags, and names its session if it's coming back to one. Gives the
  // session, or null if the page was turned away.
  async function join(link: Link, request: IncomingMessage, join: Record<string, unknown> | undefined): Promise<Live | null> {
    if (join?.protocol !== PROTOCOL) {
      refuse(link, 1002, `Expected a join for protocol ${PROTOCOL}`);
      return null;
    }
    try {
      const csrfToken = typeof join.csrfToken === "string" ? join.csrfToken : undefined;
      if (authorize && !(await authorize({ request, csrfToken }))) {
        refuse(link, 1008, "Not allowed");
        return null;
      }
      // A server that started closing meanwhile would end, unsaved, any
      // session it started now, so the page goes on to the next server.
      if (!link.open || stopped) return null;

      const known = typeof join.session === "string" ? live.get(join.session) : undefined;
      if (known) {
        known.resume(link, join.seen, join.url);
        return known;
      }
      if (live.size >= maxSessions) {
        log.warn(`Jorn: turned a page away, ${maxSessions} sessions is the most allowed`);
        refuse(link, 1013, "Too many sessions");
        return null;
      }

      // A page from before a restart picks up the model its session had.
      const old = typeof join.session === "string" ? join.session : undefined;
      const saved = old === undefined ? undefined : await recall(old);
      if (!link.open || stopped) return null;
      const value = flags ? await flags({ request, page: join.flags }) : undefined;
      if (!link.open || stopped) return null;
      // A page coming back to a session that's gone gets a new one, and a
      // fresh mount replaces whatever it was showing.
      const started = new Live(link);
      started.send({ session: started.id });
      if (typeof join.url === "string") started.url = join.url;
      try {
        // Server effects also get the request that opened the connection.
        const own = Object.fromEntries(
          Object.entries(effects).map(([name, effect]): [string, ServerEffect] => [name, (payload, context) => effect(payload, { ...context, request })]),
        );
        started.program = session(program, {
          flags: value,
          url: started.url,
          restore: saved,
          ports,
          replay,
          effects: own,
          log,
          maxReplayBytes,
          send: (out, json) => started.send(out, json),
          onCrash: () => started.crashed(),
        });
        const ended = onSession?.({ ports: started.program.ports, flags: value, request });
        if (typeof ended === "function") started.ended = ended;
        started.program.connected(true);
      } catch (error) {
        started.program?.close();
        live.delete(started.id);
        throw error;
      }
      if (saved && old !== undefined) {
        forget(old);
        started.program.restored.then((yes) =>
          info(`Jorn: ${started.name} ${yes ? "picked up a session saved before a restart" : "started over, in place of a saved session it couldn't pick up"}`),
        );
      } else {
        info(`Jorn: ${started.name} started${join.session ? ", in place of one that had ended" : ""}`);
      }
      return started;
    } catch (error) {
      log.error(`Jorn: couldn't start a session: ${(error as Error)?.message ?? error}`);
      refuse(link, 1011, "The session couldn't start");
      return null;
    }
  }

  // What a page sends once it's joined.
  function handle(current: Live | null, link: Link, message: Record<string, unknown> | null) {
    if (closing) return;
    if (message?.ping === true) link.send(JSON.stringify({ pong: true } satisfies ToPage));
    else if (typeof message?.url === "string") current?.address(message.url);
    else current?.program?.receive(message);
  }

  // ---- Websockets ----

  sockets.on("connection", (socket: PageSocket, request: IncomingMessage) => {
    const link: Link = {
      get open() {
        return socket.readyState === socket.OPEN;
      },
      send: (text) => {
        socket.send(text);
        // A page that doesn't read what it's sent would have the server
        // hold it all.
        if (socket.bufferedAmount > maxBuffered) {
          link.reason = "it stopped reading";
          socket.terminate();
        }
      },
      close: (code, reason) => socket.close(code, reason),
      terminate: () => socket.terminate(),
      allow: limiter(),
      paints: 0,
    };
    socket.link = link;
    let current: Live | null = null;
    let joining: Promise<Live | null> | null = null;

    socket.on("pong", () => (socket.missedPing = false));

    socket.on("message", async (data: Buffer | ArrayBuffer | Buffer[], isBinary: boolean) => {
      socket.missedPing = false;
      // A socket that's closing still hands over what was on its way.
      if (link.refused) return;
      let message: Record<string, unknown> | null;
      try {
        message = JSON.parse(isBinary ? Buffer.concat(toBuffers(data)).toString() : data.toString());
      } catch {
        refuse(link, 1007, "Messages must be JSON");
        return;
      }
      if (tooFast(link, current?.name, message)) return;
      if (joining) {
        // What the page sends right after its join, even in the same packet,
        // waits for the join to be done, and is handled in order.
        handle(await joining, link, message);
        return;
      }
      joining = join(link, request, message?.join as Record<string, unknown> | undefined);
      current = await joining;
      // It closed while it joined.
      if (current && !link.open) current.detach(link, 1006);
    });

    socket.on("close", (code: number) => current?.detach(link, code));
    socket.on("error", (error: Error) => log.warn(`Jorn: ${error.message}`));
  });

  // ---- Server-sent events and polling ----
  //
  // The page joins with a POST of what would be its first websocket message,
  // and gets a link: a random name for this connection. Messages to the page
  // go down an event stream, or wait for its next poll, and its own come up
  // in POSTs. A link is gone when its event stream closes or the page stops
  // polling. One that's turned away tells the page why, with a websocket
  // close code, as `{"closed": {"code": 1008, "reason": "..."}}`. PROTOCOL.md
  // has the requests.

  class HttpLink implements Link {
    id = randomUUID();
    reason?: string;
    refused?: boolean;
    closed = false;
    ending: { code: number; reason: string } | null = null;
    live: Live | null = null;
    allow = limiter();
    paints = 0;
    queue: string[] = [];
    queued = 0; // The length of what's in the queue.
    events: ServerResponse | null = null;
    waiting: ServerResponse | null = null; // A poll, held until there's something to send.
    // An HTTP client can send a request again when its connection dies before
    // the answer comes, so the page numbers its sends, and counts the poll
    // answers that held messages.
    received = 0; // The number of the last send taken.
    answered = 0; // Poll answers sent with messages in them.
    held: ReturnType<typeof setTimeout> | undefined = undefined;
    gone: ReturnType<typeof setTimeout> | undefined = undefined;
    readonly kind: "sse" | "polling";

    constructor(kind: "sse" | "polling") {
      this.kind = kind;
      links.set(this.id, this);
      this.expect();
    }

    get open() {
      return !this.closed;
    }

    send(text: string) {
      if (this.closed) return;
      if (this.events) {
        this.events.write(`data: ${text}\n\n`);
        if (this.events.writableLength > maxBuffered) this.overflow();
      } else {
        this.queue.push(text);
        this.queued += text.length;
        this.flush();
        if (this.queued > maxBuffered) this.overflow();
      }
    }

    // A page that doesn't read what it's sent would have the server hold it
    // all, so it's taken for gone, and what's waiting goes.
    overflow() {
      const { events, waiting } = this;
      this.events = null;
      this.waiting = null;
      events?.destroy();
      waiting?.destroy();
      this.drop("it stopped reading");
    }

    // Answer a held poll with what's waiting.
    flush() {
      const response = this.waiting;
      if (!response || this.queue.length === 0) return;
      this.waiting = null;
      clearTimeout(this.held);
      answer(response, 200, `[${this.queue.splice(0).join(",")}]`);
      this.answered++;
      this.queued = 0;
      if (this.closed) this.forget();
      else this.expect();
    }

    // The page asks again as soon as it has an answer. One that doesn't is
    // gone, as a socket that stops answering pings is.
    expect() {
      clearTimeout(this.gone);
      this.gone = setTimeout(() => this.drop("it stopped asking"), heartbeat);
      this.gone.unref?.();
    }

    stream(response: ServerResponse) {
      if (this.kind !== "sse" || this.events) return answer(response, 409, { error: "Not an event stream" });
      clearTimeout(this.gone);
      response.writeHead(200, { "content-type": "text/event-stream", "cache-control": "no-store", "x-accel-buffering": "no" });
      response.write(": open\n\n");
      for (const text of this.queue.splice(0)) response.write(`data: ${text}\n\n`);
      this.queued = 0;
      if (this.closed) {
        // Turned away before its stream opened: it gets the reason, and that's all.
        response.end();
        this.forget();
        return;
      }
      this.events = response;
      response.on("close", () => {
        if (this.events !== response) return;
        this.events = null;
        this.drop("its event stream closed");
      });
    }

    poll(response: ServerResponse, got: number | null) {
      if (this.kind !== "polling") return answer(response, 409, { error: "Not polling" });
      if (this.closed && this.queue.length === 0) return answer(response, 410, { gone: true });
      // The page didn't get an answer that held messages. It comes back, and
      // the session sends it what it missed.
      if (got !== null && got !== this.answered) {
        answer(response, 200, [{ closed: { code: 1006, reason: "" } }]);
        this.drop("an answer to a poll went missing");
        return;
      }
      clearTimeout(this.gone);
      if (this.waiting) answer(this.waiting, 200, "[]"); // One poll at a time: the older one gives way.
      clearTimeout(this.held);
      this.waiting = response;
      response.on("close", () => {
        if (this.waiting !== response) return;
        this.waiting = null;
        clearTimeout(this.held);
        if (!this.closed) this.expect();
      });
      if (this.queue.length) {
        this.flush();
        return;
      }
      this.held = setTimeout(() => {
        if (this.waiting !== response) return;
        this.waiting = null;
        answer(response, 200, "[]");
        this.expect();
      }, poll);
    }

    keepAlive() {
      this.events?.write(": ping\n\n");
    }

    close(code: number, reason: string) {
      if (this.closed) return;
      this.send(JSON.stringify({ closed: { code, reason } }));
      this.closed = true;
      this.ending = { code, reason };
      if (this.events) {
        const events = this.events;
        this.events = null;
        events.end();
        this.forget();
      }
      // A poll takes the news with it. Without one, the next poll does.
    }

    terminate() {
      this.closed = true;
      this.queue = [];
      this.queued = 0;
      const { events, waiting } = this;
      this.events = null;
      this.waiting = null;
      events?.end();
      // As a socket that's cut, without the console error a 410 would cause.
      if (waiting) answer(waiting, 200, [{ closed: { code: 1006, reason: "" } }]);
      this.forget();
    }

    // Its page's connection is gone, without a goodbye.
    drop(reason: string) {
      if (this.closed) {
        this.forget();
        return;
      }
      this.reason ??= reason;
      this.terminate();
      this.live?.detach(this, 1006);
    }

    forget() {
      clearTimeout(this.held);
      clearTimeout(this.gone);
      links.delete(this.id);
    }
  }

  async function overHttp(request: IncomingMessage, response: ServerResponse, url: URL) {
    if (foreign(request)) return answer(response, 403, { error: "Not allowed" });
    // A page on another site that `origins` lets in can read the answers.
    const origin = request.headers.origin;
    // Their requests carry cookies, as websockets do.
    if (origin !== undefined && allowed.has(origin)) {
      response.setHeader("access-control-allow-origin", origin);
      response.setHeader("access-control-allow-credentials", "true");
      response.setHeader("vary", "origin");
    }
    const kind = url.searchParams.get("jorn");
    const link = links.get(url.searchParams.get("link") ?? "");

    if (kind === "join" && request.method === "POST") {
      const transport = url.searchParams.get("transport");
      if (transport !== "sse" && transport !== "polling") {
        return answer(response, 400, { closed: { code: 1002, reason: "Expected a transport, sse or polling" } });
      }
      if (!transports.includes(transport)) {
        return answer(response, 400, { closed: { code: 1002, reason: `This server doesn't take ${transport}` } });
      }
      const body = await readBody(request, maxPayload);
      if (body === null) return tooBig(response);
      let message: Record<string, unknown> | null = null;
      try {
        message = JSON.parse(body);
      } catch {
        // Not JSON, so not a join, and join says so.
      }
      const fresh = new HttpLink(transport);
      const current = await join(fresh, request, message?.join as Record<string, unknown> | undefined);
      if (!current || !fresh.open) {
        // Turned away, or replaced while it joined by another of the page's connections.
        const { code, reason } = fresh.ending ?? { code: 1006, reason: "The connection closed" };
        fresh.terminate();
        current?.detach(fresh, 1006);
        return answer(response, STATUS[code] ?? 410, { closed: { code, reason } });
      }
      fresh.live = current;
      return answer(response, 200, { link: fresh.id });
    }
    if (!link) return answer(response, 410, { gone: true });
    if (kind === "events" && request.method === "GET") return link.stream(response);
    if (kind === "poll" && request.method === "GET") return link.poll(response, counted(url, "got"));
    if (kind === "send" && request.method === "POST") {
      // One it already took, sent again.
      const number = counted(url, "n");
      if (number !== null) {
        if (number <= link.received) return answer(response, 204, null);
        link.received = number;
      }
      const body = await readBody(request, maxPayload);
      if (body === null) {
        refuse(link, 1009, "Message too big");
        link.live?.detach(link, 1009);
        return tooBig(response);
      }
      let messages: unknown = null;
      try {
        messages = JSON.parse(body);
      } catch {
        // Handled below.
      }
      let left = false;
      if (!Array.isArray(messages)) refuse(link, 1007, "Messages must be JSON");
      else {
        for (const message of messages as (Record<string, unknown> | null)[]) {
          if (link.closed || tooFast(link, link.live?.name, message)) break;
          if (message?.bye === true) {
            // It closed on purpose.
            left = true;
            link.terminate();
            link.live?.detach(link, 1000);
            break;
          }
          handle(link.live, link, message);
        }
      }
      if (link.refused) link.live?.detach(link, 1008);
      return link.closed && !left ? answer(response, 410, { gone: true }) : answer(response, 204, null);
    }
    answer(response, 400, { error: "Unknown request" });
  }

  return {
    /** How many sessions are running, counting ones waiting for their page to come back. */
    get sessions() {
      return live.size;
    },

    /**
     * Stop accepting pages, and end every session. With `snapshots`, save
     * each resumable session's model first, for its page to pick up from the
     * next server.
     */
    close() {
      closed ??= (async () => {
        stopped = true;
        server.off("upgrade", upgrade);
        clearInterval(pulse);
        if (snapshots) {
          closing = true;
          await save();
        }
        for (const current of [...live.values()]) current.end("the server is closing");
        for (const link of [...links.values()]) link.terminate();
        for (const socket of sockets.clients) socket.terminate();
        await new Promise<void>((resolve) => sockets.close(() => resolve()));
      })();
      return closed;
    },
  };
}

// What a promise gives, or undefined if it takes longer than `ms`.
function within<T>(ms: number, promise: Promise<T> | undefined): Promise<T | undefined> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<undefined>((resolve) => {
    timer = setTimeout(() => resolve(undefined), ms);
  });
  return Promise.race([promise ?? Promise.resolve(undefined), late]).finally(() => clearTimeout(timer));
}

// A count the page put in a request's address, or null without one.
function counted(url: URL, name: string): number | null {
  const value = url.searchParams.get(name);
  const number = value === null ? Number.NaN : Number(value);
  return Number.isSafeInteger(number) && number >= 0 ? number : null;
}

// The HTTP status for a join that's turned away, by its websocket close code.
const STATUS: Record<number, number> = { 1002: 400, 1007: 400, 1008: 403, 1009: 413, 1011: 500, 1013: 503 };

// Answer an HTTP request with JSON, unless the page already gave up on it.
function answer(response: ServerResponse, status: number, body: unknown) {
  if (response.headersSent || response.destroyed) return;
  if (body === null) {
    response.writeHead(status, { "cache-control": "no-store" }).end();
    return;
  }
  const text = typeof body === "string" ? body : JSON.stringify(body);
  response.writeHead(status, { "content-type": "application/json", "cache-control": "no-store" }).end(text);
}

// A request's body as text, or null if it's longer than `limit` bytes, or
// broke off.
function readBody(request: IncomingMessage, limit: number): Promise<string | null> {
  return new Promise((resolve) => {
    const chunks: Buffer[] = [];
    let size = 0;
    request.on("data", (chunk: Buffer) => {
      size += chunk.length;
      if (size > limit) resolve(null);
      else chunks.push(chunk);
    });
    request.on("end", () => resolve(size > limit ? null : Buffer.concat(chunks).toString("utf8")));
    request.on("error", () => resolve(null));
  });
}

// Turn away a body that's too big, and close the connection rather than
// read the rest of it.
function tooBig(response: ServerResponse) {
  response.setHeader("connection", "close");
  answer(response, 413, { closed: { code: 1009, reason: "Message too big" } });
}

// A program's ports apart from the two Jorn talks to it on.
function otherPorts(ports: Ports, toJorn: string, fromJorn: string): Ports {
  return Object.fromEntries(Object.entries(ports).filter(([name]) => name !== toJorn && name !== fromJorn));
}

// A session's ports for server code. What the program throws when it's sent
// something stops its session, and what a subscriber throws is logged:
// either one, thrown inside the Elm runtime, would stop every session.
function guardPorts(ports: Ports, crash: (error: unknown) => void, log: Pick<Console, "warn">): Ports {
  return Object.fromEntries(
    Object.entries(ports).map(([name, port]): [string, Port] => {
      const guarded: Partial<Port> = {};
      if (typeof port.send === "function") {
        guarded.send = (value) => {
          try {
            port.send(value);
          } catch (error) {
            crash(error);
          }
        };
      }
      if (typeof port.subscribe === "function") {
        type Callback = (value: unknown) => void;
        const wrapped = new Map<Callback, Callback>();
        guarded.subscribe = (callback) => {
          const given = callback as Callback;
          if (wrapped.has(given)) return;
          const safe = (value: unknown) => {
            try {
              given(value);
            } catch (error) {
              log.warn(`Jorn: a subscriber to the port ${name} threw: ${messageOf(error)}`);
            }
          };
          wrapped.set(given, safe);
          port.subscribe(safe);
        };
        guarded.unsubscribe = (callback) => {
          const safe = wrapped.get(callback as Callback);
          if (!safe) return;
          wrapped.delete(callback as Callback);
          port.unsubscribe(safe);
        };
      }
      return [name, guarded as Port];
    }),
  );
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
