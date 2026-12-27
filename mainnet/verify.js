// Publishes the source of the bridge's contracts on BscScan (Etherscan API V2). Run it through launch.sh.
//   node verify.js <chain id> <deploy.json> <config.json> <folder with the standard JSON inputs> <forge's out folder> <rpc>
// The API key comes from ETHERSCAN_API_KEY and is never printed.
const fs = require("fs");
const [chain, deployFile, configFile, std, out, rpc] = process.argv.slice(2);
const key = process.env.ETHERSCAN_API_KEY;
if (!key) throw new Error("ETHERSCAN_API_KEY is missing");
const API = "https://api.etherscan.io/v2/api";
const COMPILER = "v0.8.28+commit.7893614a";
const read = (f) => JSON.parse(fs.readFileSync(f, "utf8"));
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

const call = async (method, params) => {
  const r = await fetch(rpc, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }) });
  const j = await r.json();
  if (j.error || j.result === null) throw new Error(`${method}: ${JSON.stringify(j.error || "nothing found")}`);
  return j.result;
};
let last = 0; // free keys may make 3 requests a second
const ask = async (get, post) => {
  await wait(Math.max(0, last + 400 - Date.now()));
  last = Date.now();
  const q = new URLSearchParams({ chainid: chain, module: "contract", ...get, apikey: key });
  const r = await fetch(`${API}?${q}`, post && { method: "POST", headers: { "content-type": "application/x-www-form-urlencoded" }, body: new URLSearchParams(post) });
  const text = await r.text();
  try { return JSON.parse(text); } catch { throw new Error(`the API answered ${r.status}: ${text.slice(0, 200)}`); }
};
const settle = async (action, guid) => {
  for (let i = 0; i < 40; i++) {
    await wait(5000);
    const a = await ask({ action, guid });
    if (!/pending|in progress/i.test(a.result)) return a.result;
  }
  return "still pending";
};

const word = (n) => BigInt(n).toString(16).padStart(64, "0");
const encodeString = (s) => { const h = Buffer.from(s).toString("hex"); return word(h.length / 2) + h.padEnd(Math.ceil(h.length / 64) * 64, "0"); };
const text = async (at, data) => { const h = (await call("eth_call", [{ to: at, data }, "latest"])).slice(2); return Buffer.from(h.slice(128, 128 + 2 * parseInt(h.slice(64, 128), 16)), "hex").toString(); };

const verify = async (label, at, name, args) => {
  const source = await ask({ action: "getsourcecode", address: at });
  if (source.result?.[0]?.SourceCode) return console.log(`ok       ${label} ${at}: published already`), true;
  let a;
  for (let i = 0; i < 12; i++) { // BscScan needs a moment to see a new contract
    a = await ask({ action: "verifysourcecode" }, { contractaddress: at, sourceCode: fs.readFileSync(`${std}/${name}.json`, "utf8"), codeformat: "solidity-standard-json-input",
      contractname: `src/${name}.sol:${name}`, compilerversion: COMPILER, licenseType: "3", constructorArguments: args, constructorArguements: args });
    if (!/unable to locate/i.test(a.result)) break;
    await wait(10000);
  }
  const result = a.status === "1" ? await settle("checkverifystatus", a.result) : a.result;
  const good = /pass|already verified/i.test(result);
  console.log(`${good ? "ok      " : "FAILED  "} ${label} ${at}: ${result}`);
  return good;
};

(async () => {
  if (BigInt(await call("eth_chainId", [])) !== BigInt(chain)) throw new Error("the RPC is on another chain");
  const d = read(deployFile), tokens = read(configFile).tokens;
  let good = true;
  const created = async (label, at, name, tx) => {
    const code = read(`${out}/${name}.sol/${name}.json`).bytecode.object;
    const input = (await call("eth_getTransactionByHash", [tx])).input;
    if (!input.startsWith(code)) { console.log(`FAILED   ${label} ${at}: it wasn't created with this source`); return false; }
    return verify(label, at, name, input.slice(code.length));
  };
  for (const [part, name] of [["minter", "BridgeMinter"], ["vault", "BridgeVault"]]) {
    good = (await created(`${name} code`, d.code[part], name, d.created[`${part} code`])) && good;
    if (!(await created(`${name}`, d[part], "BridgeProxy", d.created[part]))) { good = false; continue; }
    const a = await ask({ action: "verifyproxycontract" }, { address: d[part], expectedimplementation: d.code[part] });
    const r = a.status === "1" ? await settle("checkproxyverification", a.result) : a.result;
    console.log(`         ${name} as a proxy: ${r}`);
  }
  for (const [i, t] of tokens.entries()) {
    if (t.chain_id) continue; // at home on BNB Chain, not ours
    const at = d.tokens[i], name = await text(at, "0x06fdde03"), symbol = await text(at, "0x95d89b41");
    const a = encodeString(name), b = encodeString(symbol);
    good = (await verify(symbol, at, "WrappedToken", word(96) + word(96 + a.length / 2) + word(t.decimals) + a + b)) && good;
  }
  if (!good) process.exit(1);
})().catch((e) => { console.error("stopped:", e.message.replaceAll(key, "<key>")); process.exit(1); });
