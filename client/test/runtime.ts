// Tests for the app runtime (Jorn.application and start in client/jorn.ts),
// in jsdom, with animation frames under the test's control.
//
// Usage: node client/test/runtime.ts
// Build first: cd client/test/elm && elm make src/RuntimeSpec.elm --output=build/runtime.js

import { JSDOM } from "jsdom";
import { createRequire } from "node:module";
import { start } from "../jorn.ts";

const { window } = new JSDOM("<!doctype html><html><body></body></html>");
const { document } = window;
const frames = [];
window.requestAnimationFrame = (callback) => frames.push(callback);

const require = createRequire(import.meta.url);
const { Elm } = require("./elm/build/runtime.js");

let failed = 0;
function check(condition, what, detail = {}) {
  if (!condition) {
    failed++;
    console.log(`FAILED: ${what}`, JSON.stringify(detail));
  }
}

const tick = () => new Promise((resolve) => setTimeout(resolve, 0));
async function flushFrames() {
  await tick();
  while (frames.length) {
    frames.shift()();
    await tick();
  }
}

// Watch what the program sends, alongside start.
const sent = [];
const program = {
  init(options) {
    const app = Elm.RuntimeSpec.init(options);
    app.ports.toJorn.subscribe((message) => sent.push(message));
    return app;
  },
};

const container = document.createElement("div");
document.body.appendChild(container);
const recorded = [];
const opened = [];
document.body.addEventListener("opened", (event) => opened.push(event.detail));

const $ = (id) => document.getElementById(id);
const click = (id) => $(id).dispatchEvent(new window.Event("click"));
const press = (key) => {
  const event = new window.KeyboardEvent("keydown", { key, bubbles: true, cancelable: true });
  $("keys").dispatchEvent(event);
  return event;
};
// A client effect runs while the program is handing over its commands. A key
// pressed then still gets its answer in time.
const pressedDuringEffect = [];
const record = (payload) => {
  recorded.push(payload);
  pressedDuringEffect.push(press("Enter").defaultPrevented);
};
// Functions for Effect.call, one for each way a call can end.
const measured = [];
const effects = {
  record,
  measure: (id, { container }) => {
    measured.push(id);
    return { text: container.querySelector(`#${id}`)?.textContent ?? null };
  },
  later: (n) => new Promise((resolve) => setTimeout(() => resolve(`waited ${n}`), 5)),
  fails: () => Promise.reject(new Error("denied")),
  throws: () => {
    throw new Error("broken");
  },
  nothing: () => undefined,
  notJson: () => 10n,
};
const app = start(program, container, { flags: 5, effects });
await tick();

check($("increment")?.textContent === "5", "mounts the initial view with flags", { html: container.innerHTML });

// Several messages before a frame: one diff, one patch message.
sent.length = 0;
click("increment");
click("increment");
click("increment");
await tick();
check($("increment").textContent === "5", "nothing renders before the frame");
check(frames.length === 1, "one frame requested for three messages", { frames: frames.length });
await flushFrames();
check($("increment").textContent === "8", "the frame renders all three", { got: $("increment").textContent });
const patchMessages = sent.filter((message) => message.patches);
check(patchMessages.length === 1, "one patch message", { sent });

// Effects.
click("open");
await flushFrames();
check($("field") !== null, "the input appears");
check(document.activeElement === $("field"), "focus runs after the patch that created the element");
check(JSON.stringify(opened) === "[8]", "custom event from the container", { opened });
check(JSON.stringify(recorded) === '["opened"]', "named client effect", { recorded });
const log = $("log").textContent.split(",");
check(log.includes("before"), "beforePaint ran before the render", { log });
check(log.includes("painted"), "afterPaint ran once the patches were on the page", { log });
check(log.includes("task"), "an Elm command's result comes back", { log });
check(log.indexOf("before") < log.indexOf("painted"), "before comes before after", { log });

// Events route through the runtime with the live event in client mode.
$("field").value = "Jorn";
$("field").dispatchEvent(new window.Event("input"));
await flushFrames();
check($("name").textContent === "Jorn", "input routes to its handler", { got: $("name").textContent });

