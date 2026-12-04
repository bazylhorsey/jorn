// The jorn command's logic is Elm, in cli/elm: reading its arguments and
// settings, checking what a site sends and planning where each file goes,
// what a site imports from jorn.js, and where jorn dev's proxies send. Each
// question starts that Elm program with the question as its flags, and it
// answers through a port. What's left in TypeScript is what needs a
// computer: files, processes, hashing and the network.
//
// A release comes with the program compiled, as cli.js next to this file. A
// checkout compiles it the first time it's needed, with the elm npm
// installed in the checkout, or else the one on the PATH.

import { spawn } from "node:child_process";
import { existsSync } from "node:fs";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

type Worker = { init(options: { flags: unknown }): { ports: { answer: { subscribe(listener: (value: unknown) => void): void } } } };

const compiled = new URL("./cli.js", import.meta.url);
const source = fileURLToPath(new URL("./elm/", import.meta.url));

let worker: Promise<Worker> | undefined;

/**
 * Ask the Elm side of the command something. Its answer, or an Error that
 * says what went wrong, for people.
 */
export async function ask<T>(request: { ask: string } & Record<string, unknown>): Promise<T> {
  const program = await (worker ??= load());
  const answer = await new Promise<unknown>((resolve) => program.init({ flags: request }).ports.answer.subscribe(resolve));
  const error = (answer as { error?: unknown } | null)?.error;
  if (typeof error === "string") throw new Error(error);
  return answer as T;
}

async function load(): Promise<Worker> {
  let code: string;
  if (existsSync(compiled)) {
    code = await readFile(compiled, "utf8");
  } else {
    const temp = await mkdtemp(join(tmpdir(), "jorn-cli-"));
    try {
      const output = join(temp, "cli.js");
      await elmMake(findTool(source, "elm"), source, "src/Main.elm", output, "Jorn's own command");
      code = await readFile(output, "utf8");
    } finally {
      await rm(temp, { recursive: true, force: true });
    }
  }
  // Elm's output puts `Elm` on whatever `this` is when it runs.
  const scope: { Elm?: { Main?: Worker } } = {};
  new Function(code).call(scope);
  if (!scope.Elm?.Main) throw new Error("Jorn's command didn't load.");
  return scope.Elm.Main;
}

/**
 * The command npm installed here or in a folder above, like `npx` would
 * find, or the one on the PATH.
 */
export function findTool(cwd: string, name: string): string {
  for (let folder = cwd; ; folder = dirname(folder)) {
    const tool = join(folder, "node_modules", ".bin", name);
    if (existsSync(tool)) return tool;
    if (dirname(folder) === folder) return name;
  }
}

/** `elm make --optimize`, showing its errors and not its progress. */
export function elmMake(elm: string, cwd: string, input: string, output: string, what = input) {
  return new Promise<void>((resolve, reject) => {
    const child = spawn(elm, ["make", input, "--optimize", `--output=${output}`], {
      cwd,
      stdio: ["ignore", "ignore", "inherit"],
    });
    child.on("error", (error: NodeJS.ErrnoException) =>
      reject(
        new Error(
          error.code === "ENOENT"
            ? `There's no ${elm} to compile with. Install Elm with npm install elm, or say where it is with --elm.`
            : `Couldn't run ${elm}: ${error.message}`,
        ),
      ),
    );
    child.on("close", (code) => (code === 0 ? resolve() : reject(new Error(`elm make ${what} failed.`))));
  });
}
