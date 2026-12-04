#!/usr/bin/env node
// The jorn command, for static sites:
//
//   node jorn/cli/jorn.ts build [site] [--out folder] [--elm command] [--minify]
//   node jorn/cli/jorn.ts dev [site] [--out folder] [--elm command] [--host name] [--port number] [--proxy path=address]
//
// Settings can also go in a `jorn` section of the project's package.json
// (see config.ts), and flags win over them. See README.md here, and
// Jorn.Static for the site itself.

import { parseArgs } from "node:util";
import { build } from "./build.ts";
import { readConfig } from "./config.ts";
import { dev } from "./dev.ts";

const usage = `Usage: jorn build [site] [--out folder] [--elm command] [--minify]
       jorn dev [site] [--out folder] [--elm command] [--host name] [--port number] [--proxy path=address]

build writes the static site that site, a Jorn.Static program, describes
into a folder any static host can serve as it is. dev builds it, serves it,
and builds it again and reloads the page whenever a file changes. Run either
in the folder with your app's elm.json.

  site            the site's Elm file (src/Site.elm if you leave it out)
  --out folder    where the site goes, replacing what's there (build)
  --elm command   the elm to compile with (the one npm installed, or elm)
  --minify        build: minify the compiled Elm and jorn.js, with terser
                  (found like elm: npm install terser), and stylesheets
                  built with Tailwind
  --host name     dev: the address to listen on (localhost)
  --port number   dev: the port to listen on (1234)
  --proxy path=address
                  dev: send requests under path to another server, like
                  /api=http://localhost:3000/api, websockets too. Give it
                  once for each path.

A stylesheet the site has that imports tailwindcss is built with the
Tailwind CLI (found like elm: npm install tailwindcss @tailwindcss/cli).

The same settings can go in a "jorn" section of the project's package.json,
like "jorn": { "port": 8000, "proxy": { "/api": "http://localhost:3000/api" } },
and flags win over them.
`;

async function main() {
  let parsed;
  try {
    parsed = parseArgs({
      allowPositionals: true,
      options: {
        out: { type: "string" },
        elm: { type: "string" },
        minify: { type: "boolean" },
        host: { type: "string" },
        port: { type: "string" },
        proxy: { type: "string", multiple: true },
        help: { type: "boolean", short: "h" },
      },
    });
  } catch (error) {
    return fail(`${(error as Error).message}\n\n${usage}`);
  }
  const { values, positionals } = parsed;
  if (values.help) return process.stdout.write(usage);
  const [command, site, ...extra] = positionals;
  if (extra.length > 0 || (command !== "build" && command !== "dev")) return fail(usage);

  let config;
  try {
    config = await readConfig(process.cwd());
  } catch (error) {
    return fail((error as Error).message);
  }
  const shared = { site: site ?? config.site, out: values.out ?? config.out, elm: values.elm ?? config.elm };

  if (command === "build") {
    if (values.host !== undefined || values.port !== undefined || values.proxy !== undefined) {
      return fail(`--host, --port and --proxy are for jorn dev.\n\n${usage}`);
    }
    try {
      await build({ ...shared, minify: values.minify ?? config.minify ?? false });
    } catch (error) {
      fail((error as Error).message);
    }
  } else {
    if (values.minify) return fail(`--minify is for jorn build.\n\n${usage}`);
    const port = values.port === undefined ? (config.port ?? 1234) : Number(values.port);
    if (!Number.isInteger(port) || port < 0 || port > 65535) return fail(`--port needs a number from 0 to 65535.\n\n${usage}`);
    const proxy = { ...config.proxy };
    for (const given of values.proxy ?? []) {
      const at = given.indexOf("=");
      if (at <= 0) return fail(`--proxy needs a path and an address, like /api=http://localhost:3000/api.\n\n${usage}`);
      proxy[given.slice(0, at)] = given.slice(at + 1);
    }
    try {
      await dev({ ...shared, host: values.host ?? config.host, port, proxy });
    } catch (error) {
      fail((error as Error).message);
    }
  }
}

// Exit once the message is out, even if something the site started is still
// running.
function fail(message: string) {
  process.stderr.write(`${message}\n`, () => process.exit(1));
}

await main();
