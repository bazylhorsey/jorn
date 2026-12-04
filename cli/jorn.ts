#!/usr/bin/env node
// The jorn command, for static sites:
//
//   node jorn/cli/jorn.ts build [site] [--out folder] [--elm command] [--minify]
//   node jorn/cli/jorn.ts dev [site] [--out folder] [--elm command] [--host name] [--port number]
//
// See README.md here, and Jorn.Static for the site itself.

import { parseArgs } from "node:util";
import { build } from "./build.ts";
import { dev } from "./dev.ts";

const usage = `Usage: jorn build [site] [--out folder] [--elm command] [--minify]
       jorn dev [site] [--out folder] [--elm command] [--host name] [--port number]

build writes the static site that site, a Jorn.Static program, describes
into a folder any static host can serve as it is. dev builds it, serves it,
and builds it again and reloads the page whenever a file changes. Run either
in the folder with your app's elm.json.

  site            the site's Elm file (src/Site.elm if you leave it out)
  --out folder    where the site goes, replacing what's there (build)
  --elm command   the elm to compile with (the one npm installed, or elm)
  --minify        build: minify the compiled Elm and jorn.js, with terser
                  (found like elm: npm install terser)
  --host name     dev: the address to listen on (localhost)
  --port number   dev: the port to listen on (1234)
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
        help: { type: "boolean", short: "h" },
      },
    });
  } catch (error) {
    return fail(`${(error as Error).message}\n\n${usage}`);
  }
  const { values, positionals } = parsed;
  if (values.help) return process.stdout.write(usage);
  const [command, site, ...extra] = positionals;
  if (extra.length > 0) return fail(usage);

  if (command === "build") {
    if (values.host !== undefined || values.port !== undefined) return fail(`--host and --port are for jorn dev.\n\n${usage}`);
    try {
      await build({ site, out: values.out, elm: values.elm, minify: values.minify === true });
    } catch (error) {
      fail((error as Error).message);
    }
  } else if (command === "dev") {
    if (values.minify) return fail(`--minify is for jorn build.\n\n${usage}`);
    const port = values.port === undefined ? 1234 : Number(values.port);
    if (!Number.isInteger(port) || port < 0 || port > 65535) return fail(`--port needs a number from 0 to 65535.\n\n${usage}`);
    try {
      await dev({ site, out: values.out, elm: values.elm, host: values.host, port });
    } catch (error) {
      fail((error as Error).message);
    }
  } else {
    fail(usage);
  }
}

// Exit once the message is out, even if something the site started is still
// running.
function fail(message: string) {
  process.stderr.write(`${message}\n`, () => process.exit(1));
}

await main();
