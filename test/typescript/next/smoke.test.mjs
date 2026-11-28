import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { randomUUID } from "node:crypto";
import { once } from "node:events";
import { test } from "node:test";
import { setTimeout as delay } from "node:timers/promises";

test("serves a page and evaluates a request inside the Next.js server", { timeout: 30_000 }, async () => {
  const server = spawn(process.execPath, [
    "node_modules/next/dist/bin/next",
    "start", "--hostname", "127.0.0.1", "--port", "0",
  ], { env: { ...process.env, NEXT_TELEMETRY_DISABLED: "1" } });
  const exited = once(server, "exit");
  let port;
  let output = "";
  for (const stream of [server.stdout, server.stderr]) {
    stream.setEncoding("utf8");
    stream.on("data", (chunk) => {
      output += chunk;
      port ??= output.match(/http:\/\/127\.0\.0\.1:(\d+)/)?.[1];
    });
  }
  try {
    for (let attempt = 0; port === undefined && attempt < 100; attempt++) {
      assert.equal(server.exitCode, null, output);
      await delay(100);
    }
    assert.ok(port && port !== "0", output);
    const base = `http://127.0.0.1:${port}`;
    const page = await fetch(base, { signal: AbortSignal.timeout(5000) });
    assert.equal(page.status, 200);
    assert.match(await page.text(), /<h1>Kykeon Next\.js fixture<\/h1>/);

    const message = randomUUID();
    const route = await fetch(`${base}/api/echo?message=${message}`, {
      signal: AbortSignal.timeout(5000),
    });
    assert.equal(route.status, 200);
    assert.deepEqual(await route.json(), { message });
  } finally {
    server.kill();
    const killTimer = setTimeout(() => server.kill("SIGKILL"), 2000);
    try {
      await exited;
    } finally {
      clearTimeout(killTimer);
    }
  }
});
