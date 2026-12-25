#!/usr/bin/env bash
# An upgrade keeps the storage of the version before it, so variables may only be added at the end. This compares every
# upgradable contract with the layout of the last release in storage/, and what else must stay the same because storage or
# signatures depend on it (storage/meanings.txt): the order of enums, the numbers of votes, and everything that is hashed.
# Changed code also needs the next bridgeRelease(). Run it after ./forge.sh build.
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
// Whether `now` is `old`, except for new fields at the end of a struct that didn't grow. Those use bytes that were free
// and zero until now, and nothing moves. The struct's size stands before its fields, so it's compared first.
const fits = (old, now) => {
  let j = 0;
  for (let i = 0; i < old.length; i++, j++) {
    if (old[i] === now[j]) continue;
    if (old[i] !== "}" || !now.startsWith("; ", j)) return false;
    for (let depth = 0; depth || now[j] !== "}"; j++) {
      if (j >= now.length) return false;
      depth += now[j] === "{" ? 1 : now[j] === "}" ? -1 : 0;
    }
  }
  return j === now.length;
};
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
  const at = old.findIndex((x, i) => !now[i] || !fits(x, now[i]));
  if (at >= 0) {
    bad++;
    console.log(`${n}: CHANGED\n  was ${old[at]}\n  is  ${now[at] || "(gone)"}`);
  } else {
    const inside = old.filter((x, i) => x !== now[i]).map((x) => x.split(" ")[1]);
    console.log(`${n}: ok${now.length > old.length ? `, ${now.length - old.length} new at the end` : ""}${inside.length ? `, new in free bytes of ${inside.join(", ")}` : ""}`);
  }
}

// What the numbers and keys in storage mean. The compiler's layout doesn't show a changed order of an enum, for example.
const files = [...fs.readdirSync("src").map((f) => "src/" + f), ...fs.readdirSync("src/lib").map((f) => "src/lib/" + f)]
  .filter((f) => f.endsWith(".sol")).sort();
const plain = (s) => s.replace(/\s+/g, " ").trim();
const found = [];
for (const f of files) {
  // Without comments, but not inside strings ("https://").
  const src = fs.readFileSync(f, "utf8").replace(/("(?:[^"\\]|\\.)*")|\/\/[^\n]*|\/\*[\s\S]*?\*\//g, (_, s) => s || "");
  const name = f.replace(/.*\/|\.sol$/g, "");
  for (const m of src.matchAll(/enum (\w+) \{([^}]*)\}/g)) found.push(`${name}: enum ${m[1]} { ${plain(m[2]).replace(/,$/, "")} }`);
  for (const m of src.matchAll(/^    (\w+) (?:internal |public |private )*constant (\w+) =([^;]*);/gm)) found.push(`${name}: ${m[1]} ${m[2]} = ${plain(m[3])}`);
  // Time that becomes a key ("block.timestamp / 1 hours"), and storage at a place of its own.
  for (const m of src.matchAll(/block\.timestamp \/ [\w ]+|[\w.]+\.slot := *[^\s}]+|\bsstore\([^;\n]*/g)) {
    const line = `${name}: ${plain(m[0])}`;
    if (!found.includes(line)) found.push(line);
  }
  for (const m of src.matchAll(/keccak256\(/g)) {
    let depth = 0, i = m.index + 9;
    do { depth += src[i] === "(" ? 1 : src[i] === ")" ? -1 : 0; i++; } while (depth);
    const line = `${name}: ${plain(src.slice(m.index, i))}`;
    if (!found.includes(line)) found.push(line);
  }
}
if (save) fs.writeFileSync("storage/meanings.txt", found.join("\n") + "\n");
else {
  const old = fs.readFileSync("storage/meanings.txt", "utf8").trim().split(/\r?\n/);
  const gone = old.filter((x) => !found.some((y) => y === x || (/: enum /.test(x) && y.startsWith(x.slice(0, -2) + ","))));
  for (const x of gone) console.log(`gone or changed: ${x}`);
  for (const x of found) {
    if (!/\.slot :=|sstore\(/.test(x) || old.includes(x)) continue;
    bad++;
    console.log(`storage the compiler's layout doesn't show: ${x}`);
  }
  if (gone.length) bad++;
  else console.log("enums, votes, limits and keys: ok");
}

// Changed code that says it's the same release would be refused by its own proxy, after two days of waiting.
const code = {};
for (const n of names) {
  const src = fs.readFileSync(`src/${n}.sol`, "utf8");
  const m = src.match(/function bridgeRelease\(\)[^{]*\{\s*return (\d+);/);
  const run = JSON.parse(fs.readFileSync(`out/${n}.sol/${n}.json`, "utf8")).deployedBytecode.object;
  code[n] = { release: m ? Number(m[1]) : 1, sha256: require("crypto").createHash("sha256").update(Buffer.from(run.slice(2), "hex")).digest("hex") };
}
if (save) fs.writeFileSync("storage/releases.json", JSON.stringify(code, null, 2) + "\n");
else {
  const old = JSON.parse(fs.readFileSync("storage/releases.json", "utf8"));
  for (const n of names) {
    const need = old[n].release + (code[n].sha256 === old[n].sha256 ? 0 : 1);
    if (code[n].release === need) continue;
    bad++;
    console.log(`${n}: bridgeRelease() is ${code[n].release}, and has to be ${need}`);
  }
}
if (save) console.log("saved");
process.exit(bad ? 1 : 0);
JS
