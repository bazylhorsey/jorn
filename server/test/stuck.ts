// For run.ts: a program that throws while Elm runs a command, here update
// with a task's result. That happens inside the Elm runtime every session of
// the program shares, and leaves it stuck, so the process stops and says why.
//
// Usage: node server/test/stuck.ts, which should exit with the error.

import { createRequire } from "node:module";
import { session } from "../jorn.ts";

const require = createRequire(import.meta.url);
const { Elm } = require("../../client/test/elm/build/runtime.js");
const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

const sent = [];
const s = session(Elm.RuntimeSpec, { flags: 1, send: (message) => sent.push(message), log: { warn: (line) => console.log(line) } });
const event = (path, name, event = {}) => s.receive({ event: { path, name, event }, seen: sent.at(-1)?.seq });
await wait(1);
event([1], "click");
await wait(40);
event([2], "input", { target: { value: "throw in a task" } });
await wait(40);
event([1], "click");
await wait(5000);
console.log("still running");
