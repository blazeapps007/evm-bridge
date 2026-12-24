// Finds the source line behind each place that Mythril names. mythril-map.js <raw dir> <dir with the artifacts and ids.txt> <evm-bridge dir>
const fs = require("fs"), [raw, art, root] = process.argv.slice(2);
const ids = Object.fromEntries(fs.readFileSync(art + "/ids.txt", "utf8").trim().split("\n").map((l) => l.trim().split(" ")));
let c, kind, fn;
for (const l of fs.readFileSync(raw + "/mythril.txt", "utf8").split("\n")) {
  let m;
  if ((m = l.match(/^=== (\w+)/))) c = m[1];
  else if ((m = l.match(/^==== (.*) ====/))) kind = m[1];
  else if ((m = l.match(/^Function name: (.*)/))) fn = m[1];
  else if ((m = l.match(/^PC address: (\d+)/))) {
    const a = JSON.parse(fs.readFileSync(`${art}/${c}.json`)), code = Buffer.from(a.deployedBytecode.object.slice(2), "hex");
    let i = 0, n = 0;
    while (i < +m[1]) { i += code[i] >= 0x60 && code[i] <= 0x7f ? code[i] - 0x5e : 1; n++; }
    const s = [0, 0, 0];
    a.deployedBytecode.sourceMap.split(";").slice(0, n + 1).forEach((e) => e.split(":").forEach((v, k) => k < 3 && v !== "" && (s[k] = +v)));
    let where = "code the compiler made", text = "";
    if (ids[s[2]]) {
      const b = fs.readFileSync(`${root}/${ids[s[2]]}`);
      where = ids[s[2]].split("/").pop() + ":" + b.slice(0, s[0]).toString().split("\n").length;
      text = b.slice(s[0], s[0] + s[1]).toString().split("\n")[0].trim().slice(0, 80);
    }
    console.log(`${c} pc ${m[1]} op 0x${code[i].toString(16)} | ${kind} | ${fn} | ${where} | ${text}`);
  }
}
