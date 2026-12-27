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

// What this JavaScript engine says when JSON.stringify meets a BigInt.
const bigIntProblem = (() => {
  try {
    JSON.stringify(10n);
  } catch (error) {
    return (error as Error).message;
  }
})();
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
      `notJson: failed: what notJson gave back can't be sent as JSON: ${bigIntProblem}`,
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

// A field the user changed shows what the view says once update has had the
// change, so one that update turned down goes back, as with elm/html.
{
  const type = (id, value) => {
    $(id).value = value;
    $(id).dispatchEvent(new window.Event("input", { bubbles: true }));
  };
  sent.length = 0;
  type("digits", "12");
  await flushFrames();
  check($("digits").value === "12", "a change update takes stays", { value: $("digits").value });
  type("digits", "12a");
  check($("digits").value === "12a", "and what the user typed stays until update has had it");
  await flushFrames();
  check($("digits").value === "12", "a change update turns down is undone", { value: $("digits").value });
  const handled = sent.filter((message) => "handled" in message).map((message) => message.handled);
  check(
    handled.length === 2 && handled[1] === handled[0] + 1 && sent.findIndex((message) => "handled" in message) > sent.findIndex((message) => message.patches),
    "the program says which field events it has handled, after each render's patches",
    { sent },
  );
  $("refused").click();
  await flushFrames();
  check(!$("refused").checked, "a box update won't tick is unticked again");
  $("large").click();
  await flushFrames();
  check($("small").checked && !$("large").checked, "a radio button update won't choose gives way to the one before", {
    small: $("small").checked,
    large: $("large").checked,
  });
  type("short", "abc");
  await flushFrames();
  type("short", "abcd");
  await flushFrames();
  check($("short").value === "abc", "and a field whose form handles it goes back too", { value: $("short").value });
}

// Shutdown.
app.shutdown();
check(container.childNodes.length === 0, "shutdown empties the container");
app.shutdown();
check(true, "a second shutdown is harmless");
app.ports.add.send(1);
await flushFrames();
check(totals.length === 1 && container.childNodes.length === 0, "a stopped program ignores its ports", { totals });

// A handler's decoder says which fields it reads, so an event it ignores
// passes quietly, and one it can't read says so.
{
  const warnings = [];
  const warn = console.warn;
  console.warn = (message) => warnings.push(String(message));
  const key = (id, name, key) => {
    const event = new window.KeyboardEvent(name, { key, bubbles: true, cancelable: true });
    $(id).dispatchEvent(event);
    return event;
  };
  try {
    const plain = start(program, container, { flags: 0 });
    await flushFrames();
    key("enter", "keydown", "a");
    key("enter", "keydown", "Enter");
    key("enter", "keyup", "Enter");
    await flushFrames();
    check($("pressed").textContent === "only Enter,enter", "in the page, a handler reads the event itself", { pressed: $("pressed").textContent });
    check(warnings.length === 0, "and ignoring an event isn't a mistake", { warnings });
    plain.shutdown();

    // Strict: handlers get their fields as JSON, as on a server, where
    // nothing is left of a field that's part of the page.
    const strict = start(program, container, { flags: 0, strict: true });
    await flushFrames();
    $("increment").dispatchEvent(new window.Event("click"));
    const enter = key("keys", "keydown", "Enter");
    key("enter", "keydown", "a");
    await flushFrames();
    check($("increment").textContent === "1", "a handler that reads nothing works as before", { got: $("increment").textContent });
    check($("pressed").textContent === "Enter,bubbled Enter", "the ones that read key get it", { pressed: $("pressed").textContent });
    check(enter.defaultPrevented, "and so does the one that decides with it");
    check(warnings.length === 0, "with nothing to warn about", { warnings });
    key("enter", "keyup", "Enter");
    await flushFrames();
    check(
      warnings.length === 1 && warnings[0].includes('The "keyup" handler failed to decode') && warnings[0].includes("`id`"),
      "a handler that looks inside an element fails, as it would on a server",
      { warnings },
    );
    strict.shutdown();
  } finally {
    console.warn = warn;
  }
}

