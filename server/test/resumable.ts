// Tests for sessions that outlive their server: a `Jorn.resumable` program
// saved and picked up by `session` on its own, then pages that keep their
// sessions when `attach` restarts onto a newer version, and what happens when
// a saved model can't be picked up, or can through a migration. The programs
// use the codecs `jorn codecs` writes, which server/test/elm keeps in
// generated/, and the versions of a model it keeps in migrations/.
//
// Usage: node server/test/resumable.ts
// Build first:
//   cd server/test/elm && elm make src/ResumableSpec.elm src/ResumableNext.elm src/ResumablePlain.elm src/ResumableChanged.elm src/ResumableMigrated.elm --output=build/resumable.js
//   cd client/test/elm && elm make src/RouterSpec.elm --output=build/router.js

import { JSDOM } from "jsdom";
import { randomUUID } from "node:crypto";
import { mkdtemp, readdir, rm, stat } from "node:fs/promises";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import net, { type AddressInfo } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { start, stream } from "../../client/jorn.ts";
import { attach, fileSnapshots, render, session, type AttachOptions, type Snapshot, type SnapshotStore } from "../jorn.ts";
import type { ResumableTypes } from "./elm/generated/codecs.d.ts";
import { wire } from "./wire.ts";

const require = createRequire(import.meta.url);
const { Elm } = require("./elm/build/resumable.js");
const { Elm: Routing } = require("../../client/test/elm/build/router.js");

type Model = ResumableTypes.Model;

let failed = 0;
function check(condition: unknown, what: string, detail: unknown = {}) {
  if (!condition) {
    failed++;
    console.log(`FAILED: ${what}`, JSON.stringify(detail));
  }
}

const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

// Waits for something that happens over a socket, without guessing how long.
async function until(condition: () => unknown, what: string, detail: () => unknown = () => ({}), ms = 5000) {
  const end = Date.now() + ms;
  while (!(await condition())) {
    if (Date.now() > end) {
      check(false, `timed out: ${what}`, detail());
      return false;
    }
    await wait(5);
  }
  return true;
}

function quietLog() {
  const lines: string[] = [];
  const add = (line: string) => void lines.push(line);
  return { lines, info: add, warn: add, error: add };
}

// The element with this id in a view as the program sends it, and its text.
function find(node: any, id: string): any {
  if (node?.attrs?.id === id) return node;
  for (const child of node?.children ?? []) {
    const found = find(child, id);
    if (found) return found;
  }
  return undefined;
}
const textOf = (node: any): string => node?.text ?? (node?.children ?? []).map(textOf).join("");
const textIn = (mount: any, id: string) => textOf(find(mount, id));

// Where the buttons and the field are, for events sent by hand.
const at = { increment: [4], draft: [5], add: [6], active: [8] };
const click = (target: { receive(message: unknown): void }, path: number[]) => target.receive({ event: { path, name: "click", event: {} } });
const type = (target: { receive(message: unknown): void }, value: string) =>
  target.receive({ event: { path: at.draft, name: "input", event: { target: { value } } } });

// ---- A session on its own ---------------------------------------------------

