// `jorn dev`: build a Jorn.Static site, serve it, and build it again and
// reload the browser whenever a file it's made from changes.
//
//   import { dev } from "jorn/dev";
//
//   const server = await dev({ site: "src/Site.elm", port: 1234 });
//   // server.url, and server.close() to stop
//
// It's `jorn build` in a loop, so what it serves is exactly what a build
// writes, without minifying. A build that fails is reported, and the last
// good one keeps being served until the next change.
//
// Requests under a path given in `proxy` go to another server instead, like
// the server an app's API or server components run on, websockets included.

import { watch } from "node:fs";
import { readFile, stat } from "node:fs/promises";
import { createServer, request as httpRequest, type IncomingHttpHeaders, type IncomingMessage, type ServerResponse } from "node:http";
import { request as httpsRequest } from "node:https";
import { isIP, type AddressInfo, type Socket } from "node:net";
import { extname, isAbsolute, join, relative, resolve, sep } from "node:path";
import type { Duplex } from "node:stream";
import { build, type Log } from "./build.ts";

const types: Record<string, string> = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json",
  ".xml": "application/xml",
  ".txt": "text/plain; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".gif": "image/gif",
  ".webp": "image/webp",
  ".avif": "image/avif",
  ".ico": "image/x-icon",
  ".woff": "font/woff",
  ".woff2": "font/woff2",
  ".pdf": "application/pdf",
  ".webmanifest": "application/manifest+json",
};

// Where pages listen for a new build. Served HTML gets a small script that
// reloads the page when one is ready.
const events = "/.jorn/reload";
const reloader = `<script>new EventSource(${JSON.stringify(events)}).addEventListener("reload", () => location.reload());</script>`;

// Folders whose changes never change the site.
const ignored = new Set(["node_modules", "elm-stuff", ".git"]);

/** What `dev` is given. See `dev`. */
export type DevOptions = {
  site?: string;
  out?: string;
  elm?: string;
  cwd?: string;
  host?: string;
  port?: number;
  proxy?: Record<string, string>;
  log?: Log;
};

/**
 * Build the site, serve it on `host` and `port`, and rebuild and reload on
 * every change to the project's files and its elm.json's source folders.
 * `site`, `out`, `elm`, `cwd` and `log` are as for `build`. Port 0 picks a
 * free one.
 *
 * `proxy` sends requests under each of its paths to the address it gives,
 * with the path swapped for the address's: `{ "/api": "http://localhost:3000/api" }`
 * sends `/api/posts?page=2` to `http://localhost:3000/api/posts?page=2`.
 * Websockets go through too. The other server gets its own `Host`, with this
 * server's in `X-Forwarded-Host`, and a page of this server's comes from its
 * own origin, as when the two are served together, so a server that checks
 * where a page comes from, as `attach` does, lets it in.
 *
 * It answers only to `localhost`, names ending in `.localhost`, IP addresses
 * and `host`, so a site elsewhere can't reach it under a name of its own that
 * points here.
 *
 * Throws if the first build fails, so a mistake is seen straight away.
 */
