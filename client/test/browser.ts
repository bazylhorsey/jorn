// Tests in a real browser, for what jsdom can't do: the declarative shadow
// root Component.prerender writes, which the component takes over without
// building its view again, forms, custom states, focus that the shadow root
// delegates, the page's stylesheets in the shadow root, and moving an element
// without disconnecting it. And server components over server-sent events and
// polling, with the browser's own fetch.
//
// Usage: node client/test/browser.ts [chromium | firefox | webkit]
// Build first: cd client/test/elm && elm make src/ComponentSpec.elm src/ThemeSpec.elm src/PlainSpec.elm src/PrerenderSpec.elm --output=build/components.js
// and elm make src/RuntimeSpec.elm --output=build/runtime.js
// Needs Playwright with that browser, Chromium by default: npm install
// --no-save playwright, then npx playwright install chromium.

import { readFile } from "node:fs/promises";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import type { AddressInfo } from "node:net";
import { patcher } from "../../cli/build.ts";
import { attach, render } from "../../server/jorn.ts";

const engines = { chromium: "Chromium", firefox: "Firefox", webkit: "WebKit" };
const engine = process.argv[2] ?? "chromium";
if (!Object.hasOwn(engines, engine)) {
  console.error(`Usage: node browser.ts [${Object.keys(engines).join(" | ")}]`);
  process.exit(1);
}
const require = createRequire(import.meta.url);
let playwright;
try {
  playwright = require("playwright");
} catch {
  console.error(`The browser tests need Playwright: npm install --no-save playwright && npx playwright install ${engine}`);
  process.exit(1);
}
const { Elm } = require("./elm/build/components.js");
const { Elm: Runtime } = require("./elm/build/runtime.js");

let failed = 0;
function check(condition, what, detail = {}) {
  if (!condition) {
    failed++;
    console.log(`FAILED: ${what}`, JSON.stringify(detail));
  }
}

// The page: a form with the counter in it, as the server renders it.
const { html } = await render(Elm.PrerenderSpec);
const files = {
  "/": {
    type: "text/html",
    body: `<!doctype html><html><head><link rel="stylesheet" href="/style.css"></head><body>${html}
      <script src="/components.js"></script>
      <script type="module">
        import { register } from "/jorn.js";
        window.registerCounter = () => register(Elm.ComponentSpec, "counter-spec");
      </script></body></html>`,
  },
  "/jorn.js": { type: "text/javascript", body: await patcher() },
  "/components.js": { type: "text/javascript", body: await readFile(new URL("./elm/build/components.js", import.meta.url), "utf8") },
  "/style.css": { type: "text/css", body: "button { color: rgb(1, 2, 3); }" },
  "/runtime.js": { type: "text/javascript", body: await readFile(new URL("./elm/build/runtime.js", import.meta.url), "utf8") },
  "/runtime": {
    type: "text/html",
    body: `<!doctype html><html><body><div id="app"></div>
      <script src="/runtime.js"></script>
      <script type="module">
        import { start } from "/jorn.js";
        start(Elm.RuntimeSpec, document.getElementById("app"), { flags: 0, effects: { record() {} } });
      </script></body></html>`,
  },
  "/stream": {
    type: "text/html",
    body: `<!doctype html><html><body><div id="sse"></div><div id="polling"></div>
      <script type="module">
        import { stream } from "/jorn.js";
        window.apps = Object.fromEntries(
          ["sse", "polling"].map((transport) => [transport, stream(document.getElementById(transport), "/app", { flags: 3, transport })]),
        );
      </script></body></html>`,
  },
};
const server = createServer((request, response) => {
  const file = files[new URL(request.url ?? "/", "http://localhost").pathname];
  if (!file) return response.writeHead(404).end();
  response.writeHead(200, { "content-type": file.type }).end(file.body);
});
const quiet = { info: () => {}, warn: (line) => console.log(line), error: (line) => console.log(line) };
const app = attach(server, { program: Runtime.RuntimeSpec, path: "/app", flags: ({ page }) => page, log: quiet });
await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));

