// The worker threads `attach` runs sessions in, when it's given the compiled
// program's file. Each session lives on one worker for as long as it runs,
// and a new one goes to a new worker until there are `size` of them, then to
// the one with the fewest sessions. The pages' connections, `flags`,
// `onSession` and server effects stay on the main thread: worker.ts runs
// only the program.
//
// A worker that stops, because a throw left its Elm runtime stuck or a timer
// threw, or that's busy for longer than `maxUpdateTime`, takes only its own
// sessions with it. Their pages start over when they reconnect, and the next
// session starts a new worker.

import { availableParallelism, cpus } from "node:os";
import { extname } from "node:path";
import { fileURLToPath } from "node:url";
import { Worker } from "node:worker_threads";
import type { Port, Ports, Resumed } from "../client/jorn.ts";
import type { PortNames, ServerEffect, Session } from "./jorn.ts";

/** What `attach` sends a worker. */
export type ToWorker =
  | { start: number; flags: unknown; url?: string; ports: PortNames; replay: number; maxReplayBytes: number; effects: string[] }
  | { answer: number; json: string | undefined }
  | { answer: number; error: string }
  | { ping: number }
  | { session: number; receive: unknown }
  | { session: number; resume: number }
  | { session: number; connected: boolean }
  | { session: number; port: string; value: unknown }
  | { session: number; listen: string }
  | { session: number; close: true };

/** What a worker sends `attach`. */
export type FromWorker =
  | { started: number; ports: Record<string, { send: boolean; subscribe: boolean }> }
  | { failed: number; error: string }
  | { send: number; painted: boolean; json: string }
  | ({ resumed: number } & Resumed)
  | { crashed: number; error: string }
  | { port: number; name: string; value: unknown }
  | { effect: number; session: number; name: string; payload: unknown }
  | { log: string }
  | { pong: number };

/** What starting a session on a worker takes. */
export type Start = {
  flags: unknown;
  url?: string;
  ports: PortNames;
  replay: number;
  maxReplayBytes: number;
  effects: Record<string, ServerEffect>;
  /** A message for the page, as JSON, and whether it asks the page to say when it painted. */
  deliver: (json: string, painted: boolean) => void;
  onCrash: (error: unknown) => void;
};

// A session as the main thread sees it.
type Remote = {
  start: Start;
  started?: (session: Session) => void;
  failed?: (error: Error) => void;
  resuming: ((resumed: Resumed) => void)[];
  subscribers: Map<string, Set<(value: unknown) => void>>;
  closed: boolean;
};

type Slot = {
  worker: Worker;
  sessions: Map<number, Remote>;
  pinged: number | null; // When the last unanswered ping went.
  ready: boolean; // It has loaded the program and answered, so it's watched.
  gone: boolean;
};

const here = new URL(import.meta.url);
// worker.ts, or worker.js once it's compiled.
const workerFile = new URL(`./worker${extname(fileURLToPath(here))}`, here);