let saved: Snapshot | undefined;
{
  const sent: any[] = [];
  const log = quietLog();
  const first = session(Elm.ResumableSpec, { flags: 5, send: (message) => sent.push(message), log });
  check((await first.restored) === false, "a fresh session wasn't restored");
  await until(() => sent.some((message) => message.mount), "a fresh session mounts");
  const mount = sent.find((message) => message.mount)?.mount;
  check(textIn(mount, "count") === "5" && textIn(mount, "version") === "1", "it starts from init", { mount });
  const model = async () => (await first.snapshot())?.model as Model | undefined;
  await until(async () => (await model())?.inits === 1, "init's effect runs", async () => ({ model: await model() }));

  click(first, at.increment);
  click(first, at.increment);
  type(first, "milk");
  click(first, at.add);
  type(first, "eggs");
  click(first, at.active);
  saved = await first.snapshot();
  const expected: Snapshot = {
    model: { count: 7, draft: "eggs", notes: [{ text: "milk", done: false }], filter: ["Active"], inits: 1, restarts: [] } satisfies Model,
    url: "",
  };
  check(JSON.stringify(saved) === JSON.stringify(expected), "a snapshot is the model as encode writes it, and the address", { saved });
  first.close();
  check((await first.snapshot()) === undefined, "a closed session has no snapshot");

  // The next version of the program picks it up, with restore instead of init.
  const again: any[] = [];
  const next = session(Elm.ResumableNext, { flags: 99, send: (message) => again.push(message), log, restore: saved });
  check((await next.restored) === true, "a newer version picks up the saved model");
  await until(() => again.some((message) => message.mount), "the picked up session mounts");
  const restored = again.find((message) => message.mount)?.mount;
  check(
    textIn(restored, "version") === "2" &&
      textIn(restored, "count") === "7" &&
      textIn(restored, "notes") === "milk" &&
      textIn(restored, "inits") === "1" &&
      textIn(restored, "restarts") === "99",
    "it shows the saved model, as restore left it with the new flags, in the new view",
    { restored },
  );
  await until(async () => ((await next.snapshot())?.model as Model | undefined)?.restarts.length === 2, "restore's effect runs", async () => ({ snapshot: await next.snapshot() }));
  check(
    JSON.stringify((await next.snapshot())?.model) === JSON.stringify({ ...(expected.model as Model), restarts: ["99", "effect"] }),
    "and init's model and effects stay out of it",
    { snapshot: await next.snapshot() },
  );
  click(next, at.increment);
  check(((await next.snapshot())?.model as Model | undefined)?.count === 8, "and it carries on from there");
  check(!log.lines.length, "nothing goes wrong", { lines: log.lines });
  next.close();
}

{
  // A program that isn't resumable starts over, from init.
  const sent: any[] = [];
  const log = quietLog();
  const plain = session(Elm.ResumablePlain, { flags: 3, send: (message) => sent.push(message), log, restore: saved });
  check((await plain.restored) === false, "a program that isn't resumable doesn't pick up a saved model");
  await until(() => sent.some((message) => message.mount), "it starts anyway");
  const mount = sent.find((message) => message.mount)?.mount;
  check(textIn(mount, "count") === "3" && textIn(mount, "version") === "plain", "from init", { mount });
  check(log.lines.some((line) => line.includes("isn't Jorn.resumable")), "and the log says why", { lines: log.lines });
  check((await plain.snapshot()) === undefined, "it has no snapshot to give");
  plain.close();
}

{
  // A model this version's decoder can't read means starting over.
  const sent: any[] = [];
  const log = quietLog();
  const changed = session(Elm.ResumableChanged, { flags: 4, send: (message) => sent.push(message), log, restore: saved });
  check((await changed.restored) === false, "a model the decoder can't read isn't picked up");
  await until(() => sent.some((message) => message.mount), "the session starts over");
  const mount = sent.find((message) => message.mount)?.mount;
  check(textIn(mount, "version") === "changed" && textIn(mount, "count") === "4", "from init", { mount });
  check(
    log.lines.some((line) => line.includes("Couldn't read the saved model, so the session started over. At .count: Expecting a STRING")),
    "the log says where the decoder failed",
    { lines: log.lines },
  );
  check(!log.lines.some((line) => line.includes("milk") || line.includes("eggs")), "without what was in the model", { lines: log.lines });
  changed.close();
}

{
  // The same change, with the versions of the model that jorn codecs
  // --migrations keeps, is picked up through the migration from the version
  // that saved it.
  const sent: any[] = [];
  const log = quietLog();
  const migrated = session(Elm.ResumableMigrated, { flags: 4, send: (message) => sent.push(message), log, restore: saved });
  check((await migrated.restored) === true, "a model saved by an older version is picked up through its migration");
  await until(() => sent.some((message) => message.mount), "the session goes on");
  const mount = sent.find((message) => message.mount)?.mount;
  check(textIn(mount, "version") === "migrated" && textIn(mount, "count") === "7 (migrated)" && textIn(mount, "inits") === "1", "with the model migrated", { mount });
  check(
    JSON.stringify(await migrated.snapshot()) === JSON.stringify({ model: { version: 2, model: { count: "7 (migrated)", inits: 1 } }, url: "" }),
    "and saved as the version it is now",
    { snapshot: await migrated.snapshot() },
  );
  check(!log.lines.length, "nothing goes wrong", { lines: log.lines });
  migrated.close();
}

