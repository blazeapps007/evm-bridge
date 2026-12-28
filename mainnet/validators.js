// Who has updated the oracle and who has voted to open the bridge. Reads public data only, needs no key.
//   node mainnet/validators.js
// Updated: the oracle has registered its bridge key, which a release that knows the addresses does within a minute or so.
const RPC = process.env.SVM_RPC || "https://evm.steemvmscan.com", API = process.env.SVM_API || "https://api.steemvmscan.com";
const HUB = "0xa18Cac02A3DeF6290e3086C82f9B93ae84566311", SETS = "0x8196d8692FdE201Fe9Ed4998a579a437b3148A70", VOTES = "0xcdF52bf97352335249E3F20901716a23F5747eb5";

const read = async (to, data) => {
  const r = await fetch(RPC, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "eth_call", params: [{ to, data }, "latest"] }) });
  const j = await r.json();
  if (j.error) throw new Error(j.error.message);
  return j.result.slice(2).match(/.{64}/g);
};
const word = (x) => BigInt(x).toString(16).padStart(64, "0"), addr = (w) => "0x" + w.slice(24), num = (w) => Number(BigInt("0x" + w));
const list = (words, at) => { const i = num(words[at]) / 32; return words.slice(i + 1, i + 1 + num(words[i])); };
const hex = (bech) => { // steemvaloper1… to 0x…
  let bits = 0n;
  const d = bech.slice(bech.lastIndexOf("1") + 1, -6);
  for (const c of d) bits = (bits << 5n) | BigInt("qpzry9x8gf2tvdw0s3jn54khce6mua7l".indexOf(c));
  return "0x" + bits.toString(16).padStart(40, "0");
};

(async () => {
  const [validators, count, paused, messengers] = await Promise.all([
    fetch(`${API}/cosmos/staking/v1beta1/validators?status=BOND_STATUS_BONDED&pagination.limit=200`).then((r) => r.json()).then((j) => j.validators),
    read(VOTES, "0x06661abd"), read(HUB, "0x5c975abb"), read(HUB, "0x6f2ac45b")]);
  // votes to open: kind 2, value 0, the ones for a bridge that was never paused
  const voted = new Set();
  for (let n = 1; n <= num(count[0]); n++) {
    const a = await read(VOTES, "0xaf130628" + word(n));
    if (num(a[0]) !== 2 || BigInt("0x" + a[6]) !== 0n) continue;
    const digest = (await read(HUB, "0xf9a5a5ae" + word(n)))[0];
    for (const s of list(await read(HUB, "0xf6217ab2" + digest), 0)) voted.add(addr((await read(SETS, "0x636f35d3" + s))[0]).toLowerCase());
  }
  const carriers = new Set(list(messengers, 0).map((w) => addr(w).toLowerCase()));
  // weights by operator: the first set lists operator addresses, later ones the bridge keys
  const set = (await read(SETS, "0xbe187cc3" + (await read(SETS, "0xbd6a17a8"))[0])).slice(1), weights = list(set, 4);
  const weightOf = new Map(list(set, 5).map((w, i) => [addr(w).toLowerCase(), num(weights[i]) / 100]));
  const rows = await Promise.all(validators.map(async (v) => {
    const op = hex(v.operator_address), key = (await read(SETS, "0xfa073d76" + word(op)))[0];
    return { validator: v.description.moniker, weight: weightOf.get(op) || 0, updated: BigInt("0x" + key) !== 0n, voted: voted.has(op), messenger: carriers.has(op), operator: op };
  }));
  rows.sort((a, b) => b.weight - a.weight);
  const yes = (b) => (b ? "yes" : "-"), sum = (k) => rows.filter((r) => r[k]).reduce((s, r) => s + r.weight, 0).toFixed(2) + "%";
  console.log("validator".padEnd(18), "weight".padStart(7), " updated  voted  messenger  operator");
  for (const r of rows) console.log(r.validator.padEnd(18), (r.weight.toFixed(2) + "%").padStart(7), "", yes(r.updated).padEnd(8), yes(r.voted).padEnd(6), yes(r.messenger).padEnd(10), r.operator);
  console.log(`\nupdated: ${rows.filter((r) => r.updated).length} of ${rows.length}, ${sum("updated")} of the weight. Voted to open: ${sum("voted")}. The bridge is ${num(paused[0]) ? "closed or paused" : "open"}.`);
})().catch((e) => { console.error("stopped:", e.message); process.exit(1); });
