#!/usr/bin/env bash
# An upgrade keeps the storage of the version before it, so variables may only be added at the end. This compares every
# upgradable contract with the layout of the last release in storage/. Run it after ./forge.sh build.
#   ./check-storage.sh           compare
#   ./check-storage.sh --save    record the current layout, when a release is made
set -euo pipefail
cd "$(dirname "$0")"
node - "${1:-}" <<'JS'
const fs = require("fs");
const save = process.argv[2] === "--save";
const names = ["SvmBridgeHub", "SvmBridgeCustody", "SvmBridgeVotes", "SvmBridgeSets", "SvmBridgeRpcs", "SvmBridgeTokens",
  "SvmBridgeFees", "BridgeMinter", "BridgeVault"];
let bad = 0;
for (const n of names) {
  const l = JSON.parse(fs.readFileSync(`out/${n}.sol/${n}.json`, "utf8")).storageLayout;
  if (!l) throw new Error(`${n}: no storage layout in out/. Run ./forge.sh build first.`);
  // Type names contain compiler IDs that change with every edit, so describe each type by what's inside.
  const type = (t, open = []) => {
    const x = l.types[t];
    if (open.includes(t)) return x.label;
    const next = [...open, t];
    if (x.members) return `${x.label} ${x.numberOfBytes}{` + x.members.map((m) => `${m.slot}/${m.offset} ${m.label} ${type(m.type, next)}`).join("; ") + "}";
    if (x.key) return `mapping(${type(x.key, next)} => ${type(x.value, next)})`;
    if (x.base) return `${type(x.base, next)}[] ${x.encoding}`;
    // Which contract an address belongs to doesn't change how it's stored.
    return x.label.startsWith("contract ") ? "address" : x.label;
  };
  const now = l.storage.map((v) => `${v.slot}/${v.offset} ${v.label} ${type(v.type)}`);
  const file = `storage/${n}.txt`;
  if (save) {
    fs.mkdirSync("storage", { recursive: true });
    fs.writeFileSync(file, now.join("\n") + "\n");
    continue;
  }
  const old = fs.readFileSync(file, "utf8").trim().split(/\r?\n/);
  const at = old.findIndex((x, i) => x !== now[i]);
  if (at >= 0) {
    bad++;
    console.log(`${n}: CHANGED\n  was ${old[at]}\n  is  ${now[at] || "(gone)"}`);
  } else console.log(`${n}: ok${now.length > old.length ? `, ${now.length - old.length} new at the end` : ""}`);
}
if (save) console.log("saved");
process.exit(bad ? 1 : 0);
JS