// What the page can't apply stays in the page. The program goes on, and so
// does every other program compiled into the same file, which shares Elm's
// scheduler: an exception thrown back into it would stop them all.
{
  const warnings = [];
  const errors = [];
  const reported = [];
  const { warn, error } = console;
  console.warn = (message) => warnings.push(String(message));
  console.error = (message) => errors.push(String(message));
  const onError = (event) => {
    reported.push(event.error?.message ?? event.message);
    event.preventDefault();
  };
  window.addEventListener("error", onError);
  try {
    const one = document.createElement("div");
    const other = document.createElement("div");
    document.body.append(one, other);
    const notes = [];
    const effects = {
      record: () => {},
      note: (text) => notes.push(text),
      explode: () => {
        throw new Error("boom");
      },
    };
    const a = start(program, one, { flags: 0, effects });
    const b = start(program, other, { flags: 100, effects });
    await flushFrames();
    const inA = (id) => one.querySelector(`#${id}`);
    const inB = (id) => other.querySelector(`#${id}`);
    const type = (text) => {
      inA("field").value = text;
      inA("field").dispatchEvent(new window.Event("input"));
    };
    const mounts = () => sent.filter((message) => "mount" in message).length;

    inA("open").dispatchEvent(new window.Event("click"));
    await flushFrames();
    type("read only");
    await flushFrames();
    check(inA("name").textContent === "read only", "a property the element won't take leaves the rest of the patch", { html: one.innerHTML });
    check(
      warnings.some((line) => line.includes('wouldn\'t take "list"')),
      "and the page says which",
      { warnings },
    );

    type("client throws");
    await flushFrames();
    await tick();
    check(JSON.stringify(notes) === '["after"]', "a client effect that throws doesn't stop the ones after it", { notes });
    check(JSON.stringify(reported) === '["boom"]', "and what it threw is reported like any uncaught exception", { reported });

    // Something else on the page took away a node the program made, so the
    // next patch doesn't fit.
    sent.length = 0;
    inA("increment").remove();
    a.ports.add.send(1);
    await flushFrames();
    check(inA("increment")?.textContent === "1", "a patch that doesn't fit brings the whole view back", { html: one.innerHTML });
    check(mounts() === 1, "asked for once", { sent });
    check(
      warnings.some((line) => line.includes("Asking the program for the whole view")),
      "and the page says so",
      { warnings },
    );
    inB("increment").dispatchEvent(new window.Event("click"));
    await flushFrames();
    check(inB("increment").textContent === "101", "another program in the same file goes on", { html: other.innerHTML });

    // If the whole view doesn't fit either, asking again would bring the
    // same one back.
    sent.length = 0;
    document.createTextNode = () => {
      throw new window.DOMException("refused", "NotSupportedError");
    };
    try {
      inA("increment").firstChild.remove();
      for (const n of [1, 1, 1]) {
        a.ports.add.send(n);
        await flushFrames();
      }
    } finally {
      delete document.createTextNode;
    }
    check(mounts() === 1, "a whole view that doesn't fit isn't asked for again", { sent: sent.length, mounts: mounts() });
    check(
      errors.some((line) => line.includes("the page can't show this view")),
      "and the page says it waits for the next one",
      { errors },
    );
    inB("increment").dispatchEvent(new window.Event("click"));
    await flushFrames();
    check(inB("increment").textContent === "102", "the other program still goes on", { html: other.innerHTML });
    a.shutdown();
    b.shutdown();
    one.remove();
    other.remove();
  } finally {
    console.warn = warn;
    console.error = error;
    window.removeEventListener("error", onError);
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
console.log(
  "PASSED: the runtime batches messages into one render per frame, runs every kind of effect, hands the page the program's own ports, puts back a field whose change update turned down, and keeps what the page can't apply from stopping any program.",
);
