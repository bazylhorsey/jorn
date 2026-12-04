// A websocket client on a plain TCP socket, for checks that need the socket
// itself: a page that stops reading, or two messages in one packet. The ws
// package keeps its socket private, and Bun's stand-in for it has none. This
// speaks just enough of RFC 6455: text frames, masked as a client's must be,
// pings, and closing.

import { randomBytes } from "node:crypto";
import net from "node:net";

export type Wire = {
  socket: net.Socket;
  /** What the server sent, parsed. */
  frames: any[];
  /** The close code, or the HTTP status if the server didn't upgrade. */
  closed: Promise<{ code?: number; status?: number }>;
  /** Send messages, all in one write, so they go in one packet. */
  send(...messages: string[]): void;
  close(): void;
};

export function wire(port: number, path: string, headers: Record<string, string> = {}): Promise<Wire> {
  const socket = net.connect(port, "127.0.0.1");
  socket.setNoDelay(true);
  const request = [
    `GET ${path} HTTP/1.1`,
    `Host: 127.0.0.1:${port}`,
    "Upgrade: websocket",
    "Connection: Upgrade",
    `Sec-WebSocket-Key: ${randomBytes(16).toString("base64")}`,
    "Sec-WebSocket-Version: 13",
    ...Object.entries(headers).map(([name, value]) => `${name}: ${value}`),
  ];
  socket.write(`${request.join("\r\n")}\r\n\r\n`);

  let settle: (how: { code?: number; status?: number }) => void = () => {};
  const closed = new Promise<{ code?: number; status?: number }>((resolve) => (settle = resolve));
  const frames: any[] = [];
  const self: Wire = {
    socket,
    frames,
    closed,
    send: (...messages) => socket.write(Buffer.concat(messages.map((message) => frame(0x1, Buffer.from(message))))),
    close: () => socket.end(frame(0x8, Buffer.from([0x03, 0xe8]))),
  };

  return new Promise((resolve) => {
    let buffer = Buffer.alloc(0);
    let upgraded = false;
    let partial: Buffer[] = [];
    socket.on("data", (data) => {
      buffer = Buffer.concat([buffer, data]);
      if (!upgraded) {
        const end = buffer.indexOf("\r\n\r\n");
        if (end < 0) return;
        const status = Number(buffer.subarray(0, end).toString().split(" ")[1]);
        buffer = buffer.subarray(end + 4);
        resolve(self);
        if (status !== 101) {
          settle({ status });
          socket.destroy();
          return;
        }
        upgraded = true;
      }
      while (buffer.length >= 2) {
        const fin = (buffer[0] & 0x80) !== 0;
        const opcode = buffer[0] & 0x0f;
        let length = buffer[1] & 0x7f;
        let start = 2;
        if (length === 126) {
          if (buffer.length < 4) return;
          length = buffer.readUInt16BE(2);
          start = 4;
        } else if (length === 127) {
          if (buffer.length < 10) return;
          length = Number(buffer.readBigUInt64BE(2));
          start = 10;
        }
        if (buffer.length < start + length) return;
        const payload = buffer.subarray(start, start + length);
        buffer = buffer.subarray(start + length);
        if (opcode === 0x1 || opcode === 0x0) {
          partial.push(payload);
          if (fin) {
            frames.push(JSON.parse(Buffer.concat(partial).toString()));
            partial = [];
          }
        } else if (opcode === 0x8) {
          settle({ code: payload.length >= 2 ? payload.readUInt16BE(0) : 1005 });
        } else if (opcode === 0x9) {
          socket.write(frame(0xa, payload));
        }
      }
    });
    socket.on("close", () => {
      resolve(self);
      settle({ code: 1006 });
    });
    socket.on("error", () => {});
  });
}

// A client's frame, which is always masked.
function frame(opcode: number, payload: Buffer): Buffer {
  const length = payload.length;
  let head: Buffer;
  if (length < 126) {
    head = Buffer.from([0x80 | opcode, 0x80 | length]);
  } else if (length < 65536) {
    head = Buffer.alloc(4);
    head[0] = 0x80 | opcode;
    head[1] = 0x80 | 126;
    head.writeUInt16BE(length, 2);
  } else {
    head = Buffer.alloc(10);
    head[0] = 0x80 | opcode;
    head[1] = 0x80 | 127;
    head.writeBigUInt64BE(BigInt(length), 2);
  }
  const mask = randomBytes(4);
  const masked = Buffer.from(payload);
  for (let i = 0; i < masked.length; i++) masked[i] ^= mask[i & 3];
  return Buffer.concat([head, mask, masked]);
}
