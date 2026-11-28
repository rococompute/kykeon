import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import { mkdtemp, readFile, readlink, rm, symlink, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setTimeout } from "node:timers/promises";
import { Worker } from "node:worker_threads";

process.title = "kykeon-node-probe";
assert.equal(process.title, "kykeon-node-probe");

const directory = await mkdtemp(join(tmpdir(), "kykeon-node-"));
try {
  const target = join(directory, "data.json");
  const link = join(directory, "data-link");
  await writeFile(target, JSON.stringify({ value: 42 }));
  await symlink("data.json", link);
  assert.equal(await readlink(link), "data.json");
  assert.deepEqual(JSON.parse(await readFile(link, "utf8")), { value: 42 });
  await assert.rejects(readFile(join(directory, "absent")), { code: "ENOENT" });

  await setTimeout(5);
  assert.equal(randomBytes(16).length, 16);
  const child = spawnSync(process.execPath, ["-e", "console.log(process.cwd()); process.exit(7)"], {
    cwd: directory,
    encoding: "utf8",
    timeout: 5000,
  });
  assert.ifError(child.error);
  assert.equal(child.stdout.trim(), directory);
  assert.equal(child.status, 7);

  const worker = new Worker("require('node:worker_threads').parentPort.postMessage(42)", {
    eval: true,
  });
  const result = await new Promise((resolve, reject) => {
    worker.once("message", resolve);
    worker.once("error", reject);
    worker.once("exit", (code) => reject(new Error(`worker exited before replying (${code})`)));
  });
  assert.equal(result, 42);

  const emptyWasmModule = new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0]);
  assert.ok((await WebAssembly.instantiate(emptyWasmModule)).instance);
} finally {
  await rm(directory, { recursive: true, force: true });
}
console.log("Node runtime probe passed");