export function pool({
  file,
  module,
  size,
  maxUpdateTime,
  log,
}: {
  file: string;
  module: string;
  size: number;
  maxUpdateTime: number;
  log: Pick<Console, "warn" | "error">;
}) {
  const slots: Slot[] = [];
  let counter = 0;
  let pings = 0;
  let closed = false;

  // A worker busy for longer than `maxUpdateTime` doesn't answer its ping,
  // and is replaced.
  const watch = Number.isFinite(maxUpdateTime)
    ? setInterval(() => {
        const now = performance.now();
        for (const slot of slots) {
          if (!slot.ready) continue;
          if (slot.pinged === null) {
            slot.pinged = now;
            slot.worker.postMessage({ ping: ++pings } satisfies ToWorker);
          } else if (now - slot.pinged > maxUpdateTime) lost(slot, `was busy for more than ${maxUpdateTime} ms, so it was stopped`);
        }
      }, Math.max(5, maxUpdateTime / 4))
    : undefined;
  watch?.unref?.();

  function spawn(): Slot {
    const worker = new Worker(workerFile, { workerData: { file, module } });
    worker.unref();
    const slot: Slot = { worker, sessions: new Map(), pinged: null, ready: false, gone: false };
    worker.on("message", (message: FromWorker) => heard(slot, message));
    worker.on("error", (error) => lost(slot, `stopped with an error`, error));
    worker.on("exit", (code) => lost(slot, `exited with code ${code}`));
    slots.push(slot);
    return slot;
  }

  // The worker for a new session.
  function pick(): Slot {
    if (slots.length < size) return spawn();
    return slots.reduce((best, slot) => (slot.sessions.size < best.sessions.size ? slot : best));
  }

  // A worker stopped, or was stopped. Its sessions stop with it.
  function lost(slot: Slot, why: string, error?: Error) {
    if (slot.gone) return;
    slot.gone = true;
    slots.splice(slots.indexOf(slot), 1);
    slot.worker.terminate();
    if (closed) return;
    const running = [...slot.sessions.values()].filter((remote) => !remote.closed);
    slot.sessions.clear();
    const many = running.length === 0 ? "no sessions" : running.length === 1 ? "1 session" : `${running.length} sessions`;
    log.error(`Jorn: a worker thread ${why}, with ${many} on it${error ? `: ${error.stack ?? error.message}` : ""}`);
    const reason = error ? error.message : `the worker thread ${why}`;
    for (const remote of running) {
      remote.closed = true;
      for (const resolve of remote.resuming.splice(0)) resolve({ messages: [], remounted: false });
      if (remote.failed) remote.failed(new Error(reason));
      else remote.start.onCrash(new Error(reason));
    }
  }

  function heard(slot: Slot, message: FromWorker) {
    slot.ready = true;
    if ("pong" in message) {
      slot.pinged = null;
      return;
    }
    if ("log" in message) {
      log.warn(message.log);
      return;
    }
    if ("effect" in message) {
      const remote = slot.sessions.get(message.session);
      if (remote && !remote.closed) runEffect(slot, remote, message.effect, message.name, message.payload);
      return;
    }
    const id = "started" in message ? message.started : "failed" in message ? message.failed : "send" in message ? message.send : "resumed" in message ? message.resumed : "crashed" in message ? message.crashed : message.port;
    const remote = slot.sessions.get(id);
    if (!remote) return;
    if ("started" in message) {
      const started = remote.started;
      remote.started = remote.failed = undefined;
      started?.(handle(slot, id, remote, message.ports));
    } else if ("failed" in message) {
      const failed = remote.failed;
      slot.sessions.delete(id);
      failed?.(new Error(message.error));
    } else if (remote.closed) {
      // Nothing more from a session that's closed.
    } else if ("send" in message) remote.start.deliver(message.json, message.painted);
    else if ("resumed" in message) remote.resuming.shift()?.({ messages: message.messages, remounted: message.remounted });
    else if ("crashed" in message) {
      remote.closed = true;
      slot.sessions.delete(id);
      remote.start.onCrash(new Error(message.error));
    } else if ("port" in message) {
      for (const callback of remote.subscribers.get(message.name) ?? []) {
        try {
          callback(message.value);
        } catch (error) {
          log.warn(`Jorn: a subscriber to the port ${message.name} threw: ${(error as Error)?.message ?? error}`);
        }
      }
    }
  }

  // A server effect the program called. It runs here, with the request, and
  // its answer goes back as JSON, as a page's would.
  function runEffect(slot: Slot, remote: Remote, call: number, name: string, payload: unknown) {
    const answer = (message: ToWorker) => {
      if (!slot.gone) slot.worker.postMessage(message);
    };
    new Promise((resolve) => resolve(remote.start.effects[name](payload, { flags: remote.start.flags }))).then(
      (value) => {
        let json: string | undefined;
        try {
          json = JSON.stringify(value);
        } catch (error) {
          answer({ answer: call, error: `what ${name} gave back can't be sent as JSON: ${(error as Error)?.message ?? error}` });
          return;
        }
        answer({ answer: call, json });
      },
      (error) => answer({ answer: call, error: error instanceof Error ? error.message : typeof error === "string" ? error : String(error) }),
    );
  }

  // The session's side on the main thread, as `session` gives it.
  function handle(slot: Slot, id: number, remote: Remote, names: Record<string, { send: boolean; subscribe: boolean }>): Session {
    const tell = (message: ToWorker) => {
      if (!remote.closed && !slot.gone) slot.worker.postMessage(message);
    };
    const ports: Ports = {};
    for (const [name, can] of Object.entries(names)) {
      const port: Partial<Port> = {};
      if (can.send) port.send = (value) => tell({ session: id, port: name, value });
      if (can.subscribe) {
        port.subscribe = (callback) => {
          let set = remote.subscribers.get(name);
          if (!set) {
            set = new Set();
            remote.subscribers.set(name, set);
            tell({ session: id, listen: name });
          }
          set.add(callback as (value: unknown) => void);
        };
        port.unsubscribe = (callback) => remote.subscribers.get(name)?.delete(callback as (value: unknown) => void);
      }
      ports[name] = port as Port;
    }
    return {
      ports,
      receive: (message) => tell({ session: id, receive: message }),
      resume: (seen) => {
        if (remote.closed || slot.gone) return Promise.resolve({ messages: [], remounted: false });
        return new Promise((resolve) => {
          remote.resuming.push(resolve);
          tell({ session: id, resume: seen });
        });
      },
      connected: (yes) => tell({ session: id, connected: yes }),
      close: () => {
        if (remote.closed) return;
        tell({ session: id, close: true });
        remote.closed = true;
        slot.sessions.delete(id);
        for (const resolve of remote.resuming.splice(0)) resolve({ messages: [], remounted: false });
      },
    };
  }

  return {
    /** Start a session on a worker. Rejects if the program won't start, as `session` throws. */
    start(start: Start): Promise<Session> {
      const slot = pick();
      const id = ++counter;
      return new Promise((resolve, reject) => {
        const remote: Remote = { start, started: resolve, failed: reject, resuming: [], subscribers: new Map(), closed: false };
        slot.sessions.set(id, remote);
        try {
          slot.worker.postMessage({
            start: id,
            flags: start.flags,
            url: start.url,
            ports: start.ports,
            replay: start.replay,
            maxReplayBytes: start.maxReplayBytes,
            effects: Object.keys(start.effects),
          } satisfies ToWorker);
        } catch (error) {
          // Flags that can't be copied to another thread, like a function.
          slot.sessions.delete(id);
          reject(error);
        }
      });
    },

    close() {
      closed = true;
      clearInterval(watch);
      for (const slot of [...slots]) lost(slot, "stopped, since the server is closing");
    },
  };
}

/** How many workers `attach` starts unless told: one for each core. */
export function cores(): number {
  return typeof availableParallelism === "function" ? availableParallelism() : cpus().length || 1;
}