const browser = await playwright[engine].launch();
const page = await browser.newPage();
const problems = [];
page.on("pageerror", (error) => problems.push(error.message));
page.on("console", (message) => {
  if (["warning", "error"].includes(message.type()) && !message.text().startsWith("Compiled in DEV mode")) problems.push(message.text());
});
await page.goto(`http://127.0.0.1:${(server.address() as AddressInfo).port}/`);

const before = await page.evaluate(() => {
  const root = document.getElementById("counter").shadowRoot;
  // Keep a node of the prerendered view, to see that it stays.
  (window as unknown as { prerendered: unknown }).prerendered = root?.getElementById("count");
  return { count: root?.getElementById("count")?.textContent, log: root?.getElementById("log")?.textContent };
});
check(before.count === "5", "the browser shows the prerendered view, with the attributes applied, before the component is registered", before);
check(before.log === "init|count 5", "as init and update made it", before);

await page.evaluate(() => (window as unknown as { registerCounter: () => Promise<void> }).registerCounter());
const log = () => page.evaluate(() => document.getElementById("counter").shadowRoot.getElementById("log").textContent);
await page.waitForFunction(() => document.getElementById("counter").shadowRoot.getElementById("log").textContent.endsWith("|connect"));
check((await log()) === "init|count 5|connect", "the component starts from the same model", { log: await log() });

await page.click("#inc");
await page.waitForFunction(() => document.getElementById("counter").shadowRoot.getElementById("count").textContent === "6");
const after = await page.evaluate(() => ({
  same: document.getElementById("counter").shadowRoot.getElementById("count") === (window as unknown as { prerendered: unknown }).prerendered,
  value: new FormData(document.getElementById("form") as HTMLFormElement).get("clicks"),
  even: document.getElementById("counter").matches(":state(even)"),
}));
check(after.same, "the component takes over the prerendered nodes instead of building them again", after);
check(after.value === "6", "its form value goes with its form, under its name", after);
check(after.even, "its states match :state()", after);
await page.click("#inc");
await page.waitForFunction(() => !document.getElementById("counter").matches(":state(even)"));

await page.evaluate(() => (document.getElementById("form") as HTMLFormElement).reset());
await page.waitForFunction(() => document.getElementById("counter").shadowRoot.getElementById("log").textContent.endsWith("|reset"));
await page.evaluate(() => ((document.getElementById("fieldset") as HTMLFieldSetElement).disabled = true));
await page.waitForFunction(() => document.getElementById("counter").shadowRoot.getElementById("log").textContent.endsWith("|reset|disabled"));
await page.evaluate(() => ((document.getElementById("fieldset") as HTMLFieldSetElement).disabled = false));
await page.waitForFunction(() => document.getElementById("counter").shadowRoot.getElementById("log").textContent.endsWith("|disabled|enabled"));

const focused = await page.evaluate(() => {
  document.getElementById("counter").focus();
  return document.getElementById("counter").shadowRoot.activeElement?.id;
});
check(focused === "inc", "focusing the element focuses the first thing in its view that can take focus", { focused });

await page.waitForFunction(() => getComputedStyle(document.getElementById("counter").shadowRoot.getElementById("inc")).color === "rgb(1, 2, 3)", null, {
  timeout: 2000,
}).catch(() => check(false, "the page's stylesheets style the view"));

const moved = await page.evaluate(async () => {
  const element = document.getElementById("counter");
  if (!("moveBefore" in Element.prototype)) return null;
  const log = () => element.shadowRoot.getElementById("log").textContent;
  const was = log();
  (document.body as unknown as { moveBefore: (node: Node, child: Node | null) => void }).moveBefore(element, null);
  await new Promise((resolve) => setTimeout(resolve, 50));
  return { was, now: log() };
});
check(moved === null || moved.was === moved.now, "moving the element with moveBefore doesn't disconnect it", { moved });

check(problems.length === 0, "no errors or warnings in the page", { problems });

