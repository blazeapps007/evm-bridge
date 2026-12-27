// Publishes the source of the bridge's SteemVM contracts on the SteemVM explorer (Blockscout). Needs no key. Run it through launch.sh.
//   node verify-svm.js <deploy.json> <config.json> <folder with the standard JSON inputs> <forge's out folder> <rpc> [only this label]
// The explorer can answer "success" with somebody else's source, so every contract is read back and its source compared with ours.
const fs = require("fs");
const [deployFile, configFile, std, out, rpc, only] = process.argv.slice(2);
const API = "https://evmscan.steemvmscan.com/api/v2/smart-contracts";
const COMPILER = "v0.8.28+commit.7893614a";
const read = (f) => JSON.parse(fs.readFileSync(f, "utf8"));
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

const call = async (method, params) => {
  const r = await fetch(rpc, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }) });
  const j = await r.json();
  if (j.error || j.result === null) throw new Error(`${method}: ${JSON.stringify(j.error || "nothing found")}`);
  return j.result;
};
const word = (n) => BigInt(n).toString(16).padStart(64, "0");
const encodeString = (s) => { const h = Buffer.from(s).toString("hex"); return word(h.length / 2) + h.padEnd(Math.ceil(h.length / 64) * 64, "0"); };
const text = async (at, data) => { const h = (await call("eth_call", [{ to: at, data }, "latest"])).slice(2); return Buffer.from(h.slice(128, 128 + 2 * parseInt(h.slice(64, 128), 16)), "hex").toString(); };

const lookup = async (at) => { const r = await fetch(`${API}/${at}`); return r.ok ? r.json() : {}; };
// What is wrong with the explorer's answer, or nothing. args: the constructor arguments it should show
const problems = (c, name, args) => {
  const input = read(`${std}/${name}.json`), bad = [];
  if (!c.is_verified) return ["not verified"];
  if (c.verified_twin_address_hash) bad.push(`it shows the source of ${c.verified_twin_address_hash}`);
  if (c.name !== name) bad.push(`name ${c.name}`);
  if (c.compiler_version !== COMPILER) bad.push(`compiler ${c.compiler_version}`);
  if (c.optimization_runs !== input.settings.optimizer.runs || c.evm_version !== input.settings.evmVersion) bad.push(`runs ${c.optimization_runs}, EVM ${c.evm_version}`);
  if ((c.constructor_args || "").replace(/^0x/, "") !== args) bad.push("other constructor arguments");
  const shown = new Map([[c.file_path, c.source_code], ...(c.additional_sources || []).map((s) => [s.file_path, s.source_code])]);
  for (const [path, s] of Object.entries(input.sources)) if (shown.get(path) !== s.content) bad.push(`other source for ${path}`);
  return bad;
};

const verify = async (label, at, name, args) => {
  let bad = problems(await lookup(at), name, args), said = "published already";
  if (bad.length) {
    const form = new FormData();
    form.set("compiler_version", COMPILER);
    form.set("contract_name", `src/${name}.sol:${name}`);
    form.set("autodetect_constructor_args", "false");
    form.set("constructor_args", args);
    form.set("license_type", "mit");
    form.set("files[0]", new Blob([fs.readFileSync(`${std}/${name}.json`)], { type: "application/json" }), `${name}.json`);
    const r = await fetch(`${API}/${at}/verification/via/standard-input`, { method: "POST", body: form });
    said = `${r.status} ${(await r.text()).slice(0, 200)}`;
    for (let i = 0; i < 60 && bad.length && r.ok; i++) { await wait(5000); bad = problems(await lookup(at), name, args); }
  }
  const c = await lookup(at);
  console.log(`${bad.length ? "FAILED  " : "ok      "} ${label} ${at}: ${bad.length ? bad.join("; ") + " | " + said : said === "published already" ? said : "published"}${c.is_verified ? `, ${c.is_fully_verified ? "full" : "partial"} match` : ""}`);
  return !bad.length;
};

(async () => {
  if (BigInt(await call("eth_chainId", [])) !== 81630n) throw new Error("the RPC is on another chain");
  const d = read(deployFile), jobs = [];
  const created = async (label, at, name, tx) => {
    const code = read(`${out}/${name}.sol/${name}.json`).bytecode.object, input = (await call("eth_getTransactionByHash", [tx])).input;
    if (!input.startsWith(code)) throw new Error(`${label} ${at} wasn't created with this source`);
    jobs.push([label, at, name, input.slice(code.length)]);
  };
  for (const [part, name] of Object.entries({ rpcs: "SvmBridgeRpcs", sets: "SvmBridgeSets", fees: "SvmBridgeFees", custody: "SvmBridgeCustody", tokens: "SvmBridgeTokens", votes: "SvmBridgeVotes", hub: "SvmBridgeHub" })) {
    await created(`${name} code`, d.code[part], name, d.created[`${part} code`]);
    await created(name, part === "tokens" ? d.token_list : d[part], "BridgeProxy", d.created[part]);
  }
  // the tokens from BNB Chain: made by SvmBridgeTokens (event TokenListed: asset, svmToken, remoteToken), so their arguments come from the tokens themselves
  const logs = (await call("eth_getTransactionReceipt", [d.created.tokens])).logs;
  for (const [i, t] of read(configFile).tokens.entries()) {
    if (!t.chain_id) continue; // at home on SteemVM, not ours
    const row = logs.find((l) => l.topics.length === 2 && BigInt(l.topics[1]) === BigInt(i) && l.data.length === 130 && l.data.slice(90).toLowerCase() === d.tokens[i].slice(2).toLowerCase());
    if (!row) throw new Error(`token ${i} isn't in the list`);
    const at = "0x" + row.data.slice(26, 66);
    const name = await text(at, "0x06fdde03"), symbol = await text(at, "0x95d89b41"), decimals = await call("eth_call", [{ to: at, data: "0x313ce567" }, "latest"]);
    const a = encodeString(name), b = encodeString(symbol);
    jobs.push([symbol, at, "WrappedToken", word(96) + word(96 + a.length / 2) + word(decimals) + a + b]);
  }
  let good = true;
  const todo = jobs.filter((j) => !only || j[0] === only);
  if (!todo.length) throw new Error("nothing with that label");
  await Promise.all([1, 2, 3].map(async () => { for (let j; (j = todo.shift());) good = (await verify(...j).catch((e) => (console.log(`FAILED   ${j[0]} ${j[1]}: ${e.message}`), false))) && good; }));
  if (!good) process.exit(1);
})().catch((e) => { console.error("stopped:", e.message); process.exit(1); });
