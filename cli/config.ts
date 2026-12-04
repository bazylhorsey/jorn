// The `jorn` section of a project's package.json, for settings that would
// otherwise be flags on every `jorn build` and `jorn dev`:
//
//   "jorn": {
//     "site": "src/Site.elm",
//     "out": "build",
//     "minify": true,
//     "port": 1234,
//     "proxy": { "/api": "http://localhost:3000/api" }
//   }
//
// Flags win over it. `minify` is for `jorn build`, and `host`, `port` and
// `proxy` are for `jorn dev`.

import { readFile } from "node:fs/promises";
import { join } from "node:path";

/** What the section can hold. */
export type Config = {
  site?: string;
  out?: string;
  elm?: string;
  minify?: boolean;
  host?: string;
  port?: number;
  proxy?: Record<string, string>;
};

/**
 * The `jorn` section of the package.json in `cwd`, checked. A project with
 * no package.json, or none with a `jorn` section, has no settings. Throws an
 * Error that says what's wrong, for people.
 */
export async function readConfig(cwd: string): Promise<Config> {
  let text: string;
  try {
    text = await readFile(join(cwd, "package.json"), "utf8");
  } catch {
    return {};
  }
  let json: unknown;
  try {
    json = JSON.parse(text);
  } catch (error) {
    throw new Error(`package.json isn't JSON: ${(error as Error).message}`);
  }
  const section = (json as { jorn?: unknown } | null)?.jorn;
  if (section === undefined) return {};
  if (!isRecord(section)) throw new Error(`The jorn section of package.json has to be an object, like { "port": 1234 }.`);

  const config: Config = {};
  for (const [key, value] of Object.entries(section)) {
    switch (key) {
      case "site":
      case "out":
      case "elm":
      case "host":
        if (typeof value !== "string" || value === "") throw wrong(key, "a string");
        config[key] = value;
        break;
      case "minify":
        if (typeof value !== "boolean") throw wrong(key, "true or false");
        config.minify = value;
        break;
      case "port":
        if (typeof value !== "number" || !Number.isInteger(value) || value < 0 || value > 65535) throw wrong(key, "a number from 0 to 65535");
        config.port = value;
        break;
      case "proxy":
        if (!isRecord(value) || !Object.values(value).every((to) => typeof to === "string")) {
          throw wrong(key, `an object from paths to addresses, like { "/api": "http://localhost:3000/api" }`);
        }
        config.proxy = { ...(value as Record<string, string>) };
        break;
      default:
        throw new Error(
          `The jorn section of package.json has ${JSON.stringify(key)}, which jorn doesn't know. It takes site, out, elm, minify, host, port and proxy.`,
        );
    }
  }
  return config;
}

function wrong(key: string, what: string) {
  return new Error(`In the jorn section of package.json, ${key} has to be ${what}.`);
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}