export async function dev({
  site = "src/Site.elm",
  out = "build",
  elm,
  cwd = process.cwd(),
  host = "localhost",
  port = 1234,
  proxy = {},
  log = console,
}: DevOptions = {}): Promise<{ url: string; close: () => Promise<void> }> {
  cwd = resolve(cwd);
  const outDir = resolve(cwd, out);
  const proxies = proxyList(proxy);
  const options = { site, out, elm, cwd, log };
  await build(options);

  const listeners = new Set<ServerResponse>();
  const tunnels = new Set<Duplex>();
  const server = createServer((request, response) => {
    const unknown = unknownHost(request, host);
    if (unknown !== null) {
      response.writeHead(403, { "content-type": "text/plain; charset=utf-8" });
      response.end(`jorn dev answers only to localhost and IP addresses, so that a site elsewhere can't reach it under a name of its own. To open it as ${unknown}, start it with --host ${unknown}.\n`);
      return;
    }
    const target = proxied(proxies, request.url);
    if (target) {
      forward(request, response, target);
      return;
    }
    serve(outDir, request, response, listeners).catch((error) => {
      if (!response.headersSent) response.writeHead(500, { "content-type": "text/plain; charset=utf-8" });
      response.end(`Jorn couldn't serve this: ${(error as Error).message}\n`);
    });
  });
  server.on("upgrade", (request: IncomingMessage, socket: Duplex, head: Buffer) => {
    if (unknownHost(request, host) !== null) {
      socket.end("HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n");
      return;
    }
    const target = proxied(proxies, request.url);
    if (target) tunnel(request, socket, head, target, tunnels);
    else socket.destroy();
  });
  await new Promise<void>((done, fail) => {
    server.once("error", fail);
    server.listen(port, host, done);
  });
  const address = server.address() as AddressInfo;
  const url = `http://${host.includes(":") ? `[${host}]` : host}:${address.port}/`;
  log.info(`Serving ${relative(cwd, outDir) || "."} at ${url}`);
  for (const { from, to } of proxies) log.info(`Sending ${from} to ${to.href}`);

  // One build at a time. Changes during a build start one more after it.
  let building = false;
  let again = false;
  let timer: ReturnType<typeof setTimeout> | undefined;
  async function rebuild() {
    if (building) {
      again = true;
      return;
    }
    building = true;
    try {
      await build(options);
      for (const response of listeners) response.write("event: reload\ndata: \n\n");
    } catch (error) {
      log.warn(`${(error as Error).message}\nStill serving the last build.`);
    } finally {
      building = false;
      if (again) {
        again = false;
        rebuild();
      }
    }
  }

  const partial = join(outDir, "..", `.${outDir.split(sep).at(-1)}.partial`);
  const watchers = (await watched(cwd)).map((folder) =>
    watch(folder, { recursive: true }, (_, name) => {
      if (!name) return;
      const path = resolve(folder, name.toString());
      if (inside(path, outDir) || path === outDir || inside(path, partial) || path === partial) return;
      if (relative(folder, path).split(sep).some((part) => ignored.has(part) || part.startsWith("."))) return;
      clearTimeout(timer);
      timer = setTimeout(rebuild, 50);
    }),
  );

  return {
    url,
    async close() {
      clearTimeout(timer);
      for (const watcher of watchers) watcher.close();
      for (const response of listeners) response.end();
      for (const socket of tunnels) socket.destroy();
      server.closeAllConnections();
      await new Promise<void>((done) => server.close(() => done()));
    },
  };
}

// ---- Proxying ---------------------------------------------------------------

type Proxy = { from: string; to: URL };

// The paths to send elsewhere, longest first, so `/api/v2` wins over `/api`.
function proxyList(proxy: Record<string, string>): Proxy[] {
  return Object.entries(proxy)
    .map(([from, to]) => {
      if (!from.startsWith("/")) throw new Error(`A proxy's path starts with a slash, like "/api". ${JSON.stringify(from)} doesn't.`);
      let url: URL;
      try {
        url = new URL(to);
      } catch {
        throw new Error(`The proxy for ${from} needs an address like http://localhost:3000${from}. ${JSON.stringify(to)} isn't one.`);
      }
      if (url.protocol !== "http:" && url.protocol !== "https:") {
        throw new Error(`The proxy for ${from} needs an http or https address. ${JSON.stringify(to)} isn't one.`);
      }
      return { from: from.length > 1 ? from.replace(/\/+$/, "") : from, to: url };
    })
    .sort((a, b) => b.from.length - a.from.length);
}

