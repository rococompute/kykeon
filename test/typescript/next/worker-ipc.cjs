const { execFile } = require("node:child_process");
const { promisify } = require("node:util");

module.exports.echo = async (request) => {
  const { stdout } = await promisify(execFile)(process.execPath, [
    "node_modules/typescript/bin/tsc", "--showConfig", "--pretty", "false",
  ], { timeout: 5000 });
  const config = JSON.parse(stdout);
  return {
    ...request,
    marker: process.env.KYKEON_IPC_MARKER,
    strict: config.compilerOptions.strict,
  };
};