{
  // A program that routes waits for the page's address, and still gets it.
  const sent: any[] = [];
  const log = quietLog();
  const routed = session(Routing.RouterSpec, { send: (message) => sent.push(message), url: "http://localhost/two", restore: saved, log });
  check((await routed.restored) === false, "a program with URL routing that isn't resumable doesn't pick up a saved model");
  await until(() => sent.some((message) => message.mount), "it starts where the page is");
  check(sent.find((message) => message.mount)?.title === "Page /two", "at the page's address", { sent: sent.map((message) => ({ ...message, mount: undefined })) });
  routed.close();
}

{
  // Rendered to HTML, or run in the page, a resumable program starts fresh.
  const { html } = await render(Elm.ResumableSpec, { flags: 6 });
  check(html.includes('<span id="count">6</span>') && html.includes('<span id="version">1</span>'), "render starts it from init", { html });

  const { window } = new JSDOM("<!doctype html><html><body><div id=app></div></body></html>");
  const container = window.document.getElementById("app")!;
  const app = start(Elm.ResumableSpec, container, { flags: 2 });
  await until(() => window.document.getElementById("inits")?.textContent === "1", "start runs it from init, with its effects", () => ({ html: container.innerHTML }));
  check(window.document.getElementById("count")?.textContent === "2", "in the page", { html: container.innerHTML });
  app.shutdown();

  // A host from before resumable programs says nothing about how to start,
  // and the program starts fresh at the first thing it hears.
  const program = Elm.ResumableSpec.init({ flags: 8 });
  const heard: any[] = [];
  program.ports.toJorn.subscribe((message: any) => heard.push(message));
  program.ports.fromJorn.send({ html: true });
  await until(() => heard.some((message) => typeof message.html === "string"), "an older host's first message starts it");
  check(heard.find((message) => typeof message.html === "string")?.html.includes('<span id="count">8</span>'), "from init", { heard });
  program.ports.fromJorn.send({ shutdown: true });
}

// ---- Pages across a restart -------------------------------------------------

// A TCP proxy in front of whichever server is up, so a page keeps its
// address across a restart, as it would behind a load balancer.
function proxy() {
  let upstream = 0;
  const relay = net.createServer((page) => {
    if (!upstream) {
      page.destroy();
      return;
    }
    const server = net.connect(upstream, "127.0.0.1");
    page.pipe(server);
    server.pipe(page);
    const end = () => {
      page.destroy();
      server.destroy();
    };
    for (const socket of [page, server]) {
      socket.on("close", end);
      socket.on("error", end);
    }
  });
  return {
    listen: () => new Promise<void>((resolve) => relay.listen(0, "127.0.0.1", resolve)),
    get origin() {
      return `http://127.0.0.1:${(relay.address() as AddressInfo).port}`;
    },
    set to(port: number) {
      upstream = port;
    },
    close: () => new Promise((resolve) => relay.close(resolve)),
  };
}

const network = proxy();
await network.listen();

// A server with `attach` on /app, like one process of a deploy.
async function serve(options: Omit<AttachOptions, "program"> & { program: unknown }) {
  const server = createServer((request, response) => response.writeHead(404).end());
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  const attached = attach(server, { path: "/app", flags: ({ page }) => page, heartbeat: 200, ...options } as AttachOptions);
  return {
    port: (server.address() as AddressInfo).port,
    attached,
    async close() {
      await attached.close();
      server.closeAllConnections();
      await new Promise((resolve) => server.close(resolve));
    },
  };
}

function page(flags: number) {
  const { window } = new JSDOM("<!doctype html><html><body><div id=app></div></body></html>", { url: `${network.origin}/` });
  const { document } = window;
  const app = stream(document.getElementById("app")!, "/app", { flags, heartbeat: 200 });
  const $ = (id: string) => document.getElementById(id) as HTMLInputElement | null;
  return {
    $,
    app,
    text: (id: string) => $(id)?.textContent,
    click: (id: string) => $(id)!.dispatchEvent(new window.MouseEvent("click", { bubbles: true })),
    type(id: string, value: string) {
      $(id)!.value = value;
      $(id)!.dispatchEvent(new window.Event("input", { bubbles: true }));
    },
  };
}