// Where a request goes, if it's under one of the proxies' paths: the
// proxy's address with the rest of the path, and the query.
function proxied(proxies: Proxy[], url = "/"): URL | null {
  if (proxies.length === 0) return null;
  let parsed: URL;
  try {
    parsed = new URL(url, "http://localhost");
  } catch {
    return null;
  }
  const { pathname, search } = parsed;
  if (pathname === events) return null;
  for (const { from, to } of proxies) {
    if (from !== "/" && pathname !== from && !pathname.startsWith(`${from}/`)) continue;
    const target = new URL(to);
    target.pathname = to.pathname.replace(/\/+$/, "") + (from === "/" ? pathname : pathname.slice(from.length)) || "/";
    target.search = search;
    return target;
  }
  return null;
}

// The name a request was made to, if it's one this server doesn't answer to:
// not localhost, a name ending in .localhost, an IP address or the host it
// listens on. A site can point a name of its own at this computer, and then
// its pages could read this server.
function unknownHost(request: IncomingMessage, host: string): string | null {
  const header = request.headers.host;
  // Browsers always send one. A client that doesn't isn't a page.
  if (header === undefined) return null;
  let name: string;
  try {
    name = new URL(`http://${header}`).hostname.toLowerCase();
  } catch {
    return header;
  }
  const ip = name.startsWith("[") || isIP(name) !== 0;
  return ip || name === "localhost" || name.endsWith(".localhost") || name === host.toLowerCase() ? null : name;
}

// What the other server gets: its own Host, with this server's in
// X-Forwarded-Host, and a page of this server's coming from its own origin,
// as it will when the two are served together.
function forwardedHeaders(request: IncomingMessage, target: URL) {
  const headers: IncomingHttpHeaders = { ...request.headers, host: target.host, "x-forwarded-proto": "http" };
  const own = request.headers.host;
  if (own !== undefined) {
    headers["x-forwarded-host"] = own;
    if (request.headers.origin === `http://${own}`) headers.origin = target.origin;
  }
  return headers;
}

function forward(request: IncomingMessage, response: ServerResponse, target: URL) {
  const send = target.protocol === "https:" ? httpsRequest : httpRequest;
  const upstream = send(target, { method: request.method, headers: forwardedHeaders(request, target) }, (answer) => {
    response.writeHead(answer.statusCode ?? 502, answer.statusMessage, answer.rawHeaders);
    answer.pipe(response);
  });
  upstream.on("error", (error) => {
    if (response.destroyed) return;
    if (!response.headersSent) response.writeHead(502, { "content-type": "text/plain; charset=utf-8" });
    response.end(`jorn dev couldn't reach ${target.origin}: ${error.message}\n`);
  });
  // A page that lets go of an answer before it ends, like an event stream,
  // lets go of the other server's too, so that server knows the page left.
  response.on("close", () => {
    if (!response.writableFinished) upstream.destroy();
  });
  request.pipe(upstream);
}

// A websocket, or anything else that upgrades: ask the other server, and if
// it agrees, join the two connections.
function tunnel(request: IncomingMessage, socket: Duplex, head: Buffer, target: URL, tunnels: Set<Duplex>) {
  const send = target.protocol === "https:" ? httpsRequest : httpRequest;
  const upstream = send(target, { method: request.method, headers: forwardedHeaders(request, target) });
  const statusAndHeaders = (status: number, message: string | undefined, raw: string[]) => {
    let lines = `HTTP/1.1 ${status} ${message ?? ""}\r\n`;
    for (let i = 0; i + 1 < raw.length; i += 2) lines += `${raw[i]}: ${raw[i + 1]}\r\n`;
    return `${lines}\r\n`;
  };
  upstream.on("upgrade", (answer, other: Socket, otherHead: Buffer) => {
    tunnels.add(socket).add(other);
    const done = () => {
      tunnels.delete(socket);
      tunnels.delete(other);
      socket.destroy();
      other.destroy();
    };
    socket.on("error", done).on("close", done);
    other.on("error", done).on("close", done);
    socket.write(statusAndHeaders(answer.statusCode ?? 101, answer.statusMessage, answer.rawHeaders));
    if (otherHead.length) socket.write(otherHead);
    if (head.length) other.write(head);
    other.pipe(socket).pipe(other);
  });
  // It answered without upgrading, like a 403 for a websocket it refuses.
  upstream.on("response", (answer) => {
    socket.write(statusAndHeaders(answer.statusCode ?? 502, answer.statusMessage, answer.rawHeaders));
    answer.pipe(socket);
  });
  upstream.on("error", (error) => {
    socket.end(`HTTP/1.1 502 Bad Gateway\r\ncontent-type: text/plain; charset=utf-8\r\n\r\njorn dev couldn't reach ${target.origin}: ${error.message}\n`);
  });
  socket.on("error", () => upstream.destroy());
  upstream.end();
}

