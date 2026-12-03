// The chat room's server code. Each page runs its own session of the Elm
// program, and this passes what anyone says to every session, through the
// program's `say` and `hear` ports.
//
//   attachChat(server, { path: "/chat", program: Elm.Main });
//
// `examples/serve.ts` runs it, and server/test/chat.ts tests it.

import type { Server } from "node:http";
import { attach, type Log, type Ports, type Program } from "../server/jorn.ts";

// A line in the room: something said, or someone coming or going.
type Line = { name: string; text: string } | { name: string; joined: true } | { name: string; left: true };

export function attachChat(server: Server, { path, program, log }: { path: string; program: Program; log?: Log }) {
  const everyone = new Set<Ports>(); // Each session's ports.
  const recent: Line[] = []; // The last lines, for pages that join later.
  let guests = 0;

  function broadcast(line: Line) {
    recent.push(line);
    if (recent.length > 100) recent.shift();
    for (const ports of everyone) ports.hear.send(line);
  }

  return attach(server, {
    path,
    program,
    log,
    // Names come from the server, so a page can't speak as someone else.
    flags: () => ({ name: `Guest ${++guests}`, recent: [...recent] }),
    onSession({ ports, flags }) {
      const { name } = flags as { name: string };
      const say = (text: string) => broadcast({ name, text: text.slice(0, 500) });
      ports.say.subscribe(say);
      everyone.add(ports);
      broadcast({ name, joined: true });
      return () => {
        everyone.delete(ports);
        ports.say.unsubscribe(say);
        broadcast({ name, left: true });
      };
    },
  });
}