{
  // A deploy: the page's session is saved when the old server closes, and
  // picked up by the new version of the program on the next server.
  const store = new Map<string, string>();
  let writes = 0;
  const counted: SnapshotStore = {
    get: (id) => store.get(id),
    set: (id, snapshot) => store.set(id, snapshot) && writes++,
    delete: (id) => store.delete(id),
  };
  const log = quietLog();
  const before = await serve({ program: Elm.ResumableSpec, snapshots: counted, log });
  network.to = before.port;
  const p = page(5);
  await until(() => p.text("inits") === "1", "a page starts a session", () => ({ lines: log.lines }));
  p.click("increment");
  p.click("increment");
  p.type("draft", "milk");
  p.click("add");
  p.type("draft", "eggs");
  await until(() => p.text("count") === "7" && p.text("notes") === "milk" && p.$("draft")?.value === "eggs", "the page's changes reach its session");

  const after = await serve({ program: Elm.ResumableNext, snapshots: counted, log });
  network.to = after.port;
  await before.close();
  check(store.size === 1, "closing the server saves the session", { store: [...store] });
  const [id, text] = [...store][0] ?? [];
  const entry = JSON.parse(text ?? "null");
  check(
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(id ?? "") &&
      entry?.jorn === 1 &&
      typeof entry?.saved === "number" &&
      JSON.stringify(entry?.snapshot?.model) === JSON.stringify({ count: 7, draft: "eggs", notes: [{ text: "milk", done: false }], filter: ["All"], inits: 1, restarts: [] }),
    "under its session's id, with the model",
    { id, entry },
  );
  check(log.lines.some((line) => line.includes("saved 1 session for their pages")), "and the log says so", { lines: log.lines });

  await until(() => p.text("version") === "2", "the page comes back to the new version", () => ({ lines: log.lines }));
  await until(() => p.text("restarts") === "5,effect", "restore runs, with its effect", () => ({ restarts: p.text("restarts") }));
  check(
    p.text("count") === "7" && p.text("notes") === "milk" && p.$("draft")?.value === "eggs" && p.text("inits") === "1",
    "with its session as it was, and without init running again",
    { count: p.text("count"), notes: p.text("notes"), draft: p.$("draft")?.value, inits: p.text("inits") },
  );
  await until(() => store.size === 0, "the snapshot goes once it's picked up");
  check(log.lines.some((line) => line.includes("picked up a session saved before a restart")), "and the log says it was picked up", { lines: log.lines });
  p.click("increment");
  await until(() => p.text("count") === "8", "the session carries on, on the new server");
  check(after.attached.sessions === 1, "as the new server's only session", { sessions: after.attached.sessions });
  check(!log.lines.some((line) => /couldn't|isn't/.test(line)), "nothing went wrong", { lines: log.lines });

  // Closing twice saves once.
  const closing = after.attached.close();
  check(after.attached.close() === closing, "close called twice is one close");
  await after.close();
  check(store.size === 1 && writes === 2, "a session is saved once", { store: [...store], writes });
  p.app.close();
}