// ---- Serving the site ---------------------------------------------------------

// The project, and the elm.json's source folders outside it, like Jorn's own
// src when the site uses a checkout of Jorn next to it.
async function watched(cwd: string) {
  const folders = [cwd];
  try {
    const elmJson = JSON.parse(await readFile(join(cwd, "elm.json"), "utf8"));
    for (const source of elmJson["source-directories"] ?? []) {
      const folder = resolve(cwd, source);
      if (!inside(folder, cwd) && folder !== cwd) folders.push(folder);
    }
  } catch {
    // build already said what's wrong with elm.json.
  }
  return folders;
}

async function serve(outDir: string, request: IncomingMessage, response: ServerResponse, listeners: Set<ServerResponse>) {
  const { pathname } = new URL(request.url ?? "/", "http://localhost");
  if (pathname === events) {
    response.writeHead(200, { "content-type": "text/event-stream", "cache-control": "no-cache", connection: "keep-alive" });
    response.write(": connected\n\n");
    listeners.add(response);
    request.on("close", () => listeners.delete(response));
    return;
  }
  if (request.method !== "GET" && request.method !== "HEAD") {
    response.writeHead(405, { allow: "GET, HEAD" }).end();
    return;
  }

  // The file a static host would serve: a folder's index.html, and 404.html
  // for anything missing.
  let path: string;
  try {
    path = resolve(outDir, `.${decodeURIComponent(pathname)}`);
  } catch {
    response.writeHead(400).end();
    return;
  }
  if (path !== outDir && !inside(path, outDir)) {
    response.writeHead(404).end();
    return;
  }
  let status = 200;
  let file = await existing(path);
  if (file === "folder") {
    if (!pathname.endsWith("/")) {
      response.writeHead(301, { location: `${pathname}/` }).end();
      return;
    }
    file = await existing(join(path, "index.html"));
    path = join(path, "index.html");
  }
  if (file !== "file") {
    status = 404;
    path = join(outDir, "404.html");
    if ((await existing(path)) !== "file") {
      response.writeHead(404, { "content-type": "text/plain; charset=utf-8" }).end("Not found\n");
      return;
    }
  }

  const type = types[extname(path).toLowerCase()] ?? "application/octet-stream";
  let body = await readFile(path);
  if (type.startsWith("text/html")) {
    const html = body.toString("utf8");
    const at = html.lastIndexOf("</body>");
    body = Buffer.from(at === -1 ? html + reloader : html.slice(0, at) + reloader + html.slice(at));
  }
  response.writeHead(status, { "content-type": type, "content-length": body.length, "cache-control": "no-store" });
  response.end(request.method === "HEAD" ? undefined : body);
}

async function existing(path: string) {
  try {
    const info = await stat(path);
    return info.isDirectory() ? "folder" : info.isFile() ? "file" : null;
  } catch {
    return null;
  }
}

// Whether `path` is somewhere inside `folder`, and not `folder` itself.
function inside(path: string, folder: string) {
  const rel = relative(folder, path);
  return rel !== "" && rel !== ".." && !rel.startsWith(`..${sep}`) && !isAbsolute(rel);
}
