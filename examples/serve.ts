// A small server for the examples. Serves the repository root, so a page can
// load ../../client/jorn.js, the patcher with its types taken out, and runs
// the todos app on the server for examples/todos/server.html, and the chat
// room for examples/chat/.
//
//   node examples/serve.ts        then open http://localhost:8000/examples/todos/
//
// Server mode needs the examples built and `npm install` run at the root.
// Restart this after rebuilding, since the server loads each build once.

import { createServer } from "node:http";
import { readFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { extname, join, normalize } from "node:path";
import { fileURLToPath } from "node:url";
import { patcher } from "../cli/build.ts";

const root = fileURLToPath(new URL("..", import.meta.url));
const port = Number(process.env.PORT ?? 8000);
const types: Record<string, string> = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json",
};

const server = createServer(async (request, response) => {
  let path = normalize(decodeURIComponent(new URL(request.url ?? "/", "http://x").pathname));
  if (path.endsWith("/")) path += "index.html";
  try {
    const body = path === "/client/jorn.js" ? await patcher() : await readFile(join(root, path));
    response.writeHead(200, { "content-type": types[extname(path)] ?? "application/octet-stream" });
    response.end(body);
  } catch {
    response.writeHead(404).end("Not found");
  }
});

const require = createRequire(import.meta.url);

let todosOnServer = false;
try {
  const { attach } = await import("../server/jorn.ts");
  const { Elm } = require("./todos/build/main.js");
  // The saved list comes from the page. That's fine here, since it's the
  // user's own list, but flags from a page are whatever the page says.
  attach(server, { path: "/examples/todos/socket", program: Elm.Main, flags: ({ page }) => page });
  todosOnServer = true;
} catch (error) {
  console.log(`The todos app won't run on the server: ${(error as Error).message}`);
}

let chat = false;
try {
  const { attachChat } = await import("./chat.ts");
  const { Elm } = require("./chat/build/main.js");
  attachChat(server, { path: "/examples/chat/socket", program: Elm.Main });
  chat = true;
} catch (error) {
  console.log(`The chat won't run: ${(error as Error).message}`);
}

server.listen(port, () => {
  console.log(`Serving ${root} at http://localhost:${port}/examples/todos/`);
  if (todosOnServer) console.log(`The same app on the server: http://localhost:${port}/examples/todos/server.html`);
  if (chat) console.log(`The chat room, in two tabs: http://localhost:${port}/examples/chat/`);
});