{
  // In files: a page whose connection dropped is saved too, and picked up
  // on the next server, from the folder.
  const folder = join(await mkdtemp(join(tmpdir(), "jorn-resumable-")), "sessions");
  const files = fileSnapshots(folder);
  for (const id of ["../escape", "a/b", "", "00000000-0000-0000-0000-00000000000G", `${randomUUID()}/..`]) {
    const refused = await Promise.resolve()
      .then(() => files.set(id, "{}"))
      .then(
        () => false,
        (error) => String(error?.message).includes("isn't a session id"),
      );
    check(refused, "fileSnapshots only takes session ids", { id });
  }
  check((await files.get(randomUUID())) === undefined, "a session with no file has no snapshot");

  const log = quietLog();
  const first = await serve({ program: Elm.ResumableSpec, snapshots: files, log });
  const before = await wire(first.port, "/app");
  before.send(JSON.stringify({ join: { protocol: 2, flags: 3 } }));
  await until(() => before.frames.some((frame) => frame.mount), "a page joins", () => ({ frames: before.frames }));
  const id = before.frames.find((frame) => frame.session)?.session;
  before.send(JSON.stringify({ event: { path: at.increment, name: "click", event: {} } }));
  await until(() => before.frames.some((frame) => JSON.stringify(frame.patches ?? []).includes('"4"')), "its click counts", () => ({ frames: before.frames }));
  before.socket.destroy(); // No close code, so the session waits for its page.
  await until(() => log.lines.some((line) => line.includes("waiting")), "the session waits for its page", () => ({ lines: log.lines }));
  await first.close();
  const names = await readdir(folder);
  check(JSON.stringify(names) === JSON.stringify([`${id}.json`]), "a session waiting for its page is saved, as one file", { names, id });
  if (process.platform !== "win32") {
    check(((await stat(folder)).mode & 0o777) === 0o700, "in a folder only the server's user can open", { mode: ((await stat(folder)).mode & 0o777).toString(8) });
    check(((await stat(join(folder, `${id}.json`))).mode & 0o777) === 0o600, "and a file only it can read", {});
  }

  const second = await serve({ program: Elm.ResumableSpec, snapshots: fileSnapshots(folder), log });
  const back = await wire(second.port, "/app");
  back.send(JSON.stringify({ join: { protocol: 2, flags: 3, session: id, seen: 3 } }));
  await until(() => back.frames.some((frame) => frame.mount), "the page comes back to the next server", () => ({ frames: back.frames, lines: log.lines }));
  const joined = back.frames.find((frame) => frame.session)?.session;
  const mount = back.frames.find((frame) => frame.mount);
  check(joined && joined !== id && mount?.seq === 1, "as a new session, so the page starts counting again", { joined, id, seq: mount?.seq });
  check(textIn(mount?.mount, "count") === "4" && textIn(mount?.mount, "inits") === "1" && textIn(mount?.mount, "restarts") === "3", "with the model it had", { mount });
  await until(async () => (await readdir(folder)).length === 0, "and the file goes", async () => ({ names: await readdir(folder) }));
  back.close();
  await second.close();
  await rm(join(folder, ".."), { recursive: true, force: true });
}

{
  // A saved model the new version can't read: the page starts over.
  const store = new Map<string, string>();
  const log = quietLog();
  const first = await serve({ program: Elm.ResumableSpec, snapshots: store, log });
  const before = await wire(first.port, "/app");
  before.send(JSON.stringify({ join: { protocol: 2, flags: 3 } }));
  await until(() => before.frames.some((frame) => frame.mount), "a page joins");
  const id = before.frames.find((frame) => frame.session)?.session;
  await first.close();
  check(store.has(id), "its session is saved", { store: [...store] });

  const second = await serve({ program: Elm.ResumableChanged, snapshots: store, log });
  const back = await wire(second.port, "/app");
  back.send(JSON.stringify({ join: { protocol: 2, flags: 9, session: id, seen: 2 } }));
  await until(() => back.frames.some((frame) => frame.mount), "the page comes back", () => ({ frames: back.frames }));
  const mount = back.frames.find((frame) => frame.mount)?.mount;
  check(textIn(mount, "version") === "changed" && textIn(mount, "count") === "9", "to a session started over, from init", { mount });
  await until(() => log.lines.some((line) => line.includes("started over, in place of a saved session it couldn't pick up")), "the log says it started over", () => ({ lines: log.lines }));
  check(log.lines.some((line) => line.includes("At .count: Expecting a STRING")), "and why", { lines: log.lines });
  await until(() => store.size === 0, "the snapshot goes all the same");
  back.close();
  await second.close();
}

