#!/usr/bin/env bash
# Copies the contracts' ABIs from forge's output to oracle/evmbridge/abi, which every oracle client uses, and the SHA-256
# of each upgradable contract's code to oracle/evmbridge/code.json: oracles vote only for code they know from there.
# proxy.json is the proxy's creation code, for `bridge verify-deployment`.
# Run it after ./forge.sh build when a contract changed. Needs node.
set -euo pipefail
cd "$(dirname "$0")"
node -e '
const fs = require("fs"), crypto = require("crypto");
const files = { SvmBridgeHub: "Hub", SvmBridgeSets: "Sets", SvmBridgeRpcs: "Rpcs", SvmBridgeTokens: "Tokens", SvmBridgeCustody: "Custody", SvmBridgeVotes: "Votes", SvmBridgeFees: "Fees", BridgeMinter: "Minter", BridgeVault: "Vault", WrappedToken: "Token", BridgeProxy: "Proxy" };
const hashes = {};
for (const [f, n] of Object.entries(files)) {
  const { abi, deployedBytecode } = JSON.parse(fs.readFileSync(`out/${f}.sol/${f}.json`, "utf8"));
  if (f !== "WrappedToken" && f !== "BridgeProxy") {
    if (Object.keys(deployedBytecode.immutableReferences || {}).length) throw new Error(`${f} has immutables: its code hash would differ`);
    hashes[n.toLowerCase()] = "0x" + crypto.createHash("sha256").update(Buffer.from(deployedBytecode.object.slice(2), "hex")).digest("hex");
  }
  fs.writeFileSync(`../../oracle/evmbridge/abi/${n}.json`, "[\n" + abi.map((e) => JSON.stringify(e)).join(",\n") + "\n]\n");
}
fs.writeFileSync("../../oracle/evmbridge/code.json", JSON.stringify(hashes, null, 2) + "\n");
const proxy = Buffer.from(JSON.parse(fs.readFileSync("out/BridgeProxy.sol/BridgeProxy.json", "utf8")).bytecode.object.slice(2), "hex");
fs.writeFileSync("../../oracle/evmbridge/proxy.json", JSON.stringify({ size: proxy.length, sha256: "0x" + crypto.createHash("sha256").update(proxy).digest("hex") }) + "\n");'
