// Compiled with tsc by codecs.ts, against the codecs.d.ts jorn codecs
// writes for the types in src/, which it's copied next to.

import type { Main, Shared, Url } from "./generated/codecs.d.ts";

export const url: Url.Url = { protocol: ["Https"], host: "example.com", port_: null, path: "/", query: null, fragment: null };
export const tree: Shared.Tree = ["Node", 1, [["Node", 2, []]]];
export const shape: Shared.Shape<number> = ["Labelled", { label: "l", shape: ["Many", [["Circle", 1.5]]] }];
export const status: Main.Model["status"] = ["Away", "lunch"];

// @ts-expect-error: Color has no Blue.
export const color: Shared.Color = ["Blue"];
// @ts-expect-error: a Maybe of a Maybe is an array.
export const deep: Shared.User["deep"] = 3;