// Server components over server-sent events and polling.
const streamed = await browser.newPage();
const streamProblems = [];
streamed.on("pageerror", (error) => streamProblems.push(error.message));
streamed.on("console", (message) => {
  if (["warning", "error"].includes(message.type())) streamProblems.push(message.text());
});
await streamed.goto(`http://127.0.0.1:${(server.address() as AddressInfo).port}/stream`);
const count = (transport) => streamed.evaluate((id) => document.querySelector(`#${id} #increment`)?.textContent, transport);
for (const transport of ["sse", "polling"]) {
  await streamed
    .waitForFunction((id) => document.querySelector(`#${id} #increment`)?.textContent === "3", transport, { timeout: 5000 })
    .catch(() => check(false, `${transport}: shows the server's view`));
  await streamed.click(`#${transport} #increment`);
  await streamed
    .waitForFunction((id) => document.querySelector(`#${id} #increment`)?.textContent === "4", transport, { timeout: 5000 })
    .catch(async () => check(false, `${transport}: sends the click and gets the patch`, { count: await count(transport) }));
}
check(app.sessions === 2, "one session for each", { sessions: app.sessions });
await streamed.evaluate(() => {
  const { apps } = window as unknown as { apps: Record<string, { close: () => void }> };
  for (const each of Object.values(apps)) each.close();
});
const ended = Date.now() + 2000;
while (app.sessions > 0 && Date.now() < ended) await new Promise((resolve) => setTimeout(resolve, 10));
check(app.sessions === 0, "closing ends their sessions straight away", { sessions: app.sessions });
check(streamProblems.length === 0, "no errors or warnings in the streamed page", { problems: streamProblems });

// A node another script puts among the app's, like a browser extension's,
// doesn't send a click to the wrong handler, and the app's patches leave it
// where it is.
const extended = await browser.newPage();
const extendedProblems = [];
extended.on("pageerror", (error) => extendedProblems.push(error.message));
extended.on("console", (message) => {
  if (["warning", "error"].includes(message.type()) && !message.text().startsWith("Compiled in DEV mode")) extendedProblems.push(message.text());
});
await extended.goto(`http://127.0.0.1:${(server.address() as AddressInfo).port}/runtime`);
await extended.waitForFunction(() => document.getElementById("increment")?.textContent === "0");
await extended.evaluate(() => {
  const badge = document.createElement("span");
  badge.id = "badge";
  document.getElementById("open").before(badge);
});
await extended.click("#open");
await extended
  .waitForFunction(() => document.getElementById("field") !== null, null, { timeout: 2000 })
  .catch(() => check(false, "a click after another script's node reaches its own handler"));
await extended.click("#increment");
await extended
  .waitForFunction(() => document.getElementById("increment").textContent === "1", null, { timeout: 2000 })
  .catch(() => check(false, "and so does one before it"));
await extended.fill("#field", "Jorn");
await extended
  .waitForFunction(() => document.getElementById("name").textContent === "Jorn", null, { timeout: 2000 })
  .catch(() => check(false, "and typing in a field the app added after it"));
const order = await extended.evaluate(() => [...document.getElementById("app").firstElementChild.children].slice(0, 5).map((child) => child.id));
check(JSON.stringify(order) === '["increment","badge","open","field","name"]', "the app's patches leave the other node where it was", { order });

// Typing and clicking a person does, which update turns down, is undone.
await extended.click("#digits");
await extended.keyboard.press("End");
await extended.keyboard.type("2a");
await extended
  .waitForFunction(() => (document.getElementById("digits") as HTMLInputElement).value === "12", null, { timeout: 2000 })
  .catch(() => check(false, "a key update turns down doesn't stay in the field"));
await extended.click("#refused");
await extended.click("#large");
await new Promise((resolve) => setTimeout(resolve, 100));
const states = await extended.evaluate(() => ["refused", "small", "large"].map((id) => (document.getElementById(id) as HTMLInputElement).checked));
check(JSON.stringify(states) === "[false,true,false]", "nor does a tick or a choice it turns down", { states });
check(extendedProblems.length === 0, "no errors or warnings in that page", { problems: extendedProblems });

await browser.close();
await app.close();
server.closeAllConnections();
await new Promise((resolve) => server.close(resolve));

if (failed) {
  console.log(`${failed} check(s) failed`);
  process.exit(1);
}
console.log(
  `PASSED: in ${engines[engine]}, a prerendered component shows before it's registered and is taken over as it is, takes part in its form, matches its states, delegates focus, adopts the page's styles, and can be moved, server components work over server-sent events and polling, another script's nodes among an app's don't throw it off, and fields show what update made of a change.`,
);