// An advanced handler decides preventDefault and stopPropagation per event,
// before its listener returns.
check(JSON.stringify(pressedDuringEffect) === "[true]", "answered during a client effect", { pressedDuringEffect });
check(press("Enter").defaultPrevented, "the program prevents Enter as it fires");
check(!press("a").defaultPrevented, "and lets other keys through");
press("Escape");
await flushFrames();
check($("pressed").textContent === "Enter,bubbled Enter,Enter,bubbled Enter,a,bubbled a,Escape", "every key arrives, and Escape stops at the input", {
  got: $("pressed").textContent,
});
check(!sent.some((message) => message.error), "no errors", { sent });

// Calls run right after the patches they come with, and each one's answer
// comes back as a message, whatever happened to it.
const answers = () => [...$("answers").children].map((item) => item.textContent);
click("ask");
for (let i = 0; i < 50 && answers().length < 8; i++) {
  await flushFrames();
  await new Promise((resolve) => setTimeout(resolve, 2));
}
check(
  JSON.stringify(answers()) ===
    JSON.stringify([
      "fails: failed: denied",
      "later: waited 2",
      "measure: new",
      "nobody: not registered",
      "notJson: failed: what notJson gave back can't be sent as JSON: Do not know how to serialize a BigInt",
      "nothing: null",
      "throws: failed: broken",
      "wrong: bad value",
    ]),
  "every call is answered: values, promises, errors, rejections, undefined, a missing function, a value JSON can't hold and one the decoder refuses",
  { answers: answers() },
);
check(JSON.stringify(measured) === '["fresh","fresh"]', "each call runs once, after the patches that added what it measures", { measured });
const asked = sent.find((message) => message.instructions?.some((instruction) => instruction.effect === "call"));
check(
  JSON.stringify(asked?.instructions?.[0]) === '{"effect":"call","id":1,"name":"measure","payload":"fresh"}',
  "a call goes with its patches, numbered",
  { asked },
);

// The program's own ports are the page's: send into one and hear back on
// another. The two Jorn uses aren't handed out.
check(JSON.stringify(Object.keys(app.ports).sort()) === '["add","total"]', "start returns the program's other ports", { ports: Object.keys(app.ports) });
const totals = [];
app.ports.total.subscribe((total) => totals.push(total));
const before = Number($("increment").textContent);
app.ports.add.send(10);
await flushFrames();
check($("increment").textContent === String(before + 10), "a message sent into a port updates the view", { got: $("increment").textContent });
check(JSON.stringify(totals) === JSON.stringify([before + 10]), "and the program answers on its own port", { totals });

// Shutdown.
app.shutdown();
check(container.childNodes.length === 0, "shutdown empties the container");
app.shutdown();
check(true, "a second shutdown is harmless");
app.ports.add.send(1);
await flushFrames();
check(totals.length === 1 && container.childNodes.length === 0, "a stopped program ignores its ports", { totals });

// Strict: handlers get only the fields they include, as on a server, so a
// decoder that reads one it doesn't include fails here too.
{
  const warnings = [];
  const warn = console.warn;
  console.warn = (message) => warnings.push(String(message));
  try {
    const strict = start(program, container, { flags: 0, strict: true });
    await flushFrames();
    $("increment").dispatchEvent(new window.Event("click"));
    const enter = new window.KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true });
    $("keys").dispatchEvent(enter);
    await flushFrames();
    check($("increment").textContent === "1", "a handler that reads nothing works as before", { got: $("increment").textContent });
    check($("pressed").textContent === "bubbled Enter", "onKeydown includes key, so it gets it", { pressed: $("pressed").textContent });
    check(!enter.defaultPrevented, "an advanced handler that reads key without including it gets nothing to decide with");
    check(
      warnings.length === 1 && warnings[0].includes('The "keydown" handler failed to decode') && warnings[0].includes("`key`"),
      "and its event fails to decode, as it would on a server",
      { warnings },
    );
    strict.shutdown();
  } finally {
    console.warn = warn;
  }
}

let threw = false;
try {
  start({ init: () => ({ ports: {} }) }, container);
} catch {
  threw = true;
}
check(threw, "a program without the ports is refused");

if (failed) {
  console.log(`FAILED: ${failed} problems`);
  process.exit(1);
}
console.log("PASSED: the runtime batches messages into one render per frame, runs every kind of effect, and hands the page the program's own ports.");
