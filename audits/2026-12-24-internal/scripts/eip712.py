# Independent check of oracle/evmbridge/vectors.json: hashes built from the text of SPEC section 10, not from the contracts.
import json, subprocess
def cast(*a): return subprocess.run(["cast",*a],capture_output=True,text=True,check=True).stdout.strip()
def k(h): return cast("keccak",h)
def kt(s): return k("0x"+s.encode().hex())
def w(x): 
    if isinstance(x,str): x=int(x,16)
    return x.to_bytes(32,"big").hex()
j=json.load(open("/repo/oracle/evmbridge/vectors.json")); d=j["digests"]
n=lambda x:int(x,0) if isinstance(x,str) else int(x)
dom=k("0x"+w(kt("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"))+w(kt("SteemVM Bridge"))+w(kt("1"))+w(n(d["remoteChainId"]))+w(d["minter"]))
dig=lambda s:k("0x1901"+dom[2:]+s[2:])
deliver=dig(k("0x"+w(kt("Deliver(uint256 id,uint32 asset,address to,uint256 amount)"))+w(n(d["id"]))+w(n(d["asset"]))+w(d["to"])+w(n(d["amount"]))))
action=dig(k("0x"+w(kt("Action(uint256 nonce,uint8 kind,address target,uint256 value)"))+w(n(d["nonce"]))+w(n(d["kind"]))+w(1)+w(n(d["amount"]))))
st=dig(k("0x"+w(kt("UpdateValidatorSet(uint64 nonce,address[] signers,uint16[] weights)"))+w(n(d["nonce"]))+k("0x"+"".join(w(a) for a in d["setSigners"]))[2:]+k("0x"+"".join(w(n(a)) for a in d["setWeights"]))[2:]))
t=j["token"]
def s(x):
    b=x.encode(); return w(len(b))+b.hex().ljust((len(b)+31)//32*64,"0")
nm,sy=s(t["name"]),s(t["symbol"])
tok=k("0x"+w(32)+w(n(t["chainId"]))+w(t["token"])+w(n(t["decimals"]))+w(256)+w(256+len(nm)//2)+w(n(t["cap"]))+w(n(t["dailyLimit"]))+w(n(t["minAmount"]))+nm+sy)
for name,a,b in [("deliver",deliver,d["deliverDigest"]),("action",action,d["actionDigest"]),("set",st,d["setDigest"]),("token",tok,t["hash"])]:
    print(name, "ok" if a.lower()==b.lower() else "DIFFERS", a)