{
  // A store that fails, or holds what Jorn didn't write, means starting over.
  const log = quietLog();
  let asked = 0;
  const broken: SnapshotStore = {
    get() {
      asked++;
      throw new Error("the disk is on fire");
    },
    set: () => Promise.reject(new Error("the disk is full")),
    delete() {},
  };
  const server = await serve({ program: Elm.ResumableSpec, snapshots: broken, log });
  const join = async (session: string) => {
    const socket = await wire(server.port, "/app");
    socket.send(JSON.stringify({ join: { protocol: 2, flags: 1, session, seen: 1 } }));
    await until(() => socket.frames.some((frame) => frame.mount), "a page with a session the server doesn't know joins", () => ({ frames: socket.frames }));
    return socket;
  };
  const one = await join(randomUUID());
  check(log.lines.some((line) => line.includes("couldn't read a saved session, so its page starts over: the disk is on fire")), "a store that throws is logged", { lines: log.lines });
  const two = await join("../../etc/passwd");
  check(asked === 1, "and a store only hears of session ids", { asked });
  await server.close();
  check(log.lines.some((line) => /couldn't save session \d+: the disk is full/.test(line)), "a snapshot that can't be stored is logged, and the server still closes", { lines: log.lines });
  one.close();
  two.close();

  for (const [kept, says] of [
    ["not json", "couldn't read a saved session"],
    [JSON.stringify({ jorn: 2, snapshot: { model: 1, url: "" } }), "isn't one Jorn wrote"],
  ]) {
    const odd = quietLog();
    const server = await serve({ program: Elm.ResumableSpec, snapshots: { get: () => kept, set() {}, delete() {} }, log: odd });
    const socket = await wire(server.port, "/app");
    socket.send(JSON.stringify({ join: { protocol: 2, flags: 1, session: randomUUID(), seen: 1 } }));
    await until(() => socket.frames.some((frame) => frame.mount), "a page joins");
    check(odd.lines.some((line) => line.includes(says)), `a store holding ${JSON.stringify(kept)} is logged`, { lines: odd.lines });
    check(textIn(socket.frames.find((frame) => frame.mount)?.mount, "count") === "1", "and the page starts over");
    socket.close();
    await server.close();
  }
}

{
  // A page that comes back while the server is closing waits for the next
  // server, and its snapshot waits with it.
  const id = randomUUID();
  const model: Model = { count: 1, draft: "", notes: [], filter: ["All"], inits: 1, restarts: [] };
  const kept = new Map<string, string>([[id, JSON.stringify({ jorn: 1, saved: Date.now(), snapshot: { model, url: "" } })]]);
  const slow: SnapshotStore = {
    get: (key) => kept.get(key),
    // Saving takes a while, so the page's join goes on while it does.
    set: (key, snapshot) => wait(100).then(() => kept.set(key, snapshot)),
    delete: (key) => kept.delete(key),
  };
  const log = quietLog();
  let entered = false;
  let release = () => {};
  const held = new Promise<void>((resolve) => (release = resolve));
  const server = await serve({
    program: Elm.ResumableSpec,
    snapshots: slow,
    log,
    flags: async ({ page }) => {
      if (page === 2) {
        entered = true;
        await held;
      }
      return page;
    },
  });
  const other = await wire(server.port, "/app");
  other.send(JSON.stringify({ join: { protocol: 2, flags: 1 } }));
  await until(() => other.frames.some((frame) => frame.mount), "another page has a session to save");
  const socket = await wire(server.port, "/app");
  socket.send(JSON.stringify({ join: { protocol: 2, flags: 2, session: id, seen: 1 } }));
  await until(() => entered, "the page's join gets as far as its flags");
  const closing = server.close();
  await wait(30);
  release();
  await closing;
  check(kept.has(id), "a snapshot whose page came back while the server closed stays, for the next server", { kept: [...kept] });
  check(!socket.frames.some((frame) => frame.mount), "and the closing server starts no session for it", { frames: socket.frames });
  check(kept.size === 2, "while the other page's session is saved", { kept: [...kept] });
}

{
  // Only resumable programs are saved.
  const store = new Map<string, string>();
  const log = quietLog();
  const server = await serve({ program: Elm.ResumablePlain, snapshots: store, log });
  const socket = await wire(server.port, "/app");
  socket.send(JSON.stringify({ join: { protocol: 2, flags: 1 } }));
  await until(() => socket.frames.some((frame) => frame.mount), "a page joins a program that isn't resumable");
  await server.close();
  check(store.size === 0 && !log.lines.some((line) => line.includes("saved")), "closing saves nothing for it", { store: [...store], lines: log.lines });
}

await network.close();

if (failed) {
  console.log(`FAILED: ${failed} problems`);
  process.exit(1);
}
console.log("PASSED: resumable sessions are saved when the server closes and picked up after it restarts, and start over when they can't be.");
