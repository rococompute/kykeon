import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";

const require = createRequire(import.meta.url);
const { Worker } = require("next/dist/compiled/jest-worker");
for (const enableWorkerThreads of [false, true]) {
  process.env.KYKEON_IPC_MARKER = "worker";
  const worker = new Worker(fileURLToPath(new URL("./worker-ipc.cjs", import.meta.url)), {
    enableWorkerThreads,
    numWorkers: 1,
    maxRetries: 0,
    exposedMethods: ["echo"],
  });
  try {
    const response = await worker.echo({ request: "echo" });
    assert.deepEqual(response, { request: "echo", marker: "worker", strict: true });
    console.log(`Next.js IPC worker passed (threads=${enableWorkerThreads})`);
  } finally {
    await worker.end();
  }
}
