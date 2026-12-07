#!/usr/bin/env node
// The jorn command, for static sites:
//
//   node jorn/cli/jorn.ts build [site] [--out folder] [--elm command] [--minify]
//   node jorn/cli/jorn.ts dev [site] [--out folder] [--elm command] [--host name] [--port number] [--proxy path=address]
//   node jorn/cli/jorn.ts codecs [type ...] [--migrations type] [--new-version] [--check]
//
// Settings can also go in a `jorn` section of the project's package.json,
// and flags win over them. Reading both, and the usage, is the command's Elm
// side, in cli/elm (see worker.ts). See README.md here, and Jorn.Static for
// the site itself.

import { readFile } from "node:fs/promises";
import { build, type BuildOptions } from "./build.ts";
import { codecs, type CodecsOptions } from "./codecs.ts";
import { dev, type DevOptions } from "./dev.ts";
import { ask } from "./worker.ts";

type Command = { help: string } | { build: BuildOptions } | { dev: DevOptions } | { codecs: CodecsOptions };

try {
  const packageJson = await readFile("package.json", "utf8").catch(() => null);
  const command = await ask<Command>({ ask: "command", args: process.argv.slice(2), packageJson });
  if ("help" in command) process.stdout.write(command.help);
  else if ("build" in command) await build(command.build);
  else if ("codecs" in command) await codecs(command.codecs);
  else await dev(command.dev);
} catch (error) {
  // Exit once the message is out, even if something the site started is
  // still running.
  process.stderr.write(`${(error as Error).message}\n`, () => process.exit(1));
}
