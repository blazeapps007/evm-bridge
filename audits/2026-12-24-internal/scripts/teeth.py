"""Plants one bug at a time in a copy and runs the matching proof, to show that the proof can fail. Every line must say FAIL.
teeth.py <outfile> <seconds> [only these numbers]   (run after halmos-run.sh made the copy at $H)"""
import os,re,subprocess,sys,shutil
H=os.environ.get('H','/h2'); W=H+'t/contracts/evm-bridge'
if not os.path.exists(W): shutil.copytree(H,H+'t',symlinks=True)
shutil.rmtree(W+'/src'); shutil.copytree('/repo/contracts/evm-bridge/src',W+'/src')
shutil.copy('/repo/contracts/evm-bridge/test/audit/Formal.t.sol',W+'/test/audit/')
P,U,M,V,F,K,C,B='BridgeProxy.sol','Upgradable.sol','BridgeMinter.sol','SvmBridgeVotes.sol','SvmBridgeFees.sol','SvmBridgeTokens.sol','SvmBridgeCustody.sol','lib/BridgeTypes.sol'
READY='if (n.readyAt == 0 || block.timestamp < n.readyAt) revert NotReady();\n        '
G=['--storage-layout','generic']
CASES=[
(P,'if (!mayUpgrade(msg.sender)) revert NotUpgrader();','','ProxyHalmos','check_upgradeCodeIsExact'),
(F,'        _payee[msg.sender] = payee;\n','        _payee[msg.sender] = payee;\n        assembly { sstore(0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc, payee) }\n','ProxyHalmos','check_strangersCantChangeTheCode_behind'),
(P,' || who == _gov','','ProxyHalmos','check_mayUpgradeIsExact'),
(P,'if (!acceptsCode(next)) revert BadCode();','','ProxyHalmos','check_upgradeCodeIsExact'),
(U,'function onUpgrade() external virtual {}','function onUpgrade() external virtual { assembly { sstore(5, 1) } }','ProxyHalmos','check_upgradeKeepsEverySlot',G),
(F,'uint256 messengerFee_) external initializer','uint256 messengerFee_) external','InitHalmos','check_initOnlyOnce_small'),
(M,'    ) external initializer','    ) external','InitHalmos','check_initOnlyOnce_large'),
(U,'_disableInitializers();','','InitHalmos','check_codeItselfNeverSetUp'),
(F,'        _payee[msg.sender] = payee;\n','        _payee[msg.sender] = payee;\n        _disableInitializers();\n','InitHalmos','check_nothingResetsIt_fees'),
(M,READY+'delete nextUpgrade;','if (n.readyAt == 0) revert NotReady();\n        delete nextUpgrade;','QueueHalmos','check_applyUpgradeNeverEarly'),
(M,'if (BridgeTypes.timeOf(nonce) <= pausedAt) revert Expired();\n        _action','_action','QueueHalmos','check_queueUpgradeWaits'),
(M,'        delete nextUpgrade;\n        paused = true;','        paused = true;','QueueHalmos','check_pauseDeletesBoth'),
(M,'        delete nextSet;\n        delete nextUpgrade;\n        paused','        delete nextUpgrade;\n        paused','QueueHalmos','check_pauseDeletesBoth'),
(M,'PAUSE_LIFETIME = 2 days','PAUSE_LIFETIME = 3 days','QueueHalmos','check_pauseDeletesBoth'),
(M,READY+'delete nextSet;','if (n.readyAt == 0) revert NotReady();\n        delete nextSet;','QueueHalmos','check_applySetNeverEarly'),
(M,'if (nextSet.readyAt != 0) revert AlreadyQueued();','','QueueHalmos','check_firstQueuedSetStays'),
(M,'if (BridgeTypes.timeOf(nonce) <= pausedAt) revert Expired();\n            queued','queued','QueueHalmos','check_queueSetting'),
(M,'if (nonce <= lastNonce[group])','if (nonce < lastNonce[group])','QueueHalmos','check_queueSetting'),
(M,'ACTION_LIFETIME = 14 days','ACTION_LIFETIME = 15 days','QueueHalmos','check_queueSetting'),
(M,'pausedAt >= q.queuedAt','pausedAt > q.queuedAt','QueueHalmos','check_applyRaiseNeverEarly'),
(M,'if (pauseNonce < lastPause() || ','if (','QueueHalmos','check_unpause'),
(M,'block.timestamp >= pausedAt + unpauseDelay','block.timestamp + 1 >= pausedAt + unpauseDelay','QueueHalmos','check_unpause'),
(M,'function applySet() external onlyMessenger','function applySet() external','QueueHalmos','check_strangersCantTouchTheQueue'),
(V,'a.passedAt + upgradeDelay','a.passedAt + upgradeDelay - 1','VotesHalmos','check_localUpgradeNeverEarly'),
(V,'a.createdAt <= IHubState(hub).pausedAt()','a.createdAt < IHubState(hub).pausedAt()','VotesHalmos','check_pauseEndsUpgradesAndRaises'),
(V,'        _latest[_group(kind, target, value)] = number;\n','','VotesHalmos','check_cancelStopsTheOlderUpgrade'),
(V,'if (number > _latest[group]) _latest[group] = number;','group;','VotesHalmos','check_carriedStopsTheOlder'),
(V,'a.passedAt + raiseDelay','a.passedAt','VotesHalmos','check_takeRules'),
(V,'PAUSE_VOTE_LIFETIME = 1 days','PAUSE_VOTE_LIFETIME = 2 days','VotesHalmos','check_signingWindow'),
(V,'if (a.passedAt != 0) return false;','','VotesHalmos','check_passOnce'),
(B,'(time << 32) | number','(time << 31) | number','VotesHalmos','check_noncesIncrease'),
(F,'bridgeFee - toTreasury - toValidators','bridgeFee - toTreasury','FeesHalmos','check_partsAddUp'),
(F,'            left -= part;\n','            left -= part / 2;\n','FeesHalmos','check_splitNeverGivesMore'),
(F,'        owed[account][asset] = 0;\n','','FeesHalmos','check_takeOnce'),
(F,'if (forMessenger < messengerFee)','if (forMessenger <= messengerFee)','FeesHalmos','check_chargeFloor'),
(F,'return (amount - bridgeFee,','return (amount,','FeesHalmos','check_quoteAddsUp'),
(F,'below * 2 >= total','below >= total','FeesHalmos','check_middle'),
(F,'function setBridgeFee(uint256 bps) external onlyHub','function setBridgeFee(uint256 bps) external','FeesHalmos','check_onlyHubBooks'),
(F,'        _credit(treasury, asset, toTreasury);\n','        _credit(treasury, asset, toTreasury + 1);\n','FeesInCustodyHalmos','check_everyFeeIsThere'),
(K,'Math.ceilDiv(minUsd * 1e18 * 10 ** _rows[asset].info.decimals, price * p.rate)','(minUsd * 1e18 * 10 ** _rows[asset].info.decimals) / (price * p.rate)','MinimumHalmos','check_worthConcretePrices'),
(K,'if (rate > BridgeTypes.MAX_AMOUNT || ','if (','MinimumHalmos','check_minimumNeverReverts'),
(K,'block.timestamp - at > PRICE_LIFETIME','block.timestamp - at >= PRICE_LIFETIME','MinimumHalmos','check_staleRule'),
(K,'PRICE_LIFETIME = 1 days','PRICE_LIFETIME = 2 days','MinimumHalmos','check_noPriceFixedMinimum'),
(K,'if (amount < least)','if (amount + 1 < least)','MinimumHalmos','check_checkOut'),
(C,'int256(dailyLimitOf(asset))','int256(int128(uint128(dailyLimitOf(asset))))','NoneHalmos','check_noneNeverBlocks'),
(C,'if (locked[asset] + amount > capOf(asset)) revert CapExceeded();','','NoneHalmos','check_noneIsMaxAmount'),
(C,'at += raiseDelay;\n            (l.nextDailyLimit','at += raiseDelay - 1;\n            (l.nextDailyLimit','NoneHalmos','check_noneAfterALimit'),
(C,'        if (amount == 0) revert BadAmount();\n','','NoneHalmos','check_refusedThenClaimed'),
(C,'        unclaimed[msg.sender] = 0;\n','','NoneHalmos','check_claimCantBeReentered'),
(C,'if (!_send(to, amount, gasleft())) revert TransferFailed();','_send(to, amount, gasleft());','NoneHalmos','check_failedClaimKeepsIt'),
]
out,secs,only=sys.argv[1],int(sys.argv[2]),[int(x) for x in sys.argv[3:]]
for i,case in enumerate(CASES,1):
    if only and i not in only: continue
    f,a,b,c,t=case[:5]; extra=case[5] if len(case)>5 else []
    p=f'{W}/src/{f}'; s=open(p).read(); assert s.count(a)>=1,(i,f,a)
    open(p,'w').write(s.replace(a,b,1))
    try:
        r=subprocess.run(['timeout','-k','5',str(secs),'halmos','--no-status','--contract',c,'--match-test',f'^{t}\\(','--loop','40','--solver-timeout-assertion','0','--solver-threads','3',*extra],cwd=W,capture_output=True,text=True)
        o=re.sub(r'\x1b\[[0-9;]*m','',r.stdout+r.stderr); m=re.findall(r'\[(PASS|FAIL|ERROR|TIMEOUT)\] '+t,o)
        res=m[0] if m else f'NO ANSWER ({r.returncode}) '+(re.findall(r'Error.*',o) or [''])[0][:200]
        if res=='FAIL' and 'Counterexample' not in o: res='FAIL?'
    finally:
        open(p,'w').write(s)
        for q in os.listdir('/proc'): # a stopped halmos leaves its solvers running
            try:
                if q.isdigit() and re.search('yices.*/tmp/'+t+'-',open(f'/proc/{q}/cmdline').read()): os.kill(int(q),9)
            except OSError: pass
    j=lambda x:' '.join(x.split()) or '(removed)'
    open(out,'a').write(f'{i:2} {res:6} {c}.{t} | {f}: `{j(a)[:110]}` -> `{j(b)[:110]}`\n')
open(out,'a').write('ALLDONE\n')
