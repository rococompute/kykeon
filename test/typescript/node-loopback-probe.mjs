import assert from "node:assert/strict";
import { once } from "node:events";
import { createConnection, createServer } from "node:net";

async function expectConnectionDenied() {
  const socket = createConnection({ host: "192.0.2.2", port: 8080 });
  try {
    await assert.rejects(once(socket, "connect", { signal: AbortSignal.timeout(2000) }), {
      code: /^(EACCES|ENETUNREACH)$/,
    });
  } finally {
    socket.destroy();
  }
}

await expectConnectionDenied();
console.log("Guest TCP egress denied");

const server = createServer((socket) => socket.pipe(socket));
try {
  server.listen({ host: "127.0.0.1", port: 0 });
  await once(server, "listening", { signal: AbortSignal.timeout(2000) });

  const socket = createConnection({ host: "127.0.0.1", port: server.address().port });
  try {
    await once(socket, "connect", { signal: AbortSignal.timeout(2000) });
    socket.end("kykeon-loopback");
    const chunks = [];
    for await (const chunk of socket) chunks.push(chunk);
    assert.equal(Buffer.concat(chunks).toString("utf8"), "kykeon-loopback");
  } finally {
    socket.destroy();
  }
} finally {
  server.close();
}

const wildcard = createServer();
try {
  wildcard.listen({ host: "0.0.0.0", port: 0 });
  await assert.rejects(once(wildcard, "listening", { signal: AbortSignal.timeout(2000) }), {
    code: /^(EACCES|EADDRNOTAVAIL)$/,
  });
} finally {
  wildcard.close();
}
console.log("Guest TCP loopback and isolation probe passed");
