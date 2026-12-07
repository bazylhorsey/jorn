// One of the worker threads `attach` runs sessions in, when it's given the
// compiled program's file rather than the program. It loads its own copy of
// the program, so a throw that leaves the Elm runtime stuck, or a timer that
// throws, stops only this thread and the sessions on it. `attach` keeps the
// pages' connections, and talks to this thread in the messages of pool.ts.

import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import vm from "node:vm";
import { parentPort, workerData } from "node:worker_threads";
import { session, type Session } from "./jorn.ts";
import type { FromWorker, ToWorker } from "./pool.ts";
import type { Program } from "../client/jorn.ts";

const { file, module } = workerData as { file: string; module: string };
const post = (message: FromWorker) => parentPort!.postMessage(message);

// The compiled program sets `this.Elm`. Evaluated rather than imported, so
// it doesn't matter whether its folder's package.json says it's a module.
const path = file.startsWith("file:") ? fileURLToPath(file) : file;
const scope: { Elm?: Record<string, unknown> } = {};
(new vm.Script(`(function () {\n${readFileSync(path, "utf8")}\n})`, { filename: path }).runInThisContext() as () => void).call(scope);
const program = module.split(".").reduce<unknown>((found, name) => (found as Record<string, unknown> | undefined)?.[name], scope.Elm) as Program | undefined;
if (typeof program?.init !== "function") throw new TypeError(`Jorn: ${file} has no compiled program called ${module}`);

const sessions = new Map<number, Session>();
// Each port listener `attach` asked for, by session and port.
const listening = new Map<string, (value: unknown) => void>();
// Server effects run on the main thread. Their answers come back here.
const calls = new Map<number, { resolve: (value: unknown) => void; reject: (error: Error) => void }>();
let calling = 0;

const log = { warn: (line: string) => post({ log: line }) };

parentPort!.on("message", (message: ToWorker) => {
  if ("start" in message) {
    const id = message.start;
    try {
      const effects = Object.fromEntries(
        message.effects.map((name) => [
          name,
          (payload: unknown) =>
            new Promise((resolve, reject) => {
              const call = ++calling;
              calls.set(call, { resolve, reject });
              post({ effect: call, session: id, name, payload });
            }),
        ]),
      );
      const started = session(program, {
        flags: message.flags,
        url: message.url,
        ports: message.ports,
        replay: message.replay,
        maxReplayBytes: message.maxReplayBytes,
        effects,
        log,
        send: (page, json) => post({ send: id, painted: "painted" in page && page.painted === true, json }),
        onCrash: (error) => {
          forget(id);
          post({ crashed: id, error: messageOf(error) });
        },
      });
      sessions.set(id, started);
      const ports = Object.fromEntries(
        Object.entries(started.ports).map(([name, port]) => [name, { send: typeof port.send === "function", subscribe: typeof port.subscribe === "function" }]),
      );
      post({ started: id, ports });
    } catch (error) {
      post({ failed: id, error: messageOf(error) });
    }
  } else if ("answer" in message) {
    const waiting = calls.get(message.answer);
    calls.delete(message.answer);
    if (!waiting) return;
    if ("json" in message) waiting.resolve(message.json === undefined ? null : JSON.parse(message.json));
    else waiting.reject(new Error(message.error));
  } else if ("ping" in message) post({ pong: message.ping });
  else {
    const id = message.session;
    const running = sessions.get(id);
    if (!running) return;
    if ("receive" in message) running.receive(message.receive);
    else if ("resume" in message) running.resume(message.resume).then((resumed) => post({ resumed: id, ...resumed }));
    else if ("connected" in message) running.connected(message.connected);
    else if ("port" in message) running.ports[message.port]?.send?.(message.value);
    else if ("listen" in message) {
      const key = `${id} ${message.listen}`;
      if (listening.has(key)) return;
      const listener = (value: unknown) => post({ port: id, name: message.listen, value });
      listening.set(key, listener);
      running.ports[message.listen]?.subscribe?.(listener);
    } else if ("close" in message) {
      running.close();
      forget(id);
    }
  }
});

function forget(id: number) {
  sessions.delete(id);
  for (const key of listening.keys()) if (key.startsWith(`${id} `)) listening.delete(key);
}

function messageOf(error: unknown): string {
  if (error instanceof Error) return error.message;
  return typeof error === "string" ? error : String(error);
}
