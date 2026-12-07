// Load a compiled Elm program for a jsdom window. elm/virtual-dom and
// elm/browser look up `document`, `window` and `requestAnimationFrame` once,
// as the script loads, so each window gets its own copy of the program, as
// each page in a browser does.

import { readFileSync } from "node:fs";

// eslint-disable-next-line @typescript-eslint/no-explicit-any
export function loadElm(path: URL | string, window: any): any {
  const code = readFileSync(path, "utf8");
  const scope: { Elm?: unknown } = {};
  // jsdom has no animation frames unless it's asked to pretend to paint, or
  // a test brings its own.
  const frame = (callback: () => void) =>
    typeof window.requestAnimationFrame === "function" ? window.requestAnimationFrame(callback) : setTimeout(callback, 0);
  new Function("window", "document", "requestAnimationFrame", code).call(scope, window, window.document, frame);
  return scope.Elm;
}
