'forge clean' running (wd: /sl/contracts/evm-bridge)
'forge config --json' running
'forge build --build-info --deny never --skip ./test/** ./script/** --force' running (wd: /sl/contracts/evm-bridge)
**THIS CHECKLIST IS NOT COMPLETE**. Use `--show-ignored-findings` to show all the results.
Summary
 - [arbitrary-send-erc20](#arbitrary-send-erc20) (2 results) (High)
 - [incorrect-equality](#incorrect-equality) (5 results) (Medium)
 - [reentrancy-no-eth](#reentrancy-no-eth) (5 results) (Medium)
 - [uninitialized-local](#uninitialized-local) (14 results) (Medium)
 - [unused-return](#unused-return) (4 results) (Medium)
 - [missing-zero-check](#missing-zero-check) (9 results) (Low)
 - [calls-loop](#calls-loop) (27 results) (Low)
 - [reentrancy-benign](#reentrancy-benign) (4 results) (Low)
 - [reentrancy-events](#reentrancy-events) (12 results) (Low)
 - [timestamp](#timestamp) (32 results) (Low)
 - [assembly](#assembly) (2 results) (Informational)
 - [cyclomatic-complexity](#cyclomatic-complexity) (3 results) (Informational)
 - [low-level-calls](#low-level-calls) (2 results) (Informational)
 - [missing-inheritance](#missing-inheritance) (1 results) (Informational)
 - [too-many-digits](#too-many-digits) (1 results) (Informational)
 - [cache-array-length](#cache-array-length) (1 results) (Optimization)
## arbitrary-send-erc20
Impact: High
Confidence: High
 - [ ] ID-0
[BridgeVault.lock(address,address,uint256)](src/BridgeVault.sol#L40-L45) uses arbitrary from in transferFrom: [IERC20(token).safeTransferFrom(from,address(this),amount)](src/BridgeVault.sol#L43)

src/BridgeVault.sol#L40-L45


 - [ ] ID-1
[SvmBridgeCustody.lock(uint32,address,uint256,uint256,uint256)](src/SvmBridgeCustody.sol#L113-L143) uses arbitrary from in transferFrom: [token.safeTransferFrom(from,address(this),total)](src/SvmBridgeCustody.sol#L136)

src/SvmBridgeCustody.sol#L113-L143


## incorrect-equality
Impact: Medium
Confidence: High
 - [ ] ID-2
[SvmBridgeSets.stakesNow()](src/SvmBridgeSets.sol#L173-L207) uses a dangerous strict equality:
	- [! v.jailed || v.tokens == 0](src/SvmBridgeSets.sol#L193)

src/SvmBridgeSets.sol#L173-L207


 - [ ] ID-3
[SvmBridgeSets.updateNeeded()](src/SvmBridgeSets.sol#L164-L169) uses a dangerous strict equality:
	- [activeHash == 0](src/SvmBridgeSets.sol#L165)

src/SvmBridgeSets.sol#L164-L169


 - [ ] ID-4
[SvmBridgeVotes.pass(uint256)](src/SvmBridgeVotes.sol#L125-L136) uses a dangerous strict equality:
	- [a.kind == BridgeTypes.PAUSE](src/SvmBridgeVotes.sol#L129)

src/SvmBridgeVotes.sol#L125-L136


 - [ ] ID-5
[SvmBridgeFees._middle(SvmBridgeSets.SetData)](src/SvmBridgeFees.sol#L195-L214) uses a dangerous strict equality:
	- [r.at == 0 || block.timestamp > r.at + REPORT_LIFETIME](src/SvmBridgeFees.sol#L201)

src/SvmBridgeFees.sol#L195-L214


 - [ ] ID-6
[SvmBridgeVotes.pass(uint256)](src/SvmBridgeVotes.sol#L125-L136) uses a dangerous strict equality:
	- [a.kind == BridgeTypes.UNPAUSE](src/SvmBridgeVotes.sol#L132)

src/SvmBridgeVotes.sol#L125-L136


## reentrancy-no-eth
Impact: Medium
Confidence: Medium
 - [ ] ID-7
Reentrancy in [SvmBridgeHub.confirmDeliveries(SvmBridgeHub.CarriedFact[])](src/SvmBridgeHub.sol#L357-L370):
	External calls:
	- [feeBook.deliveredBy(f.messenger,w.asset,w.bridgeFee,w.fee)](src/SvmBridgeHub.sol#L367)
	State variables written after the call(s):
	- [! _confirm(keccak256(bytes)(abi.encode(delivery,f)))](src/SvmBridgeHub.sol#L364)
		- [t.voted[msg.sender] = true](src/SvmBridgeHub.sol#L543)
		- [t.voters.push(msg.sender)](src/SvmBridgeHub.sol#L544)
		- [t.weight += weight](src/SvmBridgeHub.sol#L545)
		- [t.setHash = active](src/SvmBridgeHub.sol#L548)
		- [t.weight = uint16(_count(t,active))](src/SvmBridgeHub.sol#L549)
		- [t.reachedAt = uint64(block.timestamp)](src/SvmBridgeHub.sol#L552)
	[SvmBridgeHub._tally](src/SvmBridgeHub.sol#L116) can be used in cross function reentrancies:
	- [SvmBridgeHub._confirm(bytes32)](src/SvmBridgeHub.sol#L556-L559)
	- [SvmBridgeHub._sign(bytes32,BridgeTypes.Sig)](src/SvmBridgeHub.sol#L563-L572)
	- [SvmBridgeHub.applyVote(uint256)](src/SvmBridgeHub.sol#L288-L328)
	- [SvmBridgeHub.confirmSetUpdate(bytes32,address)](src/SvmBridgeHub.sol#L393-L403)
	- [SvmBridgeHub.hasVoted(bytes32,address)](src/SvmBridgeHub.sol#L507-L509)
	- [SvmBridgeHub.signAction(uint256,BridgeTypes.Sig)](src/SvmBridgeHub.sol#L271-L285)
	- [SvmBridgeHub.signaturesOf(bytes32)](src/SvmBridgeHub.sol#L492-L504)
	- [w.delivered = true](src/SvmBridgeHub.sol#L365)
	[SvmBridgeHub._withdrawals](src/SvmBridgeHub.sol#L114) can be used in cross function reentrancies:
	- [SvmBridgeHub.confirmDeliveries(SvmBridgeHub.CarriedFact[])](src/SvmBridgeHub.sol#L357-L370)
	- [SvmBridgeHub.signWithdrawals(uint256[],BridgeTypes.Sig[])](src/SvmBridgeHub.sol#L255-L261)
	- [SvmBridgeHub.withdrawal(uint256)](src/SvmBridgeHub.sol#L483-L485)
	- [SvmBridgeHub.withdrawalDigest(uint256)](src/SvmBridgeHub.sol#L470-L473)
	- [w.messenger = f.messenger](src/SvmBridgeHub.sol#L366)
	[SvmBridgeHub._withdrawals](src/SvmBridgeHub.sol#L114) can be used in cross function reentrancies:
	- [SvmBridgeHub.confirmDeliveries(SvmBridgeHub.CarriedFact[])](src/SvmBridgeHub.sol#L357-L370)
	- [SvmBridgeHub.signWithdrawals(uint256[],BridgeTypes.Sig[])](src/SvmBridgeHub.sol#L255-L261)
	- [SvmBridgeHub.withdrawal(uint256)](src/SvmBridgeHub.sol#L483-L485)
	- [SvmBridgeHub.withdrawalDigest(uint256)](src/SvmBridgeHub.sol#L470-L473)

src/SvmBridgeHub.sol#L357-L370


 - [ ] ID-8
Reentrancy in [BridgeMinter._addToken(uint32,BridgeTypes.Token)](src/BridgeMinter.sol#L600-L614):
	External calls:
	- [token = vault.createWrapped(asset,t.name,t.symbol,t.decimals)](src/BridgeMinter.sol#L608)
	State variables written after the call(s):
	- [_store(asset,Asset(token,home,true,address(0),t.cap,t.dailyLimit,t.minAmount))](src/BridgeMinter.sol#L610-L612)
		- [assets[asset] = a](src/BridgeMinter.sol#L623)
	[BridgeMinter.assets](src/BridgeMinter.sol#L142) can be used in cross function reentrancies:
	- [BridgeMinter._addToken(uint32,BridgeTypes.Token)](src/BridgeMinter.sol#L600-L614)
	- [BridgeMinter._applySetting(uint256,uint8,address,uint256)](src/BridgeMinter.sol#L636-L643)
	- [BridgeMinter._asset(uint32)](src/BridgeMinter.sol#L578-L581)
	- [BridgeMinter._store(uint32,BridgeMinter.Asset)](src/BridgeMinter.sol#L616-L625)
	- [BridgeMinter.assetInfo(uint32)](src/BridgeMinter.sol#L490-L492)
	- [BridgeMinter.assets](src/BridgeMinter.sol#L142)
	- [BridgeMinter.snapshot(uint256,uint256,uint256,uint256[])](src/BridgeMinter.sol#L537-L565)
	- [_store(asset,Asset(token,home,true,t.token,t.cap,t.dailyLimit,t.minAmount))](src/BridgeMinter.sol#L610-L612)
		- [assets[asset] = a](src/BridgeMinter.sol#L623)
	[BridgeMinter.assets](src/BridgeMinter.sol#L142) can be used in cross function reentrancies:
	- [BridgeMinter._addToken(uint32,BridgeTypes.Token)](src/BridgeMinter.sol#L600-L614)
	- [BridgeMinter._applySetting(uint256,uint8,address,uint256)](src/BridgeMinter.sol#L636-L643)
	- [BridgeMinter._asset(uint32)](src/BridgeMinter.sol#L578-L581)
	- [BridgeMinter._store(uint32,BridgeMinter.Asset)](src/BridgeMinter.sol#L616-L625)
	- [BridgeMinter.assetInfo(uint32)](src/BridgeMinter.sol#L490-L492)
	- [BridgeMinter.assets](src/BridgeMinter.sol#L142)
	- [BridgeMinter.snapshot(uint256,uint256,uint256,uint256[])](src/BridgeMinter.sol#L537-L565)

src/BridgeMinter.sol#L600-L614


 - [ ] ID-9
Reentrancy in [SvmBridgeTokens._list(uint32)](src/SvmBridgeTokens.sol#L273-L297):
	External calls:
	- [w.setMinter(address(custody))](src/SvmBridgeTokens.sol#L285)
	State variables written after the call(s):
	- [r.remoteToken = t.token](src/SvmBridgeTokens.sol#L288)
	[SvmBridgeTokens._rows](src/SvmBridgeTokens.sol#L60) can be used in cross function reentrancies:
	- [SvmBridgeTokens._describe(BridgeTypes.Token)](src/SvmBridgeTokens.sol#L257-L271)
	- [SvmBridgeTokens._list(uint32)](src/SvmBridgeTokens.sol#L273-L297)
	- [SvmBridgeTokens.canList(uint256,bytes32)](src/SvmBridgeTokens.sol#L216-L220)
	- [SvmBridgeTokens.checkOut(uint32,address,uint256,address)](src/SvmBridgeTokens.sol#L172-L180)
	- [SvmBridgeTokens.count()](src/SvmBridgeTokens.sol#L227-L229)
	- [SvmBridgeTokens.isListed(uint256)](src/SvmBridgeTokens.sol#L211-L213)
	- [SvmBridgeTokens.isOpen(uint32)](src/SvmBridgeTokens.sol#L222-L224)
	- [SvmBridgeTokens.list(uint32)](src/SvmBridgeTokens.sol#L135-L142)
	- [SvmBridgeTokens.listed()](src/SvmBridgeTokens.sol#L236-L241)
	- [SvmBridgeTokens.minimumOf(uint32)](src/SvmBridgeTokens.sol#L184-L193)
	- [SvmBridgeTokens.setMinAmount(uint32,uint256)](src/SvmBridgeTokens.sol#L149-L152)
	- [SvmBridgeTokens.setOpen(uint32,bool)](src/SvmBridgeTokens.sol#L144-L147)
	- [SvmBridgeTokens.token(uint32)](src/SvmBridgeTokens.sol#L231-L233)
	- [SvmBridgeTokens.wrappedAt(uint32)](src/SvmBridgeTokens.sol#L244-L249)
	- [r.svmToken = svmToken](src/SvmBridgeTokens.sol#L290)
	[SvmBridgeTokens._rows](src/SvmBridgeTokens.sol#L60) can be used in cross function reentrancies:
	- [SvmBridgeTokens._describe(BridgeTypes.Token)](src/SvmBridgeTokens.sol#L257-L271)
	- [SvmBridgeTokens._list(uint32)](src/SvmBridgeTokens.sol#L273-L297)
	- [SvmBridgeTokens.canList(uint256,bytes32)](src/SvmBridgeTokens.sol#L216-L220)
	- [SvmBridgeTokens.checkOut(uint32,address,uint256,address)](src/SvmBridgeTokens.sol#L172-L180)
	- [SvmBridgeTokens.count()](src/SvmBridgeTokens.sol#L227-L229)
	- [SvmBridgeTokens.isListed(uint256)](src/SvmBridgeTokens.sol#L211-L213)
	- [SvmBridgeTokens.isOpen(uint32)](src/SvmBridgeTokens.sol#L222-L224)
	- [SvmBridgeTokens.list(uint32)](src/SvmBridgeTokens.sol#L135-L142)
	- [SvmBridgeTokens.listed()](src/SvmBridgeTokens.sol#L236-L241)
	- [SvmBridgeTokens.minimumOf(uint32)](src/SvmBridgeTokens.sol#L184-L193)
	- [SvmBridgeTokens.setMinAmount(uint32,uint256)](src/SvmBridgeTokens.sol#L149-L152)
	- [SvmBridgeTokens.setOpen(uint32,bool)](src/SvmBridgeTokens.sol#L144-L147)
	- [SvmBridgeTokens.token(uint32)](src/SvmBridgeTokens.sol#L231-L233)
	- [SvmBridgeTokens.wrappedAt(uint32)](src/SvmBridgeTokens.sol#L244-L249)
	- [r.minAmount = t.minAmount](src/SvmBridgeTokens.sol#L291)
	[SvmBridgeTokens._rows](src/SvmBridgeTokens.sol#L60) can be used in cross function reentrancies:
	- [SvmBridgeTokens._describe(BridgeTypes.Token)](src/SvmBridgeTokens.sol#L257-L271)
	- [SvmBridgeTokens._list(uint32)](src/SvmBridgeTokens.sol#L273-L297)
	- [SvmBridgeTokens.canList(uint256,bytes32)](src/SvmBridgeTokens.sol#L216-L220)
	- [SvmBridgeTokens.checkOut(uint32,address,uint256,address)](src/SvmBridgeTokens.sol#L172-L180)
	- [SvmBridgeTokens.count()](src/SvmBridgeTokens.sol#L227-L229)
	- [SvmBridgeTokens.isListed(uint256)](src/SvmBridgeTokens.sol#L211-L213)
	- [SvmBridgeTokens.isOpen(uint32)](src/SvmBridgeTokens.sol#L222-L224)
	- [SvmBridgeTokens.list(uint32)](src/SvmBridgeTokens.sol#L135-L142)
	- [SvmBridgeTokens.listed()](src/SvmBridgeTokens.sol#L236-L241)
	- [SvmBridgeTokens.minimumOf(uint32)](src/SvmBridgeTokens.sol#L184-L193)
	- [SvmBridgeTokens.setMinAmount(uint32,uint256)](src/SvmBridgeTokens.sol#L149-L152)
	- [SvmBridgeTokens.setOpen(uint32,bool)](src/SvmBridgeTokens.sol#L144-L147)
	- [SvmBridgeTokens.token(uint32)](src/SvmBridgeTokens.sol#L231-L233)
	- [SvmBridgeTokens.wrappedAt(uint32)](src/SvmBridgeTokens.sol#L244-L249)
	- [r.listed = r.open = true](src/SvmBridgeTokens.sol#L292)
	[SvmBridgeTokens._rows](src/SvmBridgeTokens.sol#L60) can be used in cross function reentrancies:
	- [SvmBridgeTokens._describe(BridgeTypes.Token)](src/SvmBridgeTokens.sol#L257-L271)
	- [SvmBridgeTokens._list(uint32)](src/SvmBridgeTokens.sol#L273-L297)
	- [SvmBridgeTokens.canList(uint256,bytes32)](src/SvmBridgeTokens.sol#L216-L220)
	- [SvmBridgeTokens.checkOut(uint32,address,uint256,address)](src/SvmBridgeTokens.sol#L172-L180)
	- [SvmBridgeTokens.count()](src/SvmBridgeTokens.sol#L227-L229)
	- [SvmBridgeTokens.isListed(uint256)](src/SvmBridgeTokens.sol#L211-L213)
	- [SvmBridgeTokens.isOpen(uint32)](src/SvmBridgeTokens.sol#L222-L224)
	- [SvmBridgeTokens.list(uint32)](src/SvmBridgeTokens.sol#L135-L142)
	- [SvmBridgeTokens.listed()](src/SvmBridgeTokens.sol#L236-L241)
	- [SvmBridgeTokens.minimumOf(uint32)](src/SvmBridgeTokens.sol#L184-L193)
	- [SvmBridgeTokens.setMinAmount(uint32,uint256)](src/SvmBridgeTokens.sol#L149-L152)
	- [SvmBridgeTokens.setOpen(uint32,bool)](src/SvmBridgeTokens.sol#L144-L147)
	- [SvmBridgeTokens.token(uint32)](src/SvmBridgeTokens.sol#L231-L233)
	- [SvmBridgeTokens.wrappedAt(uint32)](src/SvmBridgeTokens.sol#L244-L249)

src/SvmBridgeTokens.sol#L273-L297


 - [ ] ID-10
Reentrancy in [SvmBridgeHub.confirmActions(SvmBridgeHub.CarriedFact[])](src/SvmBridgeHub.sol#L373-L389):
	External calls:
	- [(kind,target) = votes.carry(f.number)](src/SvmBridgeHub.sol#L379)
	- [(token,home,cap,dailyLimit) = tokens.list(asset)](src/SvmBridgeHub.sol#L385)
	- [custody.addAsset(asset,token,home,cap,dailyLimit)](src/SvmBridgeHub.sol#L386)
	State variables written after the call(s):
	- [_messengerCarried(f.number,kind,target)](src/SvmBridgeHub.sol#L382)
		- [r.lastVote = number](src/SvmBridgeHub.sol#L588)
		- [r.status = MessengerStatus.Listed](src/SvmBridgeHub.sol#L590)
		- [r.status = MessengerStatus.None](src/SvmBridgeHub.sol#L590)
	[SvmBridgeHub._messengers](src/SvmBridgeHub.sol#L122) can be used in cross function reentrancies:
	- [SvmBridgeHub._messengerCarried(uint256,uint8,address)](src/SvmBridgeHub.sol#L585-L592)
	- [SvmBridgeHub._startRemoval(address)](src/SvmBridgeHub.sol#L576-L583)
	- [SvmBridgeHub.applyVote(uint256)](src/SvmBridgeHub.sol#L288-L328)
	- [SvmBridgeHub.messengers()](src/SvmBridgeHub.sol#L511-L517)
	- [SvmBridgeHub.registerMessenger()](src/SvmBridgeHub.sol#L420-L432)
	- [SvmBridgeHub.startSetUpdate()](src/SvmBridgeHub.sol#L410-L415)
	- [! _confirm(keccak256(bytes)(abi.encode(action,f)))](src/SvmBridgeHub.sol#L378)
		- [t.voted[msg.sender] = true](src/SvmBridgeHub.sol#L543)
		- [t.voters.push(msg.sender)](src/SvmBridgeHub.sol#L544)
		- [t.weight += weight](src/SvmBridgeHub.sol#L545)
		- [t.setHash = active](src/SvmBridgeHub.sol#L548)
		- [t.weight = uint16(_count(t,active))](src/SvmBridgeHub.sol#L549)
		- [t.reachedAt = uint64(block.timestamp)](src/SvmBridgeHub.sol#L552)
	[SvmBridgeHub._tally](src/SvmBridgeHub.sol#L116) can be used in cross function reentrancies:
	- [SvmBridgeHub._confirm(bytes32)](src/SvmBridgeHub.sol#L556-L559)
	- [SvmBridgeHub._sign(bytes32,BridgeTypes.Sig)](src/SvmBridgeHub.sol#L563-L572)
	- [SvmBridgeHub.applyVote(uint256)](src/SvmBridgeHub.sol#L288-L328)
	- [SvmBridgeHub.confirmSetUpdate(bytes32,address)](src/SvmBridgeHub.sol#L393-L403)
	- [SvmBridgeHub.hasVoted(bytes32,address)](src/SvmBridgeHub.sol#L507-L509)
	- [SvmBridgeHub.signAction(uint256,BridgeTypes.Sig)](src/SvmBridgeHub.sol#L271-L285)
	- [SvmBridgeHub.signaturesOf(bytes32)](src/SvmBridgeHub.sol#L492-L504)

src/SvmBridgeHub.sol#L373-L389


 - [ ] ID-11
Reentrancy in [SvmBridgeTokens.init(address,SvmBridgeCustody,uint64,address,BridgeTypes.Token[],SvmBridgeTokens.PriceRule[],uint256)](src/SvmBridgeTokens.sol#L90-L112):
	External calls:
	- [_list(i)](src/SvmBridgeTokens.sol#L109)
		- [w.setMinter(address(custody))](src/SvmBridgeTokens.sol#L285)
	State variables written after the call(s):
	- [_describe(t)](src/SvmBridgeTokens.sol#L108)
		- [r = _rows.push()](src/SvmBridgeTokens.sol#L268)
	[SvmBridgeTokens._rows](src/SvmBridgeTokens.sol#L60) can be used in cross function reentrancies:
	- [SvmBridgeTokens._describe(BridgeTypes.Token)](src/SvmBridgeTokens.sol#L257-L271)
	- [SvmBridgeTokens._list(uint32)](src/SvmBridgeTokens.sol#L273-L297)
	- [SvmBridgeTokens.canList(uint256,bytes32)](src/SvmBridgeTokens.sol#L216-L220)
	- [SvmBridgeTokens.checkOut(uint32,address,uint256,address)](src/SvmBridgeTokens.sol#L172-L180)
	- [SvmBridgeTokens.count()](src/SvmBridgeTokens.sol#L227-L229)
	- [SvmBridgeTokens.isListed(uint256)](src/SvmBridgeTokens.sol#L211-L213)
	- [SvmBridgeTokens.isOpen(uint32)](src/SvmBridgeTokens.sol#L222-L224)
	- [SvmBridgeTokens.list(uint32)](src/SvmBridgeTokens.sol#L135-L142)
	- [SvmBridgeTokens.listed()](src/SvmBridgeTokens.sol#L236-L241)
	- [SvmBridgeTokens.minimumOf(uint32)](src/SvmBridgeTokens.sol#L184-L193)
	- [SvmBridgeTokens.setMinAmount(uint32,uint256)](src/SvmBridgeTokens.sol#L149-L152)
	- [SvmBridgeTokens.setOpen(uint32,bool)](src/SvmBridgeTokens.sol#L144-L147)
	- [SvmBridgeTokens.token(uint32)](src/SvmBridgeTokens.sol#L231-L233)
	- [SvmBridgeTokens.wrappedAt(uint32)](src/SvmBridgeTokens.sol#L244-L249)
	- [priceRule[i] = rules[i]](src/SvmBridgeTokens.sol#L110)
	[SvmBridgeTokens.priceRule](src/SvmBridgeTokens.sol#L66) can be used in cross function reentrancies:
	- [SvmBridgeTokens._list(uint32)](src/SvmBridgeTokens.sol#L273-L297)
	- [SvmBridgeTokens.init(address,SvmBridgeCustody,uint64,address,BridgeTypes.Token[],SvmBridgeTokens.PriceRule[],uint256)](src/SvmBridgeTokens.sol#L90-L112)
	- [SvmBridgeTokens.minimumOf(uint32)](src/SvmBridgeTokens.sol#L184-L193)
	- [SvmBridgeTokens.priceRule](src/SvmBridgeTokens.sol#L66)
	- [SvmBridgeTokens.setPriceFeed(uint32,bytes32)](src/SvmBridgeTokens.sol#L159-L162)
	- [SvmBridgeTokens.setPriceRate(uint32,uint256)](src/SvmBridgeTokens.sol#L164-L167)

src/SvmBridgeTokens.sol#L90-L112


## uninitialized-local
Impact: Medium
Confidence: Medium
 - [ ] ID-12
[Apportion.weights(address[],uint256[]).best](src/lib/Apportion.sol#L44) is a local variable never initialized

src/lib/Apportion.sol#L44


 - [ ] ID-13
[BridgeMinter._verify(bytes32,BridgeTypes.ValidatorSet,BridgeTypes.Sig[],uint256).weight](src/BridgeMinter.sol#L687) is a local variable never initialized

src/BridgeMinter.sol#L687


 - [ ] ID-14
[SvmBridgeFees._middle(SvmBridgeSets.SetData).n](src/SvmBridgeFees.sol#L198) is a local variable never initialized

src/SvmBridgeFees.sol#L198


 - [ ] ID-15
[SvmBridgeFees.claimable(address,uint32[]).weight](src/SvmBridgeFees.sol#L160) is a local variable never initialized

src/SvmBridgeFees.sol#L160


 - [ ] ID-16
[SvmBridgeSets.start().registered](src/SvmBridgeSets.sol#L90) is a local variable never initialized

src/SvmBridgeSets.sol#L90


 - [ ] ID-17
[Apportion.weights(address[],uint256[]).donor](src/lib/Apportion.sol#L54) is a local variable never initialized

src/lib/Apportion.sol#L54


 - [ ] ID-18
[SvmBridgeSets.start().total](src/SvmBridgeSets.sol#L89) is a local variable never initialized

src/SvmBridgeSets.sol#L89


 - [ ] ID-19
[SvmBridgeRpcs.providersWithout(bytes32).found](src/SvmBridgeRpcs.sol#L95) is a local variable never initialized

src/SvmBridgeRpcs.sol#L95


 - [ ] ID-20
[SvmBridgeFees._middle(SvmBridgeSets.SetData).below](src/SvmBridgeFees.sol#L209) is a local variable never initialized

src/SvmBridgeFees.sol#L209


 - [ ] ID-21
[SvmBridgeSets._parse(string).out](src/SvmBridgeSets.sol#L274) is a local variable never initialized

src/SvmBridgeSets.sol#L274


 - [ ] ID-22
[Apportion.weights(address[],uint256[]).total](src/lib/Apportion.sol#L28) is a local variable never initialized

src/lib/Apportion.sol#L28


 - [ ] ID-23
[BridgeMinter._checkSet(BridgeTypes.ValidatorSet).prev](src/BridgeMinter.sol#L705) is a local variable never initialized

src/BridgeMinter.sol#L705


 - [ ] ID-24
[BridgeMinter._verify(bytes32,BridgeTypes.ValidatorSet,BridgeTypes.Sig[],uint256).next](src/BridgeMinter.sol#L688) is a local variable never initialized

src/BridgeMinter.sol#L688


 - [ ] ID-25
[BridgeMinter._checkSet(BridgeTypes.ValidatorSet).sum](src/BridgeMinter.sol#L704) is a local variable never initialized

src/BridgeMinter.sol#L704


## unused-return
Impact: Medium
Confidence: Medium
 - [ ] ID-26
[SvmBridgeVotes.propose(uint8,address,uint256)](src/SvmBridgeVotes.sol#L103-L114) ignores return value by [(None,weight) = sets.activeWeight(msg.sender)](src/SvmBridgeVotes.sol#L104)

src/SvmBridgeVotes.sol#L103-L114


 - [ ] ID-27
[SvmBridgeSets.stakesNow()](src/SvmBridgeSets.sol#L173-L207) ignores return value by [(vals,None) = STAKING.validators(BOND_STATUS_BONDED,IStaking.PageRequest(,0,500,false,false))](src/SvmBridgeSets.sol#L174-L175)

src/SvmBridgeSets.sol#L173-L207


 - [ ] ID-28
[SvmBridgeTokens.describe(BridgeTypes.Token)](src/SvmBridgeTokens.sol#L122-L130) ignores return value by [(None,weight) = IHubSets(hub).sets().activeWeight(msg.sender)](src/SvmBridgeTokens.sol#L123)

src/SvmBridgeTokens.sol#L122-L130


 - [ ] ID-29
[SvmBridgeHub._isMember(address)](src/SvmBridgeHub.sol#L525-L528) ignores return value by [(None,weight) = sets.activeWeight(signer)](src/SvmBridgeHub.sol#L526)

src/SvmBridgeHub.sol#L525-L528


## missing-zero-check
Impact: Low
Confidence: Medium
 - [ ] ID-30
[SvmBridgeCustody.init(address,address,uint256,address[],uint256[],uint256[]).gov_](src/SvmBridgeCustody.sol#L80) lacks a zero-check on :
		- [gov = gov_](src/SvmBridgeCustody.sol#L87)

src/SvmBridgeCustody.sol#L80


 - [ ] ID-31
[SvmBridgeTokens.init(address,SvmBridgeCustody,uint64,address,BridgeTypes.Token[],SvmBridgeTokens.PriceRule[],uint256).hub_](src/SvmBridgeTokens.sol#L91) lacks a zero-check on :
		- [(hub,custody,remoteChainId,remoteVault,minUsd) = (hub_,custody_,remoteChainId_,remoteVault_,minUsd_)](src/SvmBridgeTokens.sol#L100)

src/SvmBridgeTokens.sol#L91


 - [ ] ID-32
[SvmBridgeCustody.init(address,address,uint256,address[],uint256[],uint256[]).controller_](src/SvmBridgeCustody.sol#L79) lacks a zero-check on :
		- [controller = controller_](src/SvmBridgeCustody.sol#L86)

src/SvmBridgeCustody.sol#L79


 - [ ] ID-33
[SvmBridgeTokens.init(address,SvmBridgeCustody,uint64,address,BridgeTypes.Token[],SvmBridgeTokens.PriceRule[],uint256).remoteVault_](src/SvmBridgeTokens.sol#L94) lacks a zero-check on :
		- [(hub,custody,remoteChainId,remoteVault,minUsd) = (hub_,custody_,remoteChainId_,remoteVault_,minUsd_)](src/SvmBridgeTokens.sol#L100)

src/SvmBridgeTokens.sol#L94


 - [ ] ID-34
[SvmBridgeRpcs.init(address,SvmBridgeRpcs.Rpc[]).hub_](src/SvmBridgeRpcs.sol#L30) lacks a zero-check on :
		- [hub = hub_](src/SvmBridgeRpcs.sol#L31)

src/SvmBridgeRpcs.sol#L30


 - [ ] ID-35
[BridgeProxy.constructor(address,address,address,bytes).gov](src/BridgeProxy.sol#L28) lacks a zero-check on :
		- [_gov = gov](src/BridgeProxy.sol#L30)

src/BridgeProxy.sol#L28


 - [ ] ID-36
[SvmBridgeVotes.init(address,SvmBridgeCustody,SvmBridgeSets,SvmBridgeRpcs,SvmBridgeTokens,uint256,uint256).hub_](src/SvmBridgeVotes.sol#L81) lacks a zero-check on :
		- [(hub,custody,sets,rpcs,tokens) = (hub_,custody_,sets_,rpcs_,tokens_)](src/SvmBridgeVotes.sol#L89)

src/SvmBridgeVotes.sol#L81


 - [ ] ID-37
[SvmBridgeCustody.setController(address).next](src/SvmBridgeCustody.sol#L236) lacks a zero-check on :
		- [controller = next](src/SvmBridgeCustody.sol#L239)

src/SvmBridgeCustody.sol#L236


 - [ ] ID-38
[SvmBridgeSets.init(address,uint256).hub_](src/SvmBridgeSets.sol#L56) lacks a zero-check on :
		- [hub = hub_](src/SvmBridgeSets.sol#L57)

src/SvmBridgeSets.sol#L56


## calls-loop
Impact: Low
Confidence: Medium
 - [ ] ID-39
[SvmBridgeSets.stakesNow()](src/SvmBridgeSets.sol#L173-L207) has external calls inside a loop: [v = STAKING.validator(current[i_scope_0])](src/SvmBridgeSets.sol#L192)
	Calls stack containing the loop:
		SvmBridgeSets.start()

src/SvmBridgeSets.sol#L173-L207


 - [ ] ID-40
[BridgeMinter._addToken(uint32,BridgeTypes.Token)](src/BridgeMinter.sol#L600-L614) has external calls inside a loop: [token = vault.createWrapped(asset,t.name,t.symbol,t.decimals)](src/BridgeMinter.sol#L608)
	Calls stack containing the loop:
		BridgeMinter.init(BridgeTypes.ValidatorSet,BridgeVault,address,address,uint64,BridgeTypes.Token[],uint256[4])

src/BridgeMinter.sol#L600-L614


 - [ ] ID-41
[BridgeMinter.snapshot(uint256,uint256,uint256,uint256[])](src/BridgeMinter.sol#L537-L565) has external calls inside a loop: [s.assets[i] = AssetState(id,token,WrappedToken(token).totalSupply())](src/BridgeMinter.sol#L555-L556)

src/BridgeMinter.sol#L537-L565


 - [ ] ID-42
[SvmBridgeHub._count(SvmBridgeHub.Tally,bytes32)](src/SvmBridgeHub.sol#L531-L533) has external calls inside a loop: [sets.count(setHash,t.voters)](src/SvmBridgeHub.sol#L532)
	Calls stack containing the loop:
		SvmBridgeHub.confirmReturns(SvmBridgeHub.ReturnFact[])
		SvmBridgeHub._confirm(bytes32)
		SvmBridgeHub._vote(SvmBridgeHub.Tally)

src/SvmBridgeHub.sol#L531-L533


 - [ ] ID-43
[SvmBridgeHub._vote(SvmBridgeHub.Tally)](src/SvmBridgeHub.sol#L537-L554) has external calls inside a loop: [(active,weight) = sets.activeWeight(msg.sender)](src/SvmBridgeHub.sol#L538)
	Calls stack containing the loop:
		SvmBridgeHub.signWithdrawals(uint256[],BridgeTypes.Sig[])
		SvmBridgeHub._sign(bytes32,BridgeTypes.Sig)

src/SvmBridgeHub.sol#L537-L554


 - [ ] ID-44
[BridgeMinter.snapshot(uint256,uint256,uint256,uint256[])](src/BridgeMinter.sol#L537-L565) has external calls inside a loop: [s.assets[i] = AssetState(id,token,vault.locked(token))](src/BridgeMinter.sol#L555-L556)

src/BridgeMinter.sol#L537-L565


 - [ ] ID-45
[SvmBridgeHub.confirmActions(SvmBridgeHub.CarriedFact[])](src/SvmBridgeHub.sol#L373-L389) has external calls inside a loop: [(token,home,cap,dailyLimit) = tokens.list(asset)](src/SvmBridgeHub.sol#L385)

src/SvmBridgeHub.sol#L373-L389


 - [ ] ID-46
[SvmBridgeHub.confirmActions(SvmBridgeHub.CarriedFact[])](src/SvmBridgeHub.sol#L373-L389) has external calls inside a loop: [votes.action(f.number).carried](src/SvmBridgeHub.sol#L377)

src/SvmBridgeHub.sol#L373-L389


 - [ ] ID-47
[SvmBridgeTokens.init(address,SvmBridgeCustody,uint64,address,BridgeTypes.Token[],SvmBridgeTokens.PriceRule[],uint256)](src/SvmBridgeTokens.sol#L90-L112) has external calls inside a loop: [t.chainId != block.chainid || custody_.tokenOf(i) != t.token || custody_.capOf(i) != t.cap || custody_.dailyLimitOf(i) != t.dailyLimit](src/SvmBridgeTokens.sol#L105-L106)

src/SvmBridgeTokens.sol#L90-L112


 - [ ] ID-48
[SvmBridgeTokens._list(uint32)](src/SvmBridgeTokens.sol#L273-L297) has external calls inside a loop: [w.setMinter(address(custody))](src/SvmBridgeTokens.sol#L285)
	Calls stack containing the loop:
		SvmBridgeTokens.init(address,SvmBridgeCustody,uint64,address,BridgeTypes.Token[],SvmBridgeTokens.PriceRule[],uint256)

src/SvmBridgeTokens.sol#L273-L297


 - [ ] ID-49
[SvmBridgeTokens.priceNow(bytes32)](src/SvmBridgeTokens.sol#L197-L209) has external calls inside a loop: [(ok,out) = PRICES.staticcall{gas: PRICE_GAS}(abi.encodeWithSignature(getPrice(string),name))](src/SvmBridgeTokens.sol#L204)
	Calls stack containing the loop:
		SvmBridgeTokens.listed()
		SvmBridgeTokens.minimumOf(uint32)

src/SvmBridgeTokens.sol#L197-L209


 - [ ] ID-50
[SvmBridgeHub.confirmReturns(SvmBridgeHub.ReturnFact[])](src/SvmBridgeHub.sol#L340-L354) has external calls inside a loop: [f.minter != minter || ! tokens.isListed(f.asset) || f.number == 0 || f.amount == 0](src/SvmBridgeHub.sol#L344)

src/SvmBridgeHub.sol#L340-L354


 - [ ] ID-51
[SvmBridgeHub._vote(SvmBridgeHub.Tally)](src/SvmBridgeHub.sol#L537-L554) has external calls inside a loop: [(active,weight) = sets.activeWeight(msg.sender)](src/SvmBridgeHub.sol#L538)
	Calls stack containing the loop:
		SvmBridgeHub.confirmDeliveries(SvmBridgeHub.CarriedFact[])
		SvmBridgeHub._confirm(bytes32)

src/SvmBridgeHub.sol#L537-L554


 - [ ] ID-52
[SvmBridgeHub.confirmActions(SvmBridgeHub.CarriedFact[])](src/SvmBridgeHub.sol#L373-L389) has external calls inside a loop: [custody.addAsset(asset,token,home,cap,dailyLimit)](src/SvmBridgeHub.sol#L386)

src/SvmBridgeHub.sol#L373-L389


 - [ ] ID-53
[SvmBridgeTokens._describe(BridgeTypes.Token)](src/SvmBridgeTokens.sol#L257-L271) has external calls inside a loop: [t.token != address(0) && IERC20Metadata(t.token).decimals() != t.decimals](src/SvmBridgeTokens.sol#L263)
	Calls stack containing the loop:
		SvmBridgeTokens.init(address,SvmBridgeCustody,uint64,address,BridgeTypes.Token[],SvmBridgeTokens.PriceRule[],uint256)

src/SvmBridgeTokens.sol#L257-L271


 - [ ] ID-54
[SvmBridgeSets.stakesNow()](src/SvmBridgeSets.sol#L173-L207) has external calls inside a loop: [v = STAKING.validator(current[i_scope_0])](src/SvmBridgeSets.sol#L192)
	Calls stack containing the loop:
		SvmBridgeSets.updateNeeded()

src/SvmBridgeSets.sol#L173-L207


 - [ ] ID-55
[SvmBridgeHub._vote(SvmBridgeHub.Tally)](src/SvmBridgeHub.sol#L537-L554) has external calls inside a loop: [(active,weight) = sets.activeWeight(msg.sender)](src/SvmBridgeHub.sol#L538)
	Calls stack containing the loop:
		SvmBridgeHub.confirmReturns(SvmBridgeHub.ReturnFact[])
		SvmBridgeHub._confirm(bytes32)

src/SvmBridgeHub.sol#L537-L554


 - [ ] ID-56
[SvmBridgeHub._sign(bytes32,BridgeTypes.Sig)](src/SvmBridgeHub.sol#L563-L572) has external calls inside a loop: [! sets.canSign(msg.sender)](src/SvmBridgeHub.sol#L564)
	Calls stack containing the loop:
		SvmBridgeHub.signWithdrawals(uint256[],BridgeTypes.Sig[])

src/SvmBridgeHub.sol#L563-L572


 - [ ] ID-57
[SvmBridgeHub._count(SvmBridgeHub.Tally,bytes32)](src/SvmBridgeHub.sol#L531-L533) has external calls inside a loop: [sets.count(setHash,t.voters)](src/SvmBridgeHub.sol#L532)
	Calls stack containing the loop:
		SvmBridgeHub.confirmActions(SvmBridgeHub.CarriedFact[])
		SvmBridgeHub._confirm(bytes32)
		SvmBridgeHub._vote(SvmBridgeHub.Tally)

src/SvmBridgeHub.sol#L531-L533


 - [ ] ID-58
[SvmBridgeSets.stakesNow()](src/SvmBridgeSets.sol#L173-L207) has external calls inside a loop: [v = STAKING.validator(current[i_scope_0])](src/SvmBridgeSets.sol#L192)
	Calls stack containing the loop:
		SvmBridgeSets.propose()

src/SvmBridgeSets.sol#L173-L207


 - [ ] ID-59
[SvmBridgeHub.confirmActions(SvmBridgeHub.CarriedFact[])](src/SvmBridgeHub.sol#L373-L389) has external calls inside a loop: [(kind,target) = votes.carry(f.number)](src/SvmBridgeHub.sol#L379)

src/SvmBridgeHub.sol#L373-L389


 - [ ] ID-60
[BridgeMinter._addToken(uint32,BridgeTypes.Token)](src/BridgeMinter.sol#L600-L614) has external calls inside a loop: [token.code.length == 0 || IERC20Metadata(token).decimals() != t.decimals](src/BridgeMinter.sol#L605)
	Calls stack containing the loop:
		BridgeMinter.init(BridgeTypes.ValidatorSet,BridgeVault,address,address,uint64,BridgeTypes.Token[],uint256[4])

src/BridgeMinter.sol#L600-L614


 - [ ] ID-61
[SvmBridgeHub.confirmDeliveries(SvmBridgeHub.CarriedFact[])](src/SvmBridgeHub.sol#L357-L370) has external calls inside a loop: [feeBook.deliveredBy(f.messenger,w.asset,w.bridgeFee,w.fee)](src/SvmBridgeHub.sol#L367)

src/SvmBridgeHub.sol#L357-L370


 - [ ] ID-62
[SvmBridgeHub._count(SvmBridgeHub.Tally,bytes32)](src/SvmBridgeHub.sol#L531-L533) has external calls inside a loop: [sets.count(setHash,t.voters)](src/SvmBridgeHub.sol#L532)
	Calls stack containing the loop:
		SvmBridgeHub.signWithdrawals(uint256[],BridgeTypes.Sig[])
		SvmBridgeHub._sign(bytes32,BridgeTypes.Sig)
		SvmBridgeHub._vote(SvmBridgeHub.Tally)

src/SvmBridgeHub.sol#L531-L533


 - [ ] ID-63
[SvmBridgeHub._vote(SvmBridgeHub.Tally)](src/SvmBridgeHub.sol#L537-L554) has external calls inside a loop: [(active,weight) = sets.activeWeight(msg.sender)](src/SvmBridgeHub.sol#L538)
	Calls stack containing the loop:
		SvmBridgeHub.confirmActions(SvmBridgeHub.CarriedFact[])
		SvmBridgeHub._confirm(bytes32)

src/SvmBridgeHub.sol#L537-L554


 - [ ] ID-64
[SvmBridgeHub._count(SvmBridgeHub.Tally,bytes32)](src/SvmBridgeHub.sol#L531-L533) has external calls inside a loop: [sets.count(setHash,t.voters)](src/SvmBridgeHub.sol#L532)
	Calls stack containing the loop:
		SvmBridgeHub.confirmDeliveries(SvmBridgeHub.CarriedFact[])
		SvmBridgeHub._confirm(bytes32)
		SvmBridgeHub._vote(SvmBridgeHub.Tally)

src/SvmBridgeHub.sol#L531-L533


 - [ ] ID-65
[SvmBridgeSets.stakesNow()](src/SvmBridgeSets.sol#L173-L207) has external calls inside a loop: [v = STAKING.validator(current[i_scope_0])](src/SvmBridgeSets.sol#L192)

src/SvmBridgeSets.sol#L173-L207


## reentrancy-benign
Impact: Low
Confidence: Medium
 - [ ] ID-66
Reentrancy in [SvmBridgeHub.bridgeOut(uint32,address,uint256,uint256)](src/SvmBridgeHub.sol#L204-L219):
	External calls:
	- [id = custody.lock{value: msg.value}(asset,msg.sender,amount,bridgeFee,messengerFee)](src/SvmBridgeHub.sol#L215)
	State variables written after the call(s):
	- [_withdrawals[id] = Withdrawal(asset,msg.sender,to,uint64(block.timestamp),false,address(0),amount,bridgeFee,messengerFee)](src/SvmBridgeHub.sol#L216-L217)

src/SvmBridgeHub.sol#L204-L219


 - [ ] ID-67
Reentrancy in [BridgeMinter._addToken(uint32,BridgeTypes.Token)](src/BridgeMinter.sol#L600-L614):
	External calls:
	- [token = vault.createWrapped(asset,t.name,t.symbol,t.decimals)](src/BridgeMinter.sol#L608)
	State variables written after the call(s):
	- [_store(asset,Asset(token,home,true,address(0),t.cap,t.dailyLimit,t.minAmount))](src/BridgeMinter.sol#L610-L612)
		- [_assetIds.push(asset)](src/BridgeMinter.sol#L624)
	- [_store(asset,Asset(token,home,true,t.token,t.cap,t.dailyLimit,t.minAmount))](src/BridgeMinter.sol#L610-L612)
		- [_assetIds.push(asset)](src/BridgeMinter.sol#L624)
	- [_store(asset,Asset(token,home,true,address(0),t.cap,t.dailyLimit,t.minAmount))](src/BridgeMinter.sol#L610-L612)
		- [_known[a.token] = true](src/BridgeMinter.sol#L621)
	- [_store(asset,Asset(token,home,true,t.token,t.cap,t.dailyLimit,t.minAmount))](src/BridgeMinter.sol#L610-L612)
		- [_known[a.token] = true](src/BridgeMinter.sol#L621)
	- [_store(asset,Asset(token,home,true,address(0),t.cap,t.dailyLimit,t.minAmount))](src/BridgeMinter.sol#L610-L612)
		- [_knownSvm[a.svmToken] = true](src/BridgeMinter.sol#L622)
	- [_store(asset,Asset(token,home,true,t.token,t.cap,t.dailyLimit,t.minAmount))](src/BridgeMinter.sol#L610-L612)
		- [_knownSvm[a.svmToken] = true](src/BridgeMinter.sol#L622)

src/BridgeMinter.sol#L600-L614


 - [ ] ID-68
Reentrancy in [SvmBridgeHub.applyVote(uint256)](src/SvmBridgeHub.sol#L288-L328):
	External calls:
	- [(kind,target,value) = votes.take(number)](src/SvmBridgeHub.sol#L290)
	State variables written after the call(s):
	- [messengerMinBalance = value](src/SvmBridgeHub.sol#L310)
	- [paused = false](src/SvmBridgeHub.sol#L297)

src/SvmBridgeHub.sol#L288-L328


 - [ ] ID-69
Reentrancy in [SvmBridgeTokens._list(uint32)](src/SvmBridgeTokens.sol#L273-L297):
	External calls:
	- [w.setMinter(address(custody))](src/SvmBridgeTokens.sol#L285)
	State variables written after the call(s):
	- [_isRemoteToken[r.remoteToken] = true](src/SvmBridgeTokens.sol#L294)
	- [_isWrapped[svmToken] = true](src/SvmBridgeTokens.sol#L287)
	- [_listed.push(asset)](src/SvmBridgeTokens.sol#L295)
	- [priceRule[asset].rate = 1e18](src/SvmBridgeTokens.sol#L293)

src/SvmBridgeTokens.sol#L273-L297


## reentrancy-events
Impact: Low
Confidence: Medium
 - [ ] ID-70
Reentrancy in [BridgeMinter.applyUpgrade()](src/BridgeMinter.sol#L382-L388):
	External calls:
	- [BridgeProxy(address(n.target)).upgradeCode(n.code)](src/BridgeMinter.sol#L386)
	Event emitted after the call(s):
	- [UpgradeApplied(n.nonce,n.target,n.code)](src/BridgeMinter.sol#L387)

src/BridgeMinter.sol#L382-L388


 - [ ] ID-71
Reentrancy in [SvmBridgeHub.confirmActions(SvmBridgeHub.CarriedFact[])](src/SvmBridgeHub.sol#L373-L389):
	External calls:
	- [(kind,target) = votes.carry(f.number)](src/SvmBridgeHub.sol#L379)
	- [(token,home,cap,dailyLimit) = tokens.list(asset)](src/SvmBridgeHub.sol#L385)
	- [custody.addAsset(asset,token,home,cap,dailyLimit)](src/SvmBridgeHub.sol#L386)
	Event emitted after the call(s):
	- [ActionCarried(f.number,f.messenger)](src/SvmBridgeHub.sol#L380)
	- [MessengerChanged(messenger,r.status)](src/SvmBridgeHub.sol#L591)
		- [_messengerCarried(f.number,kind,target)](src/SvmBridgeHub.sol#L382)

src/SvmBridgeHub.sol#L373-L389


 - [ ] ID-72
Reentrancy in [SvmBridgeHub._startRemoval(address)](src/SvmBridgeHub.sol#L576-L583):
	External calls:
	- [r.openVote = votes.proposeMessenger(BridgeTypes.REMOVE_MESSENGER,op,msg.sender)](src/SvmBridgeHub.sol#L581)
	Event emitted after the call(s):
	- [MessengerChanged(op,r.status)](src/SvmBridgeHub.sol#L582)

src/SvmBridgeHub.sol#L576-L583


 - [ ] ID-73
Reentrancy in [SvmBridgeHub.registerMessenger()](src/SvmBridgeHub.sol#L420-L432):
	External calls:
	- [r.openVote = votes.proposeMessenger(BridgeTypes.ADD_MESSENGER,op,msg.sender)](src/SvmBridgeHub.sol#L429)
	Event emitted after the call(s):
	- [MessengerChanged(op,r.status)](src/SvmBridgeHub.sol#L431)

src/SvmBridgeHub.sol#L420-L432


 - [ ] ID-74
Reentrancy in [BridgeMinter._addToken(uint32,BridgeTypes.Token)](src/BridgeMinter.sol#L600-L614):
	External calls:
	- [token = vault.createWrapped(asset,t.name,t.symbol,t.decimals)](src/BridgeMinter.sol#L608)
	Event emitted after the call(s):
	- [TokenAdded(asset,token,home,t.symbol)](src/BridgeMinter.sol#L613)

src/BridgeMinter.sol#L600-L614


 - [ ] ID-75
Reentrancy in [SvmBridgeHub.applyVote(uint256)](src/SvmBridgeHub.sol#L288-L328):
	External calls:
	- [(kind,target,value) = votes.take(number)](src/SvmBridgeHub.sol#L290)
	Event emitted after the call(s):
	- [Unpaused()](src/SvmBridgeHub.sol#L298)

src/SvmBridgeHub.sol#L288-L328


 - [ ] ID-76
Reentrancy in [SvmBridgeTokens.init(address,SvmBridgeCustody,uint64,address,BridgeTypes.Token[],SvmBridgeTokens.PriceRule[],uint256)](src/SvmBridgeTokens.sol#L90-L112):
	External calls:
	- [_list(i)](src/SvmBridgeTokens.sol#L109)
		- [w.setMinter(address(custody))](src/SvmBridgeTokens.sol#L285)
	Event emitted after the call(s):
	- [TokenDescribed(asset,t.chainId,t.token,BridgeTypes.tokenHash(t))](src/SvmBridgeTokens.sol#L270)
		- [_describe(t)](src/SvmBridgeTokens.sol#L108)

src/SvmBridgeTokens.sol#L90-L112


 - [ ] ID-77
Reentrancy in [SvmBridgeHub.confirmDeliveries(SvmBridgeHub.CarriedFact[])](src/SvmBridgeHub.sol#L357-L370):
	External calls:
	- [feeBook.deliveredBy(f.messenger,w.asset,w.bridgeFee,w.fee)](src/SvmBridgeHub.sol#L367)
	Event emitted after the call(s):
	- [WithdrawalDelivered(f.number,f.messenger,w.fee)](src/SvmBridgeHub.sol#L368)

src/SvmBridgeHub.sol#L357-L370


 - [ ] ID-78
Reentrancy in [BridgeMinter.init(BridgeTypes.ValidatorSet,BridgeVault,address,address,uint64,BridgeTypes.Token[],uint256[4])](src/BridgeMinter.sol#L195-L219):
	External calls:
	- [_addToken(i,first[i])](src/BridgeMinter.sol#L216)
		- [token = vault.createWrapped(asset,t.name,t.symbol,t.decimals)](src/BridgeMinter.sol#L608)
	Event emitted after the call(s):
	- [ValidatorSetUpdated(set.nonce,setHash,address(0))](src/BridgeMinter.sol#L218)

src/BridgeMinter.sol#L195-L219


 - [ ] ID-79
Reentrancy in [SvmBridgeHub.applyVote(uint256)](src/SvmBridgeHub.sol#L288-L328):
	External calls:
	- [(kind,target,value) = votes.take(number)](src/SvmBridgeHub.sol#L290)
	- [custody.setCap(asset,value)](src/SvmBridgeHub.sol#L300)
	- [custody.setDailyLimit(asset,value)](src/SvmBridgeHub.sol#L302)
	- [tokens.setMinAmount(asset,value)](src/SvmBridgeHub.sol#L304)
	- [tokens.setOpen(asset,value == 1)](src/SvmBridgeHub.sol#L306)
	- [rpcs.setActive(bytes32(value),kind == BridgeTypes.ADD_RPC)](src/SvmBridgeHub.sol#L308)
	- [feeBook.setBridgeFee(value)](src/SvmBridgeHub.sol#L312)
	- [tokens.setMinUsd(value)](src/SvmBridgeHub.sol#L314)
	- [tokens.setPriceFeed(asset,bytes32(value))](src/SvmBridgeHub.sol#L316)
	- [tokens.setPriceRate(asset,value)](src/SvmBridgeHub.sol#L318)
	- [proxy.upgradeCode(code)](src/SvmBridgeHub.sol#L323)
	Event emitted after the call(s):
	- [ActionApplied(number)](src/SvmBridgeHub.sol#L327)

src/SvmBridgeHub.sol#L288-L328


 - [ ] ID-80
Reentrancy in [SvmBridgeHub.signAction(uint256,BridgeTypes.Sig)](src/SvmBridgeHub.sol#L271-L285):
	External calls:
	- [custody.cancelRaises()](src/SvmBridgeHub.sol#L282)
	Event emitted after the call(s):
	- [Paused()](src/SvmBridgeHub.sol#L283)

src/SvmBridgeHub.sol#L271-L285


 - [ ] ID-81
Reentrancy in [SvmBridgeTokens._list(uint32)](src/SvmBridgeTokens.sol#L273-L297):
	External calls:
	- [w.setMinter(address(custody))](src/SvmBridgeTokens.sol#L285)
	Event emitted after the call(s):
	- [TokenListed(asset,svmToken,r.remoteToken)](src/SvmBridgeTokens.sol#L296)

src/SvmBridgeTokens.sol#L273-L297


## timestamp
Impact: Low
Confidence: Medium
 - [ ] ID-82
[SvmBridgeVotes.isOpen(uint256)](src/SvmBridgeVotes.sol#L200-L204) uses timestamp for comparisons
	Dangerous comparisons:
	- [a.passedAt != 0 || ! _late(a)](src/SvmBridgeVotes.sol#L203)

src/SvmBridgeVotes.sol#L200-L204


 - [ ] ID-83
[BridgeMinter.unpause(uint256,uint256,BridgeTypes.ValidatorSet,BridgeTypes.Sig[])](src/BridgeMinter.sol#L453-L473) uses timestamp for comparisons
	Dangerous comparisons:
	- [pauseNonce < lastPause() || BridgeTypes.timeOf(pauseNonce) > block.timestamp](src/BridgeMinter.sol#L458)
	- [block.timestamp >= pausedAt + unpauseDelay](src/BridgeMinter.sol#L459-L469)

src/BridgeMinter.sol#L453-L473


 - [ ] ID-84
[SvmBridgeHub.applyVote(uint256)](src/SvmBridgeHub.sol#L288-L328) uses timestamp for comparisons
	Dangerous comparisons:
	- [paused && block.timestamp < pausedAt + unpauseDelay && _count(_tally[actionDigest(number)],sets.activeHash()) < BridgeTypes.FAST_UNPAUSE_THRESHOLD](src/SvmBridgeHub.sol#L294-L295)

src/SvmBridgeHub.sol#L288-L328


 - [ ] ID-85
[SvmBridgeSets.start()](src/SvmBridgeSets.sol#L87-L98) uses timestamp for comparisons
	Dangerous comparisons:
	- [i < ops.length](src/SvmBridgeSets.sol#L91)
	- [registered * 10 < total * 9](src/SvmBridgeSets.sol#L95)

src/SvmBridgeSets.sol#L87-L98


 - [ ] ID-86
[SvmBridgeVotes._counts(uint256,SvmBridgeVotes.Action)](src/SvmBridgeVotes.sol#L223-L232) uses timestamp for comparisons
	Dangerous comparisons:
	- [block.timestamp > a.createdAt + USE_LIFETIME](src/SvmBridgeVotes.sol#L224)
	- [_nonce(number,a) > lifted](src/SvmBridgeVotes.sol#L225)

src/SvmBridgeVotes.sol#L223-L232


 - [ ] ID-87
[BridgeMinter.snapshot(uint256,uint256,uint256,uint256[])](src/BridgeMinter.sol#L537-L565) uses timestamp for comparisons
	Dangerous comparisons:
	- [i < s.assets.length](src/BridgeMinter.sol#L552)

src/BridgeMinter.sol#L537-L565


 - [ ] ID-88
[BridgeMinter.applySetting(uint256)](src/BridgeMinter.sol#L391-L398) uses timestamp for comparisons
	Dangerous comparisons:
	- [q.readyAt == 0 || block.timestamp < q.readyAt](src/BridgeMinter.sol#L393)
	- [paused || pausedAt >= q.queuedAt](src/BridgeMinter.sol#L396)

src/BridgeMinter.sol#L391-L398


 - [ ] ID-89
[SvmBridgeSets.lastChange()](src/SvmBridgeSets.sol#L124-L127) uses timestamp for comparisons
	Dangerous comparisons:
	- [created > activatedAt](src/SvmBridgeSets.sol#L126)

src/SvmBridgeSets.sol#L124-L127


 - [ ] ID-90
[SvmBridgeVotes._spend(address)](src/SvmBridgeVotes.sol#L249-L254) uses timestamp for comparisons
	Dangerous comparisons:
	- [at > block.timestamp + 86400](src/SvmBridgeVotes.sol#L252)
	- [_busyUntil[by] > block.timestamp](src/SvmBridgeVotes.sol#L250)

src/SvmBridgeVotes.sol#L249-L254


 - [ ] ID-91
[SvmBridgeTokens.priceNow(bytes32)](src/SvmBridgeTokens.sol#L197-L209) uses timestamp for comparisons
	Dangerous comparisons:
	- [rate > BridgeTypes.MAX_AMOUNT || at > block.timestamp || block.timestamp - at > PRICE_LIFETIME](src/SvmBridgeTokens.sol#L207)

src/SvmBridgeTokens.sol#L197-L209


 - [ ] ID-92
[SvmBridgeVotes.take(uint256)](src/SvmBridgeVotes.sol#L139-L160) uses timestamp for comparisons
	Dangerous comparisons:
	- [block.timestamp < a.passedAt + raiseDelay](src/SvmBridgeVotes.sol#L150)
	- [block.timestamp < a.passedAt + upgradeDelay](src/SvmBridgeVotes.sol#L156)

src/SvmBridgeVotes.sol#L139-L160


 - [ ] ID-93
[SvmBridgeVotes._late(SvmBridgeVotes.Action)](src/SvmBridgeVotes.sol#L217-L220) uses timestamp for comparisons
	Dangerous comparisons:
	- [block.timestamp > a.createdAt + PAUSE_VOTE_LIFETIME](src/SvmBridgeVotes.sol#L218-L219)
	- [block.timestamp > a.createdAt + VOTE_LIFETIME](src/SvmBridgeVotes.sol#L218-L219)

src/SvmBridgeVotes.sol#L217-L220


 - [ ] ID-94
[SvmBridgeSets.stakesNow()](src/SvmBridgeSets.sol#L173-L207) uses timestamp for comparisons
	Dangerous comparisons:
	- [i_scope_0 < current.length](src/SvmBridgeSets.sol#L186)
	- [k < live && ! found](src/SvmBridgeSets.sol#L188)
	- [found = ops[k] == current[i_scope_0]](src/SvmBridgeSets.sol#L189)
	- [! v.jailed || v.tokens == 0](src/SvmBridgeSets.sol#L193)
	- [v.status != 3 && (v.unbondingHeight <= 0 || uint256(uint64(v.unbondingHeight)) + jailGraceBlocks <= block.number)](src/SvmBridgeSets.sol#L196-L198)

src/SvmBridgeSets.sol#L173-L207


 - [ ] ID-95
[SvmBridgeCustody.dailyLimitOf(uint32)](src/SvmBridgeCustody.sol#L251-L254) uses timestamp for comparisons
	Dangerous comparisons:
	- [l.dailyLimitAt != 0 && block.timestamp >= l.dailyLimitAt](src/SvmBridgeCustody.sol#L253)

src/SvmBridgeCustody.sol#L251-L254


 - [ ] ID-96
[SvmBridgeSets._differs(address[],uint16[])](src/SvmBridgeSets.sol#L261-L269) uses timestamp for comparisons
	Dangerous comparisons:
	- [signers.length != _sets[activeHash].signers.length](src/SvmBridgeSets.sol#L262)
	- [i < signers.length](src/SvmBridgeSets.sol#L263)
	- [a > b](src/SvmBridgeSets.sol#L266)
	- [a == 0 || a - b > TOLERANCE](src/SvmBridgeSets.sol#L266)
	- [a == 0 || b - a > TOLERANCE](src/SvmBridgeSets.sol#L266)

src/SvmBridgeSets.sol#L261-L269


 - [ ] ID-97
[BridgeMinter._action(uint256,uint8,address,uint256,BridgeTypes.ValidatorSet,BridgeTypes.Sig[],uint256)](src/BridgeMinter.sol#L654-L677) uses timestamp for comparisons
	Dangerous comparisons:
	- [time > block.timestamp + CLOCK_SKEW || block.timestamp > time + PAUSE_LIFETIME](src/BridgeMinter.sol#L667-L668)
	- [time > block.timestamp + CLOCK_SKEW || block.timestamp > time + ACTION_LIFETIME](src/BridgeMinter.sol#L667-L668)

src/BridgeMinter.sol#L654-L677


 - [ ] ID-98
[BridgeMinter.queueUpgrade(uint256,address,address,BridgeTypes.ValidatorSet,BridgeTypes.Sig[])](src/BridgeMinter.sol#L363-L379) uses timestamp for comparisons
	Dangerous comparisons:
	- [BridgeTypes.timeOf(nonce) <= pausedAt](src/BridgeMinter.sol#L372)

src/BridgeMinter.sol#L363-L379


 - [ ] ID-99
[SvmBridgeVotes.pass(uint256)](src/SvmBridgeVotes.sol#L125-L136) uses timestamp for comparisons
	Dangerous comparisons:
	- [a.kind == BridgeTypes.PAUSE](src/SvmBridgeVotes.sol#L129)
	- [a.kind == BridgeTypes.UNPAUSE](src/SvmBridgeVotes.sol#L132)

src/SvmBridgeVotes.sol#L125-L136


 - [ ] ID-100
[BridgeMinter.applySet()](src/BridgeMinter.sol#L300-L306) uses timestamp for comparisons
	Dangerous comparisons:
	- [n.readyAt == 0 || block.timestamp < n.readyAt](src/BridgeMinter.sol#L302)

src/BridgeMinter.sol#L300-L306


 - [ ] ID-101
[BridgeMinter.queueSetting(uint256,uint8,address,uint256,BridgeTypes.ValidatorSet,BridgeTypes.Sig[])](src/BridgeMinter.sol#L332-L357) uses timestamp for comparisons
	Dangerous comparisons:
	- [BridgeTypes.timeOf(nonce) <= pausedAt](src/BridgeMinter.sol#L351)

src/BridgeMinter.sol#L332-L357


 - [ ] ID-102
[SvmBridgeVotes._action(uint256)](src/SvmBridgeVotes.sol#L208-L211) uses timestamp for comparisons
	Dangerous comparisons:
	- [number == 0 || number > _actions.length](src/SvmBridgeVotes.sol#L209)

src/SvmBridgeVotes.sol#L208-L211


 - [ ] ID-103
[SvmBridgeFees._middle(SvmBridgeSets.SetData)](src/SvmBridgeFees.sol#L195-L214) uses timestamp for comparisons
	Dangerous comparisons:
	- [r.at == 0 || block.timestamp > r.at + REPORT_LIFETIME](src/SvmBridgeFees.sol#L201)
	- [k > 0 && fees[k - 1] > r.fee](src/SvmBridgeFees.sol#L203)

src/SvmBridgeFees.sol#L195-L214


 - [ ] ID-104
[SvmBridgeVotes._check(uint8,address,uint256)](src/SvmBridgeVotes.sol#L263-L311) uses timestamp for comparisons
	Dangerous comparisons:
	- [target != address(0) || value < pauseNonce || BridgeTypes.timeOf(value) > block.timestamp](src/SvmBridgeVotes.sol#L267)
	- [! IHubState(hub).paused() && (value == pauseNonce || value <= lifted)](src/SvmBridgeVotes.sol#L271)

src/SvmBridgeVotes.sol#L263-L311


 - [ ] ID-105
[SvmBridgeSets._store(uint64,address[],uint256[])](src/SvmBridgeSets.sol#L244-L252) uses timestamp for comparisons
	Dangerous comparisons:
	- [i < signers.length](src/SvmBridgeSets.sol#L248)

src/SvmBridgeSets.sol#L244-L252


 - [ ] ID-106
[SvmBridgeSets.updateNeeded()](src/SvmBridgeSets.sol#L164-L169) uses timestamp for comparisons
	Dangerous comparisons:
	- [activeHash == 0](src/SvmBridgeSets.sol#L165)

src/SvmBridgeSets.sol#L164-L169


 - [ ] ID-107
[SvmBridgeCustody.capOf(uint32)](src/SvmBridgeCustody.sol#L246-L249) uses timestamp for comparisons
	Dangerous comparisons:
	- [l.capAt != 0 && block.timestamp >= l.capAt](src/SvmBridgeCustody.sol#L248)

src/SvmBridgeCustody.sol#L246-L249


 - [ ] ID-108
[SvmBridgeHub.startSetUpdate()](src/SvmBridgeHub.sol#L410-L415) uses timestamp for comparisons
	Dangerous comparisons:
	- [block.timestamp < sets.lastChange() + setInterval](src/SvmBridgeHub.sol#L413)
	- [block.timestamp < sets.lastChange() + 2 * setInterval](src/SvmBridgeHub.sol#L413)

src/SvmBridgeHub.sol#L410-L415


 - [ ] ID-109
[SvmBridgeSets._build(address[],uint256[])](src/SvmBridgeSets.sol#L221-L242) uses timestamp for comparisons
	Dangerous comparisons:
	- [i < n](src/SvmBridgeSets.sol#L229)
	- [i_scope_0 < n](src/SvmBridgeSets.sol#L234)
	- [k < n](src/SvmBridgeSets.sol#L235)
	- [unsorted[k] == signers[i_scope_0]](src/SvmBridgeSets.sol#L236)

src/SvmBridgeSets.sol#L221-L242


 - [ ] ID-110
[BridgeMinter.applyUpgrade()](src/BridgeMinter.sol#L382-L388) uses timestamp for comparisons
	Dangerous comparisons:
	- [n.readyAt == 0 || block.timestamp < n.readyAt](src/BridgeMinter.sol#L384)

src/BridgeMinter.sol#L382-L388


 - [ ] ID-111
[SvmBridgeVotes.propose(uint8,address,uint256)](src/SvmBridgeVotes.sol#L103-L114) uses timestamp for comparisons
	Dangerous comparisons:
	- [same != 0 && isOpen(same)](src/SvmBridgeVotes.sol#L110)

src/SvmBridgeVotes.sol#L103-L114


 - [ ] ID-112
[SvmBridgeVotes.toSign(uint256)](src/SvmBridgeVotes.sol#L193-L197) uses timestamp for comparisons
	Dangerous comparisons:
	- [! _counts(number,a) || (a.passedAt == 0 && _late(a))](src/SvmBridgeVotes.sol#L195)

src/SvmBridgeVotes.sol#L193-L197


 - [ ] ID-113
[SvmBridgeSets._signerOf(address)](src/SvmBridgeSets.sol#L214-L219) uses timestamp for comparisons
	Dangerous comparisons:
	- [taken == address(0) || taken == op](src/SvmBridgeSets.sol#L218)

src/SvmBridgeSets.sol#L214-L219


## assembly
Impact: Informational
Confidence: High
 - [ ] ID-114
[SvmBridgeSets.stakesNow()](src/SvmBridgeSets.sol#L173-L207) uses assembly
	- [INLINE ASM](src/SvmBridgeSets.sol#L203-L206)

src/SvmBridgeSets.sol#L173-L207


 - [ ] ID-115
[SvmBridgeCustody._send(address,uint256,uint256)](src/SvmBridgeCustody.sol#L281-L285) uses assembly
	- [INLINE ASM](src/SvmBridgeCustody.sol#L282-L284)

src/SvmBridgeCustody.sol#L281-L285


## cyclomatic-complexity
Impact: Informational
Confidence: High
 - [ ] ID-116
[Apportion.weights(address[],uint256[])](src/lib/Apportion.sol#L12-L60) has a high cyclomatic complexity (14).

src/lib/Apportion.sol#L12-L60


 - [ ] ID-117
[SvmBridgeVotes._check(uint8,address,uint256)](src/SvmBridgeVotes.sol#L263-L311) has a high cyclomatic complexity (33).

src/SvmBridgeVotes.sol#L263-L311


 - [ ] ID-118
[SvmBridgeHub.applyVote(uint256)](src/SvmBridgeHub.sol#L288-L328) has a high cyclomatic complexity (16).

src/SvmBridgeHub.sol#L288-L328


## low-level-calls
Impact: Informational
Confidence: High
 - [ ] ID-119
Low level call in [BridgeProxy.acceptsCode(address)](src/BridgeProxy.sol#L47-L51):
	- [(ok,out) = next.staticcall(abi.encodeCall(Upgradable.bridgePart,()))](src/BridgeProxy.sol#L49)

src/BridgeProxy.sol#L47-L51


 - [ ] ID-120
Low level call in [SvmBridgeTokens.priceNow(bytes32)](src/SvmBridgeTokens.sol#L197-L209):
	- [(ok,out) = PRICES.staticcall{gas: PRICE_GAS}(abi.encodeWithSignature(getPrice(string),name))](src/SvmBridgeTokens.sol#L204)

src/SvmBridgeTokens.sol#L197-L209


## missing-inheritance
Impact: Informational
Confidence: High
 - [ ] ID-121
[SvmBridgeSets](src/SvmBridgeSets.sol#L12-L285) should inherit from [IActiveWeight](src/SvmBridgeTokens.sol#L15-L17)

src/SvmBridgeSets.sol#L12-L285


## too-many-digits
Impact: Informational
Confidence: Medium
 - [ ] ID-122
[SvmBridgeTokens.wrappedAt(uint32)](src/SvmBridgeTokens.sol#L244-L249) uses literals with too many digits:
	- [code = keccak256(bytes)(abi.encodePacked(type()(WrappedToken).creationCode,abi.encode(t.name,t.symbol,t.decimals)))](src/SvmBridgeTokens.sol#L246-L247)

src/SvmBridgeTokens.sol#L244-L249


## cache-array-length
Impact: Optimization
Confidence: High
 - [ ] ID-123
Loop condition [i < _assets.length](src/SvmBridgeCustody.sol#L226) should use cached array length instead of referencing `length` member of the storage array.
 
src/SvmBridgeCustody.sol#L226


