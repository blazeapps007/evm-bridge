"""Breaks one check at a time and runs the matching proof, to show the proofs can fail. Each line must say FAIL."""
import subprocess, re, shutil
W='/w/contracts/evm-bridge'; O='/repo/audit/raw/halmos-teeth.txt'
CASES=[
 ('BridgeMinter.sol','if (sig.index < next || sig.index >= set.signers.length)','if (sig.index >= set.signers.length)','MinterHalmos','check_pauseNeeds6700_2sigs',35),
 ('lib/BridgeTypes.sol','THRESHOLD = 7_500','THRESHOLD = 7_499','MinterHalmos','check_deliverNeeds7500_2sigs',35),
 ('BridgeMinter.sol','if (BridgeTypes.setHash(set) != setHash) revert WrongSet();','','MinterHalmos','check_wrongSetRefused',35),
 ('SvmBridgeCustody.sol','if (_net[asset].sum() > int256(dailyLimitOf(asset))) revert DailyLimitExceeded();','','CustodyHalmos','check_releaseSteem',26),
 ('SvmBridgeCustody.sol','at += raiseDelay;','at += raiseDelay - 1;','CustodyHalmos','check_setCapNeverEarly',26),
 ('SvmBridgeCustody.sol','function payFee(address to, uint256 amount) external onlyController nonReentrant','function payFee(address to, uint256 amount) external nonReentrant','CustodyHalmos','check_onlyControllerActs',26),
 ('SvmBridgeCustody.sol','(l.nextCap, l.nextDailyLimit, l.capAt, l.dailyLimitAt) = (0, 0, 0, 0);','','CustodyFlowHalmos','check_cancelRaises',26),
 ('WrappedToken.sol','function mint(address to, uint256 amount) external onlyMinter','function mint(address to, uint256 amount) external','WrappedHalmos','check_onlyMinterChangesSupply',4),
 ('lib/RollingNet.sol','i <= 24','i < 24','CustodyFlowHalmos','check_tokenLimitNextDay',26),
 ('lib/RollingNet.sol','i <= 24','i < 24','RollingHalmos','check_twoAdds',26),
]
shutil.copy('/repo/contracts/evm-bridge/test/audit/Halmos.t.sol',W+'/test/audit/Halmos.t.sol')
for f,a,b,c,t,l in CASES:
    p=f'{W}/src/{f}'; s=open(p).read(); assert a in s,(f,a)
    open(p,'w').write(s.replace(a,b))
    try:
        r=subprocess.run(['halmos','--no-status','--contract',c,'--match-test',f'^{t}\\(','--loop',str(l),'--solver-timeout-assertion','60000'],cwd=W,capture_output=True,text=True,timeout=240)
        o=re.sub(r'\x1b\[[0-9;]*m','',r.stdout+r.stderr); m=re.findall(r'\[(PASS|FAIL|ERROR|TIMEOUT)\] '+t,o); res=m[0] if m else 'no result '+o[-300:]
    except subprocess.TimeoutExpired: res='timeout'
    open(p,'w').write(s)
    open(O,'a').write(f'{res:8} {c}.{t}  with {f}: "{a}" -> "{b}"\n')
