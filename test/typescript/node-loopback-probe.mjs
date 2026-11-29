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

async function expectListenDenied(host) {
  const listener = createServer();
  try {
    const ready = once(listener, "listening", { signal: AbortSignal.timeout(2000) });
    listener.listen({ host, port: 0 });
    await assert.rejects(ready, { code: /^(EACCES|EADDRNOTAVAIL)$/ });
  } finally {
    listener.close();
  }
}

const server = createServer((socket) => {
  assert.equal(socket.localAddress, "127.0.0.1");
  assert.equal(socket.localPort, server.address().port);
  assert.equal(socket.remoteAddress, "127.0.0.1");
  socket.pipe(socket);
});
let port;
try {
  const ready = once(server, "listening", { signal: AbortSignal.timeout(2000) });
  server.listen({ host: "127.0.0.1", port: 0 });
  await ready;
  const address = server.address();
  assert.equal(address.address, "127.0.0.1");
  port = address.port;
  assert.ok(Number.isInteger(port) && port > 0 && port <= 65535);

  const duplicate = createServer();
  try {
    const ready = once(duplicate, "listening", { signal: AbortSignal.timeout(2000) });
    duplicate.listen({ host: "127.0.0.1", port });
    await assert.rejects(ready, { code: "EADDRINUSE" });
  } finally {
    duplicate.close();
  }

  const socket = createConnection({ host: "127.0.0.1", port, localAddress: "127.0.0.1" });
  try {
    await once(socket, "connect", { signal: AbortSignal.timeout(2000) });
    socket.setTimeout(2000, () => socket.destroy(new Error("loopback echo timed out")));
    socket.end("kykeon-loopback");
    const chunks = [];
    for await (const chunk of socket) chunks.push(chunk);
    assert.equal(Buffer.concat(chunks).toString("utf8"), "kykeon-loopback");
  } finally {
    socket.destroy();
  }
} finally {
  const closed = once(server, "close", { signal: AbortSignal.timeout(2000) });
  server.close();
  await closed;
}

const closedPort = createConnection({ host: "127.0.0.1", port });
try {
  await assert.rejects(once(closedPort, "connect", { signal: AbortSignal.timeout(2000) }), {
    code: "ECONNREFUSED",
  });
} finally {
  closedPort.destroy();
}

await expectListenDenied("0.0.0.0");
await expectListenDenied("192.0.2.1");
console.log("Guest TCP loopback and isolation probe passed");
