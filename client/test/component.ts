// Tests for components (Jorn.component, and register and
// defineServerComponent in client/jorn.ts) in jsdom: elements that are in
// the page before their program is registered and after, attributes and
// properties in, events, form values and states out, the lifecycle, contexts
// between components, and the same component on a server, in a
// <jorn-server-component>.
//
// jsdom keeps no form values or custom states, so the test gives its
// ElementInternals both, to see what the page sets. Declarative shadow
// roots, forms and adopted stylesheets need a browser: see browser.ts.
//
// Usage: node client/test/component.ts
// Build first: cd client/test/elm && elm make src/ComponentSpec.elm src/ThemeSpec.elm src/PlainSpec.elm --output=build/components.js
// Needs `npm install` at the repository's root.

import { JSDOM } from "jsdom";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import type { AddressInfo } from "node:net";
import { defineServerComponent, register } from "../jorn.ts";
import { loadElm } from "./elm.ts";

const require = createRequire(import.meta.url);
const { Elm: OnServer } = require("./elm/build/components.js");

let failed = 0;
function check(condition, what, detail = {}) {
  if (!condition) {
    failed++;
    console.log(`FAILED: ${what}`, JSON.stringify(detail));
  }
}

const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function until(condition, what, detail = () => ({}), ms = 2000) {
  const end = Date.now() + ms;
  while (!condition()) {
    if (Date.now() > end) {
      check(false, `timed out: ${what}`, detail());
      return;
    }
    await wait(5);
  }
}

function refuses(attempt, pattern, what) {
  try {
    attempt();
    check(false, what, { threw: false });
  } catch (error) {
    check(pattern.test(error.message), what, { message: error.message });
  }
}

// Keep what the page sets on each element's internals, and say whose they are.
function giveInternals(window) {
  const internalsOf = new Map();
  const attach = window.HTMLElement.prototype.attachInternals;
  window.HTMLElement.prototype.attachInternals = function () {
    const internals = attach.call(this);
    internalsOf.set(this, internals);
    return internals;
  };
  Object.defineProperty(window.ElementInternals.prototype, "setFormValue", {
    configurable: true,
    value(value) {
      (this.formValues ??= []).push(value);
    },
  });
  Object.defineProperty(window.ElementInternals.prototype, "states", {
    configurable: true,
    get() {
      return (this.stateSet ??= new Set());
    },
  });
  return (element) => internalsOf.get(element);
}

const warnings = [];
console.warn = (...args) => warnings.push(args.join(" "));

const { window } = new JSDOM(
  `<!doctype html><html><body>
    <counter-spec id="early" count="3" label="Hi"><h2 slot="title">Hello</h2>Body</counter-spec>
    <theme-spec id="provider" theme="dark"><div id="holder"><counter-spec id="inner"></counter-spec></div></theme-spec>
  </body></html>`,
  { url: "https://example.test/page" },
);
const { document } = window;
// Loaded before warnings count: Elm warns when a program isn't optimized.
const Elm = (() => {
  const { warn } = console;
  console.warn = () => {};
  try {
    return loadElm(new URL("./elm/build/components.js", import.meta.url), window);
  } finally {
    console.warn = warn;
  }
})();
const internalsOf = giveInternals(window);
const $ = (id) => document.getElementById(id);
const inside = (element, id) => element.shadowRoot?.getElementById(id) ?? null;
const text = (element, id) => inside(element, id)?.textContent;
const items = (element) => [...(element.shadowRoot?.querySelectorAll("#items li") ?? [])].map((li) => li.textContent).join(",");
const click = (element, id) => inside(element, id).dispatchEvent(new window.Event("click", { bubbles: true }));

// ---- Registering ------------------------------------------------------------

