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

import { watch } from "node:fs";
import { readFile, stat } from "node:fs/promises";
import { createServer, type IncomingMessage, type ServerResponse } from "node:http";
import type { AddressInfo } from "node:net";
import { extname, isAbsolute, join, relative, resolve, sep } from "node:path";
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
export type DevOptions = { site?: string; out?: string; elm?: string; cwd?: string; host?: string; port?: number; log?: Log };

/**
 * Build the site, serve it on `host` and `port`, and rebuild and reload on
 * every change to the project's files and its elm.json's source folders.
 * `site`, `out`, `elm`, `cwd` and `log` are as for `build`. Port 0 picks a
 * free one.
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
  log = console,
}: DevOptions = {}): Promise<{ url: string; close: () => Promise<void> }> {
  cwd = resolve(cwd);
  const outDir = resolve(cwd, out);
  const options = { site, out, elm, cwd, log };
  await build(options);

  const listeners = new Set<ServerResponse>();
  const server = createServer((request, response) => {
    serve(outDir, request, response, listeners).catch((error) => {
      if (!response.headersSent) response.writeHead(500, { "content-type": "text/plain; charset=utf-8" });
      response.end(`Jorn couldn't serve this: ${(error as Error).message}\n`);
    });
  });
  await new Promise<void>((done, fail) => {
    server.once("error", fail);
    server.listen(port, host, done);
  });
  const address = server.address() as AddressInfo;
  const url = `http://${host.includes(":") ? `[${host}]` : host}:${address.port}/`;
  log.info(`Serving ${relative(cwd, outDir) || "."} at ${url}`);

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
      await new Promise<void>((done) => server.close(() => done()));
    },
  };
}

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
