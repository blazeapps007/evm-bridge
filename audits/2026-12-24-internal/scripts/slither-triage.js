// raw/slither-triage.md: a verdict and a reason for each result in raw/slither.json. node slither-triage.js <raw dir>
const {execFileSync}=require('child_process'),fs=require('fs'),R=process.argv[2];
const rows=execFileSync('node',[__dirname+'/slither-list.js',R+'/slither.json']).toString().trim().split('\n').map(l=>l.split('|'));
const FP='False positive',AC='Accepted';
const V={
0:[FP,'`from` is always `msg.sender` of BridgeMinter.depositTokens; only the minter can call lock'],
1:[FP,'`from` is always `msg.sender` of SvmBridgeHub.bridgeOut; only the hub can call lock'],
2:[FP,'"no stake" is meant exactly; stake comes from the staking precompile, not from a balance'],
3:[FP,'compares a hash with zero'],4:[FP,'compares the kind of a vote'],5:[FP,'zero means "never reported"'],6:[FP,'compares the kind of a vote'],
7:[FP,'callees are the bridge\'s own sets and fee book, which call nothing else; `w.delivered` is written before the credit'],
8:[FP,'callee is the bridge\'s own vault, which creates a token of fixed code; signatures and nonce are used up first, and addToken is nonReentrant'],
9:[FP,'callee is the wrapped token created one line above; `listed` and `_pairs` stop a second listing'],
10:[FP,'`a.carried` is set in votes before tokens and custody are called; both call no foreign contract here'],
11:[FP,'inside the proxy\'s constructor; callees are custody and new wrapped tokens'],
26:[FP,'the set hash isn\'t needed there'],27:[AC,'`nextKey` ignored: at most 500 bonded validators are read. Known from the first audit (I-3); SteemVM has 13'],
28:[FP,'the set hash isn\'t needed there'],29:[FP,'the set hash isn\'t needed there'],
30:[AC,'deployment parameter; without it only the way out by chain upgrade is missing'],31:[AC,'deployment parameter; hub.init checks tokens.hub()'],
32:[AC,'deployment parameter; hub.init checks custody.controller()'],33:[AC,'deployment parameter; a wrong one gives wrong predicted token addresses, visible at once'],
34:[AC,'deployment parameter; hub.init checks rpcs.hub()'],35:[AC,'zero on purpose on BNB: mayUpgrade refuses the zero address'],36:[AC,'deployment parameter; hub.init checks votes.hub()'],
37:[AC,'gov only (chain upgrade); zero would stop the hub until gov sets it again'],38:[AC,'deployment parameter; hub.init checks sets.hub()'],
40:[AC,'deployment only: 3 tokens'],41:[AC,'view; at most 50 tokens (MAX_TOKENS)'],44:[AC,'view; at most 50 tokens (MAX_TOKENS)'],47:[AC,'deployment only'],
48:[AC,'one token per listing'],49:[AC,'view `listed()`: at most 50 tokens at 200,000 gas each. In a transfer it is one call'],53:[AC,'one call per description'],60:[AC,'one call per listing'],
66:[FP,'the id comes from the call itself, so the record can only be written after it; the hub is nonReentrant'],
67:[FP,'as 8'],68:[FP,'votes.take marks the vote as used before anything else happens'],69:[FP,'as 9'],
85:[FP,'loop counter and stake, no time'],87:[FP,'loop counter, no time'],89:[FP,'takes the later of two stored times, no comparison with now'],94:[FP,'loop counter, no time'],96:[FP,'loop counter and weights, no time'],
99:[FP,'kind of a vote, no time'],102:[FP,'vote number, no time'],105:[FP,'loop counter, no time'],106:[FP,'hash against zero, no time'],109:[FP,'loop counter, no time'],111:[FP,'vote number; the time is in isOpen'],113:[FP,'addresses, no time'],
91:[AC,'a price is used for a day; the proposer of a SteemVM block can move that by seconds'],
114:[AC,'`mstore(array, n)` only shortens arrays that were allocated longer; checked by hand: n <= vals.length + current.length'],
115:[AC,'a plain call that ignores the answer, so a long answer costs nothing; the result is checked by all three callers; Halmos: check_claim, check_payFee, check_releaseSteem'],
116:[AC,'style; covered by the vectors and the exhaustive tests of the first audit'],117:[AC,'style: one branch per kind of vote'],118:[AC,'style: one branch per kind of vote'],
119:[FP,'on purpose: `next` may be anything, and the length and value of the answer are checked. An answer that is too long only costs the caller gas'],
120:[FP,'on purpose: the price may be missing. Gas is capped, and result, length and age are checked'],
121:[AC,'style: IActiveWeight is a small view of SvmBridgeSets'],122:[FP,'compiler-made creation code'],123:[AC,'gas only; at most 50 assets'],
};
for(let i=12;i<=25;i++)V[i]=[FP,'starts at zero on purpose'];
for(let i=39;i<=65;i++)V[i]=V[i]||[AC,/stakesNow/.test(rows[i][4])?'one staking call for each member of the active set':'the caller chooses the length of the batch; the callee is a contract of the bridge'];
for(let i=70;i<=81;i++)V[i]=[FP,'only the order of events; callees are contracts of the bridge'];
for(let i=82;i<=113;i++)V[i]=V[i]||[AC,'a wait or lifetime of hours or days; a block proposer can move the time by seconds'];
const out=['| # | Detector | Impact | Where | Verdict | Reason |','|---|---|---|---|---|---|'],n={};
rows.forEach((r,i)=>{if(!V[i])throw Error('no verdict '+i);n[V[i][0]]=(n[V[i][0]]||0)+1;out.push(`| ${i} | ${r[1]} | ${r[2]} | ${r[3]} ${r[4]} | ${V[i][0]} | ${V[i][1]} |`)});
fs.writeFileSync(R+'/slither-triage.md',out.join('\n')+'\n');console.log(rows.length,n);