for (const name of ["Counter-spec", "counter", "1-counter", "font-face"]) {
  refuses(() => register(Elm.ComponentSpec, name, { window }), /isn't a custom element name/, `register refuses the name ${name}`);
}

let refusal = null;
await register(Elm.PlainSpec, "plain-spec", { window }).catch((error) => (refusal = error));
check(refusal?.message === "Jorn: register needs a program made with Jorn.component", "register turns down an app that isn't a component", {
  message: refusal?.message,
});
check(window.customElements.get("plain-spec") === undefined, "and defines nothing");
refusal = null;
await register({ init: () => ({ ports: {} }) }, "no-ports", { window }).catch((error) => (refusal = error));
check(/ports called toJorn and fromJorn/.test(refusal?.message), "register turns down a program without Jorn's ports", { message: refusal?.message });

// A property set on an element before its program is registered.
$("early").items = ["a", "b"];

const counters = register(Elm.ComponentSpec, "counter-spec", { window });
refuses(() => register(Elm.ComponentSpec, "counter-spec", { window }), /already defined/, "a name that's being registered is taken");
await counters;
refuses(() => register(Elm.ComponentSpec, "counter-spec", { window }), /already defined/, "a registered name is taken");

// ---- What goes in -----------------------------------------------------------

const early = $("early");
const log = (element) => text(element, "log") ?? "";
check(early.shadowRoot !== null, "the view goes in an open shadow root");
await until(() => text(early, "count") === "3", "an element in the page before register starts with its attributes", () => ({
  html: early.shadowRoot?.innerHTML,
}));
check(text(early, "label") === "Hi", "attribute names are case-insensitive", { label: text(early, "label") });
check(items(early) === "a,b", "a property set before the element was defined counts", { items: items(early) });
check(JSON.stringify(early.items) === '["a","b"]', "and reads back", { items: early.items });
check(!Object.hasOwn(early, "items"), "and goes through the element's accessor");
await until(() => log(early) === "init|count 3|connect", "the first view has what the element started with, and then it connects", () => ({ log: log(early) }));
const title = early.shadowRoot.querySelector('slot[name="title"]');
check(title?.assignedNodes()[0]?.textContent === "Hello", "a named slot shows the children with its name", { html: early.shadowRoot.innerHTML });

early.setAttribute("count", "7");
await until(() => text(early, "count") === "7", "a changed attribute is a message");
early.setAttribute("count", "lots");
early.setAttribute("label", "There");
await until(() => text(early, "label") === "There", "a changed attribute with a name in capitals in Elm is a message");
check(text(early, "count") === "7", "a value the decoder fails on is ignored", { count: text(early, "count") });
early.removeAttribute("label");
await until(() => text(early, "label") === "(none)", "a removed attribute is null");
early.items = ["x"];
await until(() => items(early) === "x", "a property set on the element is a message");
check(JSON.stringify(early.items) === '["x"]', "and reads back what was last set");

// ---- What comes out ---------------------------------------------------------

const changed = [];
early.addEventListener("changed", (event) => changed.push(event.detail));
const heardByPage = [];
document.addEventListener("changed", (event) => heardByPage.push(event.target.id));
click(early, "inc");
await until(() => changed.length === 1, "Effect.event comes from the component's element");
check(changed[0] === 8, "with its detail", { changed });
check(heardByPage.join() === "early", "and leaves the shadow root, like a built-in element's events", { heardByPage });
check(JSON.stringify(internalsOf(early).formValues) === '["8"]', "setFormValue sets the element's form value", {
  formValues: internalsOf(early).formValues,
});
check(internalsOf(early).states.has("even"), "setPseudoState turns on a state of the element");
click(early, "inc");
await until(() => changed.length === 2, "the second click's event");
check(!internalsOf(early).states.has("even"), "removePseudoState turns it off");
check(internalsOf(early).formValues.at(-1) === "9", "and the form value follows", { formValues: internalsOf(early).formValues });

// ---- Lifecycle ------------------------------------------------------------

early.remove();
await until(() => log(early).endsWith("|disconnect"), "onDisconnect when the element is taken out", () => ({ log: log(early) }));
document.body.append(early);
await until(() => log(early).endsWith("|disconnect|connect"), "onConnect when it's added back", () => ({ log: log(early) }));
const elsewhere = document.implementation.createHTMLDocument("");
elsewhere.body.append(early);
await until(() => log(early).endsWith("|connect|disconnect|adopt|connect"), "onAdopt when it moves to another document", () => ({
  log: log(early),
}));
document.body.append(early);
await until(() => log(early).endsWith("|adopt|connect|disconnect|adopt|connect"), "and when it comes back", () => ({ log: log(early) }));
click(early, "inc");
await until(() => text(early, "count") === "10", "it kept running all along", () => ({ count: text(early, "count") }));

// ---- Contexts ---------------------------------------------------------------

// The subscribers are in a <div> in the provider's slot, because jsdom keeps
// an element's old slot in the path of its events after it moves away.
const inner = $("inner");
const holder = $("holder");
await until(() => text(inner, "theme") === "none", "a component inside an element that isn't defined yet starts");
await register(Elm.ThemeSpec, "theme-spec", { window });
const provider = $("provider");
check(provider.shadowRoot === null, "a closed shadow root stays out of reach");
await until(() => text(inner, "theme") === "dark", "a provider that comes after the subscriber answers it", () => ({
  theme: text(inner, "theme"),
}));
provider.setAttribute("theme", "blue");
await until(() => text(inner, "theme") === "blue", "a provided value that changes reaches the subscriber", () => ({ theme: text(inner, "theme") }));
const late = document.createElement("counter-spec");
holder.append(late);
await until(() => text(late, "theme") === "blue", "a subscriber that comes after the provider gets the value", () => ({ theme: text(late, "theme") }));

document.body.append(inner);
await until(() => log(inner).endsWith("|disconnect|connect"), "a subscriber moved away from its provider reconnects");
provider.setAttribute("theme", "green");
await until(() => text(late, "theme") === "green", "the provider's new value reaches the subscriber still inside it");
await wait(20);
check(text(inner, "theme") === "blue", "and not the one that moved away", { theme: text(inner, "theme") });
holder.append(inner);
await until(() => text(inner, "theme") === "green", "which hears it again once it's back inside", () => ({ theme: text(inner, "theme") }));

check(warnings.length === 0, "no warnings in client mode", { warnings });
warnings.length = 0;

// ---- On a server ----------------------------------------------------------

const { attach } = await import("../../server/jorn.ts");
const server = createServer((_request, response) => response.writeHead(404).end());
await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
const origin = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
const attached = attach(server, { path: "/counter", program: OnServer.ComponentSpec, log: { info() {}, warn: console.warn, error: console.error } });

const page = new JSDOM(
  `<!doctype html><html><body>
    <jorn-server-component id="remote" route="/counter" count="4" label="Far"></jorn-server-component>
  </body></html>`,
  { url: `${origin}/page` },
);
const internalsThere = giveInternals(page.window);
const remote = page.window.document.getElementById("remote");
const there = (id) => remote.querySelector(`#${id}`)?.textContent;
remote.items = ["p"];
defineServerComponent({ window: page.window });

await until(() => there("count") === "4", "a component on a server gets the attributes of its element", () => ({ html: remote.innerHTML }), 5000);
check(remote.shadowRoot === null, "and shows without a shadow root");
await until(() => there("label") === "Far", "every attribute it listens for");
await until(
  () => [...remote.querySelectorAll("#items li")].map((li) => li.textContent).join() === "p",
  "and the properties set before it was defined",
  () => ({ html: remote.innerHTML }),
);
check(JSON.stringify(remote.items) === '["p"]', "which read back", { items: remote.items });
check(there("log").startsWith("init|connect"), "onConnect when its page connects", { log: there("log") });

remote.setAttribute("count", "6");
await until(() => there("count") === "6", "a changed attribute goes to the server");
remote.items = ["q", "r"];
await until(() => [...remote.querySelectorAll("#items li")].map((li) => li.textContent).join() === "q,r", "and a property set on the element");

const changedThere = [];
remote.addEventListener("changed", (event) => changedThere.push(event.detail));
remote.querySelector("#inc").dispatchEvent(new page.window.Event("click", { bubbles: true }));
await until(() => changedThere.length === 1, "Effect.event comes from the <jorn-server-component>");
check(changedThere[0] === 7, "with its detail", { changedThere });
check(!internalsThere(remote).states.has("even"), "a state starts off");
remote.querySelector("#inc").dispatchEvent(new page.window.Event("click", { bubbles: true }));
await until(() => internalsThere(remote).states.has("even"), "and is the element's once it's on");
check(internalsThere(remote).formValues === undefined, "a form value is ignored there", { formValues: internalsThere(remote).formValues });

remote.remove();
await until(() => attached.sessions === 0, "the session ends when the element is taken out");
check(warnings.length === 0, "no warnings in server mode", { warnings });

await attached.close();
await new Promise((resolve) => server.close(resolve));
page.window.close();
window.close();

if (failed) {
  console.log(`${failed} check(s) failed`);
  process.exit(1);
}
console.log(
  "PASSED: components start with what their element is given, hear its attributes, properties and lifecycle, send events, form values and states, pass contexts to each other, and do the same on a server.",
);
