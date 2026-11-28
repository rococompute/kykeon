import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { test } from "node:test";
import { label } from "./dist/label.js";

const require = createRequire(import.meta.url);

test("resolves the locked dependency through ESM and CommonJS", () => {
  assert.equal(label(42), "42");
  assert.equal(require("picocolors").createColors(false).green("42"), "42");
});
