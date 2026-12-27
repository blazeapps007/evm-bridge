// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {BridgeTypes as T} from "../src/lib/BridgeTypes.sol";
import {IStaking} from "../src/interfaces/IStaking.sol";
import {SvmBridgeCustody} from "../src/SvmBridgeCustody.sol";
import {SvmBridgeHub} from "../src/SvmBridgeHub.sol";
import {SvmBridgeSets} from "../src/SvmBridgeSets.sol";
import {SvmBridgeRpcs} from "../src/SvmBridgeRpcs.sol";
import {SvmBridgeTokens} from "../src/SvmBridgeTokens.sol";
import {SvmBridgeVotes} from "../src/SvmBridgeVotes.sol";
import {SvmBridgeFees} from "../src/SvmBridgeFees.sol";
import {BridgeMinter} from "../src/BridgeMinter.sol";
import {BridgeVault} from "../src/BridgeVault.sol";
import {BridgeProxy} from "../src/BridgeProxy.sol";
import {Upgradable} from "../src/Upgradable.sol";
import {WrappedToken} from "../src/WrappedToken.sol";

contract MockToken is ERC20 {
    uint8 immutable _d;
    bool public takesFee;

    constructor(string memory n, string memory s, uint8 d) ERC20(n, s) {
        _d = d;
    }

    function decimals() public view override returns (uint8) {
        return _d;
    }

    function setFee(bool on) external {
        takesFee = on;
    }

    function _update(address from, address to, uint256 v) internal override {
        super._update(from, to, v);
        if (takesFee && from != address(0) && to != address(0)) super._update(to, address(0), v / 100);
    }

    function mint(address to, uint256 a) external {
        _mint(to, a);
    }
}

/// @dev Stands in for cosmos/evm's staking precompile: same ABI, addresses as strings.
contract MockStaking {
    address[] public ops;
    mapping(address => uint256) public tokens;
    mapping(address => uint8) public status;
    mapping(address => bool) public jailed;
    mapping(address => int64) public unbondingHeight;

    function set(address op, uint256 t, uint8 s) external {
        if (status[op] == 0) ops.push(op);
        tokens[op] = t;
        status[op] = s;
        if (s == 3) jailed[op] = false;
    }

    function jail(address op) external {
        jailed[op] = true;
        status[op] = 2;
        unbondingHeight[op] = int64(int256(block.number));
    }

    /// @dev As in the very block of a jailing: still bonded, no unbonding height yet.
    function jailNow(address op) external {
        jailed[op] = true;
    }

    function hexOf(address a) public pure returns (string memory) {
        bytes memory out = new bytes(42);
        out[0] = "0";
        out[1] = "x";
        // Mixed case, like the precompile's EIP-55 output.
        bytes memory up = "0123456789ABCDEF";
        bytes memory lo = "0123456789abcdef";
        for (uint256 i; i < 40; ++i) {
            uint256 n = (uint160(a) >> (4 * (39 - i))) & 15;
            out[2 + i] = i % 2 == 0 ? up[n] : lo[n];
        }
        return string(out);
    }

    function validator(address op) public view returns (IStaking.Validator memory v) {
        v.operatorAddress = status[op] == 0 ? "" : hexOf(op);
        v.jailed = jailed[op];
        v.status = status[op];
        v.tokens = tokens[op];
        v.unbondingHeight = unbondingHeight[op];
    }

    function validators(string memory, IStaking.PageRequest calldata)
        external
        view
        returns (IStaking.Validator[] memory out, IStaking.PageResponse memory page)
    {
        uint256 n;
        for (uint256 i; i < ops.length; ++i) {
            if (status[ops[i]] == 3) ++n;
        }
        out = new IStaking.Validator[](n);
        n = 0;
        for (uint256 i; i < ops.length; ++i) {
            if (status[ops[i]] == 3) out[n++] = validator(ops[i]);
        }
        page.total = uint64(n);
    }
}

/// @dev Stands in for SteemVM's price precompile (0x902). Unknown names give zeros.
contract MockPrices {
    mapping(string => uint256) public rate;
    mapping(string => uint256) public time;

    function set(string calldata pair, uint256 r, uint256 t) external {
        (rate[pair], time[pair]) = (r, t);
    }

    function getPrice(string calldata pair) external view returns (uint256, uint256, uint256) {
        return (rate[pair], 1, time[pair]);
    }
}

contract Rejecter {
    receive() external payable {
        revert("no");
    }
}

/// @dev Both chains live in one test EVM. The hub believes the minter is on chain 56, and the minter is
/// deployed with chain ID 56.
abstract contract BaseTest is Test {
    uint64 constant REMOTE = 56;
    uint64 constant LOCAL = 81630;
    uint256 constant ONE = 1e18;
    address constant GOV = 0x7b5Fe22B5446f7C62Ea27B8BD71CeF94e03f3dF2;
    MockPrices constant PRICES = MockPrices(0x0000000000000000000000000000000000000902);
    MockStaking constant STAKING = MockStaking(0x0000000000000000000000000000000000000800);

    struct Val {
        address op;
        uint256 opKey;
        address signer;
        uint256 key;
    }

    Val[] vals;
    mapping(address signer => uint256) keyFor;
    MockToken sbd;
    MockToken sherpa;
    SvmBridgeCustody custody;
    SvmBridgeHub hub;
    SvmBridgeSets sets;
    SvmBridgeRpcs rpcs;
    SvmBridgeTokens tokens;
    SvmBridgeVotes votes;
    SvmBridgeFees book;
    BridgeMinter minter;
    BridgeVault vault;
    WrappedToken wSTEEM;
    WrappedToken wSBD;
    WrappedToken wSHERPA;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address messenger;
    address treasury = makeAddr("treasury");
    // Most tests are about something else and run without fees; Fees.t.sol and Invariant.t.sol set the real ones.
    uint256 bridgeFeeBps;
    uint256 messengerFee;
    uint256 minUsd;

    function stakeTable() internal virtual returns (uint256[] memory s) {
        s = new uint256[](5); // weights equal stakes: 7499 and 7500 are both reachable
        (s[0], s[1], s[2], s[3], s[4]) = (2500 * ONE, 2500 * ONE, 2500 * ONE, 2499 * ONE, 1 * ONE);
    }

    function setUp() public virtual {
        vm.chainId(LOCAL);
        vm.warp(1_800_000_000);
        vm.roll(700_000);
        vm.etch(address(STAKING), type(MockStaking).runtimeCode);
        uint256[] memory s = stakeTable();
        for (uint256 i; i < s.length; ++i) {
            addValidator(string.concat("val", vm.toString(i)), s[i]);
        }
        deployAll();
        for (uint256 i; i < vals.length; ++i) {
            registerKey(i);
        }
        vm.prank(vals[0].signer);
        hub.start();
        deployMinter();
        vm.deal(alice, 1_000_000 * ONE);
        sbd.mint(alice, 100_000 * ONE);
        sherpa.mint(alice, 10_000_000 * ONE);
        openBridge();
        joinMessenger(0);
        messenger = vals[0].op;
    }

    /// @dev The hub starts paused, and validators open it by vote (Regressions.t.sol: test_L35_…). Here it's done in its
    /// storage, so that every test's first vote is number 1.
    function openBridge() internal {
        uint256 v = uint256(vm.load(address(hub), bytes32(uint256(9)))); // minter, paused, retired, pausedAt
        vm.store(address(hub), bytes32(uint256(9)), bytes32(uint256(uint160(v))));
        assertFalse(hub.paused());
        assertEq(hub.pausedAt(), 0);
        assertTrue(hub.minter() != address(0));
    }

    function addValidator(string memory name, uint256 stake) internal returns (uint256 i) {
        Val memory v;
        (v.op, v.opKey) = makeAddrAndKey(string.concat(name, "-op"));
        (v.signer, v.key) = makeAddrAndKey(string.concat(name, "-bridge"));
        keyFor[v.signer] = v.key;
        keyFor[v.op] = v.opKey;
        vals.push(v);
        STAKING.set(v.op, stake, 3);
        return vals.length - 1;
    }

    function rpcList() internal pure returns (SvmBridgeRpcs.Rpc[] memory r) {
        r = new SvmBridgeRpcs.Rpc[](4);
        r[0] = SvmBridgeRpcs.Rpc("one", "https://one.example", true);
        r[1] = SvmBridgeRpcs.Rpc("one", "https://one-b.example", true);
        r[2] = SvmBridgeRpcs.Rpc("two", "https://two.example", true);
        r[3] = SvmBridgeRpcs.Rpc("three", "https://three.example", true);
    }

    function deployAll() internal {
        sbd = new MockToken("SBD", "SBD", 18);
        sherpa = new MockToken("Sherpa", "SHERPA", 18);
        // The addresses depend on each other, so predict them. "bsc-deployer" is a separate account,
        // as on the real remote chain.
        address hubAddr = vm.computeCreateAddress(address(this), vm.getNonce(address(this)) + 13);
        uint256 far = vm.getNonce(bscDeployer());
        T.Token[] memory list = firstTokens();
        address[] memory a = new address[](list.length);
        uint256[] memory caps = new uint256[](list.length);
        uint256[] memory limits = new uint256[](list.length);
        address listAddr = vm.computeCreateAddress(address(this), vm.getNonce(address(this)) + 3);
        uint256 made;
        for (uint256 i; i < list.length; ++i) {
            (a[i], caps[i], limits[i]) = (list[i].token, list[i].cap, list[i].dailyLimit);
            if (list[i].chainId != LOCAL) a[i] = vm.computeCreateAddress(listAddr, ++made); // the token list creates it
        }
        custody = newCustody(hubAddr, 48 hours, a, caps, limits);
        tokens = newTokens(hubAddr, custody, vm.computeCreateAddress(bscDeployer(), far + 2), list);
        book = newFees(hubAddr, treasury, bridgeFeeBps, messengerFee);
        sets = SvmBridgeSets(
            proxy(deployCode("SvmBridgeSets.sol:SvmBridgeSets"), hubAddr, GOV, abi.encodeCall(SvmBridgeSets.init, (hubAddr, 14_400)))
        );
        rpcs = newRpcs(hubAddr, rpcList());
        votes = SvmBridgeVotes(
            proxy(
                deployCode("SvmBridgeVotes.sol:SvmBridgeVotes"),
                hubAddr,
                GOV,
                abi.encodeCall(SvmBridgeVotes.init, (hubAddr, custody, sets, rpcs, tokens, 48 hours, 48 hours))
            )
        );
        hub = SvmBridgeHub(
            proxy(
                deployCode("SvmBridgeHub.sol:SvmBridgeHub"),
                address(0),
                GOV,
                abi.encodeCall(SvmBridgeHub.init, (hubConfig(vm.computeCreateAddress(bscDeployer(), far + 3))))
            )
        );
        assertEq(address(hub), hubAddr);
    }

    function hubConfig(address minterAddr) internal view returns (SvmBridgeHub.Config memory c) {
        (c.custody, c.sets, c.rpcs, c.tokens, c.feeBook, c.votes) = (custody, sets, rpcs, tokens, book, votes);
        (c.gov, c.remoteChainId, c.minter) = (GOV, REMOTE, minterAddr);
        (c.unpauseDelay, c.setInterval, c.messengerMinBalance) = (48 hours, 24 hours, 5e15);
    }

    /// @dev New code for one of the contracts ("Hub", "Minter", …): the same, but as the given release.
    function release(string memory part, uint256 number) internal returns (address) {
        return deployCode(string.concat("Releases.sol:", part, "Release"), abi.encode(number));
    }

    function proxy(address code, address upgrader, address gov, bytes memory init) internal returns (address) {
        return address(new BridgeProxy(code, upgrader, gov, init));
    }

    function newCustody(
        address controller,
        uint256 delay,
        address[] memory a,
        uint256[] memory caps,
        uint256[] memory limits
    ) public returns (SvmBridgeCustody) {
        address code = deployCode("SvmBridgeCustody.sol:SvmBridgeCustody");
        return SvmBridgeCustody(
            proxy(
                code,
                controller,
                GOV,
                abi.encodeCall(SvmBridgeCustody.init, (controller, GOV, delay, a, caps, limits, wrapped(a.length)))
            )
        );
    }

    /// @dev Which of the first tokens come from BNB.
    function wrapped(uint256 n) internal view returns (bool[] memory w) {
        w = new bool[](n);
        T.Token[] memory list = firstTokens();
        for (uint256 i; i < n && i < list.length; ++i) {
            w[i] = list[i].chainId != LOCAL;
        }
    }

    function remoteNames() internal view virtual returns (SvmBridgeTokens.RemoteNames memory) {
        return SvmBridgeTokens.RemoteNames("BNB Chain", "bnb", address(0), "");
    }

    function newTokens(address hub_, SvmBridgeCustody c, address vault_, T.Token[] memory list)
        public
        returns (SvmBridgeTokens)
    {
        address code = deployCode("SvmBridgeTokens.sol:SvmBridgeTokens");
        return SvmBridgeTokens(
            proxy(
                code,
                hub_,
                GOV,
                abi.encodeCall(SvmBridgeTokens.init, (hub_, c, REMOTE, vault_, list, priceRules(list.length), minUsd, remoteNames()))
            )
        );
    }

    /// @dev As on mainnet: SHERPA counts as 0.004 STEEM.
    function priceRules(uint256 n) internal pure returns (SvmBridgeTokens.PriceRule[] memory r) {
        r = new SvmBridgeTokens.PriceRule[](n);
        if (n > 0) r[0] = SvmBridgeTokens.PriceRule("STEEM/USD_External", ONE);
        if (n > 1) r[1] = SvmBridgeTokens.PriceRule("SBD/USD_External", ONE);
        if (n > 2) r[2] = SvmBridgeTokens.PriceRule("STEEM/USD_External", 4e15);
    }

    function newFees(address hub_, address treasury_, uint256 bps, uint256 fee) public returns (SvmBridgeFees) {
        address code = deployCode("SvmBridgeFees.sol:SvmBridgeFees");
        return SvmBridgeFees(
            proxy(code, hub_, GOV, abi.encodeCall(SvmBridgeFees.init, (hub_, treasury_, bps, fee)))
        );
    }

    function newRpcs(address hub_, SvmBridgeRpcs.Rpc[] memory list) public returns (SvmBridgeRpcs) {
        address code = deployCode("SvmBridgeRpcs.sol:SvmBridgeRpcs");
        return SvmBridgeRpcs(proxy(code, hub_, GOV, abi.encodeCall(SvmBridgeRpcs.init, (hub_, list))));
    }

    function bscDeployer() internal returns (address) {
        return makeAddr("bsc-deployer");
    }

    function firstTokens() internal view virtual returns (T.Token[] memory t) {
        t = new T.Token[](3);
        t[0] = T.Token(LOCAL, address(0), 18, "STEEM", "STEEM", 25_000 * ONE, 5_000 * ONE, ONE);
        t[1] = T.Token(LOCAL, address(sbd), 18, "Steem Backed Dollars", "SBD", 100 * ONE, 50 * ONE, ONE / 10);
        t[2] = T.Token(LOCAL, address(sherpa), 18, "Sherpa", "SHERPA", 3_000_000 * ONE, 500_000 * ONE, 100 * ONE);
    }

    function deployMinter() internal {
        vm.chainId(REMOTE);
        vm.startPrank(bscDeployer());
        (minter, vault) = newMinter(bscDeployer(), activeSet(), address(hub), address(custody), LOCAL, firstTokens(), delays());
        vm.stopPrank();
        vm.chainId(LOCAL);
        assertEq(address(minter), hub.minter());
        assertEq(address(vault), tokens.remoteVault());
        wSTEEM = WrappedToken(minter.tokenOf(T.STEEM));
        wSBD = WrappedToken(minter.tokenOf(T.SBD));
        wSHERPA = WrappedToken(minter.tokenOf(T.SHERPA));
    }

    /// @dev `from` must be the account that creates contracts at that moment.
    function newMinter(
        address from,
        T.ValidatorSet memory set,
        address hub_,
        address custody_,
        uint64 chain,
        T.Token[] memory first,
        uint256[4] memory wait
    ) public returns (BridgeMinter m, BridgeVault v) {
        address code = deployCode("BridgeMinter.sol:BridgeMinter");
        address vaultCode = deployCode("BridgeVault.sol:BridgeVault");
        address at_ = vm.computeCreateAddress(from, vm.getNonce(from) + 1);
        v = BridgeVault(proxy(vaultCode, at_, address(0), abi.encodeCall(BridgeVault.init, (at_))));
        m = BridgeMinter(
            proxy(
                code,
                address(0),
                address(0),
                abi.encodeCall(BridgeMinter.init, (set, v, hub_, custody_, chain, first, wait))
            )
        );
        assertEq(address(m), at_);
    }

    /// @dev Raise, unpause, upgrade, set update.
    function delays() internal pure returns (uint256[4] memory) {
        return [uint256(48 hours), 48 hours, 48 hours, 6 hours];
    }

    // -- helpers

    function registerKey(uint256 i) internal {
        Val memory v = vals[i];
        bytes32 h = keccak256(abi.encode(T.REGISTER_TYPEHASH, v.op, v.signer, sets.keyNonce(v.op)));
        (uint8 vv, bytes32 r, bytes32 s) = vm.sign(v.opKey, T.digest(sets.domainSeparator(), h));
        vm.prank(v.signer);
        sets.registerBridgeKey(v.op, vv, r, s);
        vm.roll(vm.getBlockNumber() + 1); // it counts from the next block on
    }

    function setOf(bytes32 h) internal view returns (T.ValidatorSet memory) {
        SvmBridgeSets.SetData memory d = sets.getSet(h);
        return T.ValidatorSet(d.nonce, d.signers, d.weights);
    }

    /// @dev Set numbers contain the time they were made, like the hub's.
    function setNo(uint256 number) internal view returns (uint64) {
        return uint64(vm.getBlockTimestamp() << 32 | number);
    }

    function nextNo(uint64 nonce) internal view returns (uint64) {
        return setNo(uint256(uint32(nonce)) + 1);
    }

    function activeSet() internal view returns (T.ValidatorSet memory) {
        return setOf(sets.activeHash());
    }

    function sign(address signer, bytes32 digest) internal view returns (T.Sig memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(keyFor[signer], digest);
        return T.Sig(0, v, r, s);
    }

    /// @dev Signatures over a digest from the given validators, in the order the minter wants.
    function bundle(T.ValidatorSet memory set, bytes32 digest, uint256[] memory who)
        internal
        view
        returns (T.Sig[] memory out)
    {
        out = new T.Sig[](who.length);
        uint256 n;
        for (uint256 i; i < set.signers.length; ++i) {
            for (uint256 k; k < who.length; ++k) {
                if (vals[who[k]].signer != set.signers[i]) continue;
                out[n] = sign(set.signers[i], digest);
                out[n++].index = uint16(i);
            }
        }
        assembly {
            mstore(out, n)
        }
    }

    /// @dev Same, but from what's stored on the hub, as a real messenger does.
    function stored(T.ValidatorSet memory set, bytes32 digest) internal view returns (T.Sig[] memory out) {
        (address[] memory signers, T.Sig[] memory sigs,) = hub.signaturesOf(digest);
        out = new T.Sig[](signers.length);
        uint256 n;
        for (uint256 i; i < set.signers.length; ++i) {
            for (uint256 k; k < signers.length; ++k) {
                if (signers[k] != set.signers[i]) continue;
                out[n] = sigs[k];
                out[n++].index = uint16(i);
            }
        }
        assembly {
            mstore(out, n)
        }
    }

    function all() internal view returns (uint256[] memory w) {
        w = new uint256[](vals.length);
        for (uint256 i; i < w.length; ++i) {
            w[i] = i;
        }
    }

    function who(uint256 a) internal pure returns (uint256[] memory w) {
        w = new uint256[](1);
        w[0] = a;
    }

    function who(uint256 a, uint256 b) internal pure returns (uint256[] memory w) {
        w = new uint256[](2);
        (w[0], w[1]) = (a, b);
    }

    function who(uint256 a, uint256 b, uint256 c) internal pure returns (uint256[] memory w) {
        w = new uint256[](3);
        (w[0], w[1], w[2]) = (a, b, c);
    }

    function who(uint256 a, uint256 b, uint256 c, uint256 d) internal pure returns (uint256[] memory w) {
        w = new uint256[](4);
        (w[0], w[1], w[2], w[3]) = (a, b, c, d);
    }

    function outSteem(address from, address to, uint256 amount, uint256 fee) internal returns (uint256 id) {
        vm.prank(from);
        id = hub.bridgeOut{value: amount + fee}(T.STEEM, to, amount, fee);
    }

    function outSbd(address from, address to, uint256 amount, uint256 fee) internal returns (uint256 id) {
        return outToken(T.SBD, from, to, amount, fee);
    }

    function outToken(uint32 asset, address from, address to, uint256 amount, uint256 fee)
        internal
        returns (uint256 id)
    {
        vm.startPrank(from);
        ERC20(custody.tokenOf(asset)).approve(address(custody), amount);
        id = hub.bridgeOut{value: fee}(asset, to, amount, fee);
        vm.stopPrank();
    }

    function signWithdrawal(uint256 id, uint256[] memory w) internal {
        uint256[] memory ids = new uint256[](1);
        ids[0] = id;
        bytes32 d = hub.withdrawalDigest(id);
        for (uint256 i; i < w.length; ++i) {
            T.Sig[] memory s = new T.Sig[](1);
            s[0] = sign(vals[w[i]].signer, d);
            vm.prank(vals[w[i]].signer);
            hub.signWithdrawals(ids, s);
        }
    }

    function deliver(uint256 id) internal {
        SvmBridgeHub.Withdrawal memory w = hub.withdrawal(id);
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.withdrawalDigest(id));
        vm.prank(messenger);
        minter.deliver(id, w.asset, w.to, w.amount, set, s);
    }

    function confirmDelivery(uint256 id, uint256[] memory w) internal {
        SvmBridgeHub.CarriedFact[] memory f = new SvmBridgeHub.CarriedFact[](1);
        f[0] = SvmBridgeHub.CarriedFact(id, messenger);
        for (uint256 i; i < w.length; ++i) {
            vm.prank(vals[w[i]].signer);
            hub.confirmDeliveries(f);
        }
    }

    function sendOut(uint32 asset, address to, uint256 amount) internal returns (uint256 id) {
        id = asset == T.STEEM ? outSteem(alice, to, amount, 0) : outToken(asset, alice, to, amount, 0);
        signWithdrawal(id, who(0, 1, 2));
        deliver(id);
        confirmDelivery(id, who(0, 1, 2));
    }

    function returnFact(uint256 number) internal view returns (SvmBridgeHub.ReturnFact[] memory f) {
        BridgeMinter.Return memory r = minter.returnsFrom(number, 1)[0];
        f = new SvmBridgeHub.ReturnFact[](1);
        f[0] = SvmBridgeHub.ReturnFact(address(minter), number, r.asset, r.sender, r.to, r.amount);
    }

    function confirmReturn(uint256 number, uint256[] memory w) internal {
        SvmBridgeHub.ReturnFact[] memory f = returnFact(number);
        for (uint256 i; i < w.length; ++i) {
            vm.prank(vals[w[i]].signer);
            hub.confirmReturns(f);
        }
    }

    /// @dev Nonce and value of a vote, remembered so that reading them isn't a call that uses up a prank.
    mapping(uint256 number => uint256) private _nonces;
    mapping(uint256 number => uint256) private _values;

    function N(uint256 number) internal view returns (uint256 n) {
        n = _nonces[number];
        require(n != 0, "vote not remembered");
    }

    /// @dev A nonce made now, for actions signed without the hub.
    function at(uint256 number) internal view returns (uint256) {
        return T.nonceAt(block.timestamp, number);
    }

    function V(uint256 number) internal view returns (uint256) {
        return _values[number];
    }

    function remember(uint256 number) internal {
        (_nonces[number], _values[number]) = (votes.nonceOf(number), votes.action(number).value);
    }

    /// @dev Proposes the vote if `number` is the next free one, then signs it.
    function voteOne(uint256 number, uint8 kind, address target, uint256 value, uint256 i) internal {
        if (number == votes.count() + 1) {
            vm.prank(vals[i].signer);
            assertEq(votes.propose(kind, target, value), number);
        }
        signOne(number, i);
    }

    function signOne(uint256 number, uint256 i) internal {
        remember(number);
        T.Sig memory s = sign(vals[i].signer, hub.actionDigest(number));
        vm.prank(vals[i].signer);
        hub.signAction(number, s);
    }

    /// @dev The first voter proposes, all sign. An unpause lifts the latest pause.
    function vote(uint8 kind, address target, uint256 value, uint256[] memory w) internal returns (uint256 number) {
        if (kind == T.UNPAUSE && value == 0) value = votes.pauseNonce();
        number = votes.count() + 1;
        for (uint256 i; i < w.length; ++i) {
            voteOne(number, kind, target, value, w[i]);
        }
    }

    /// @dev Votes, carries it to BNB and confirms that: a raised limit only counts on SteemVM after BNB has it.
    function voteAndCarry(uint8 kind, address target, uint256 value) internal returns (uint256 number) {
        number = vote(kind, target, value, who(0, 1, 2));
        carry(number);
        confirmAction(number, messenger, who(0, 1, 2));
    }

    function voteOpen(uint256 number, uint256[] memory w) internal {
        for (uint256 i; i < w.length; ++i) {
            signOne(number, w[i]);
        }
    }

    /// @dev Carries a passed vote to BNB with the signatures stored on the hub.
    function carry(uint256 number) internal {
        carryBy(number, messenger);
    }

    function carryBy(uint256 number, address by) internal {
        SvmBridgeVotes.Action memory a = votes.action(number);
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.actionDigest(number));
        uint256 nonce = votes.nonceOf(number);
        uint32 asset = uint32(uint160(a.target));
        T.Token memory t = a.kind == T.ADD_TOKEN ? tokens.token(asset).info : firstTokens()[0];
        vm.chainId(REMOTE); // addToken compares the token's home with the chain it's on
        vm.prank(by);
        if (a.kind == T.PAUSE) minter.pause(nonce, set, s);
        else if (a.kind == T.UNPAUSE) minter.unpause(nonce, a.value, set, s);
        else if (a.kind == T.UPGRADE_REMOTE) minter.queueUpgrade(nonce, a.target, T.codeIn(a.value), set, s);
        else if (a.kind == T.ADD_MESSENGER) minter.addMessenger(nonce, a.target, set, s);
        else if (a.kind == T.REMOVE_MESSENGER) minter.removeMessenger(nonce, a.target, set, s);
        else if (a.kind == T.ADD_TOKEN) minter.addToken(nonce, asset, t, set, s);
        else minter.queueSetting(nonce, a.kind, a.target, a.value, set, s);
        vm.chainId(LOCAL);
    }

    /// @dev Votes for new code on BNB, carries it, waits, puts it into effect and confirms it on SteemVM.
    function upgradeRemote(address target, address code, uint256[] memory w) internal returns (uint256 n) {
        n = vote(T.UPGRADE_REMOTE, target, uint160(code), w);
        carry(n);
        vm.warp(block.timestamp + 48 hours);
        vm.prank(messenger);
        minter.applyUpgrade();
        confirmAction(n, messenger, w);
    }

    /// @dev Votes for new code on SteemVM, waits and puts it into effect.
    function upgradeLocal(address target, address code, uint256[] memory w) internal returns (uint256 n) {
        n = vote(T.UPGRADE_LOCAL, target, uint160(code), w);
        vm.warp(block.timestamp + 48 hours);
        vm.prank(vals[0].signer);
        hub.applyVote(n);
    }

    /// @dev Queues a signed set on BNB, waits, and puts it into effect.
    function installSet(T.ValidatorSet memory next, T.ValidatorSet memory old, T.Sig[] memory s) internal {
        vm.prank(messenger);
        minter.updateValidatorSet(next, old, s);
        vm.warp(block.timestamp + 6 hours);
        vm.prank(messenger);
        minter.applySet();
    }

    /// @dev Describes a token, votes it in, carries it and confirms that.
    function addToken(T.Token memory t) internal returns (uint32 asset) {
        vm.prank(vals[0].signer);
        asset = tokens.describe(t);
        uint256 n = vote(T.ADD_TOKEN, T.assetTarget(asset), uint256(T.tokenHash(t)), who(0, 1, 2));
        carry(n);
        confirmAction(n, messenger, who(0, 1, 2));
    }

    function pay(uint256 number) internal {
        vm.prank(vals[0].signer);
        hub.payOut(address(minter), number);
    }

    function confirmAction(uint256 nonce, address carrier, uint256[] memory w) internal {
        SvmBridgeHub.CarriedFact[] memory f = new SvmBridgeHub.CarriedFact[](1);
        f[0] = SvmBridgeHub.CarriedFact(nonce, carrier);
        for (uint256 i; i < w.length; ++i) {
            vm.prank(vals[w[i]].signer);
            hub.confirmActions(f);
        }
    }

    /// @dev Full join: ask on the hub, validators approve, the messenger carries its own approval.
    function joinMessenger(uint256 i) internal {
        vm.prank(vals[i].signer);
        hub.registerMessenger();
        uint256 number = votes.count();
        voteOpen(number, who(0, 1, 2));
        carryBy(number, vals[i].op);
        confirmAction(number, vals[i].op, who(0, 1, 2));
    }

    function statusOf(address op) internal view returns (SvmBridgeHub.MessengerStatus) {
        return infoOf(op).status;
    }

    function infoOf(address op) internal view returns (SvmBridgeHub.MessengerInfo memory r) {
        (address[] memory list, SvmBridgeHub.MessengerInfo[] memory infos) = hub.messengers();
        for (uint256 i; i < list.length; ++i) {
            if (list[i] == op) return infos[i];
        }
    }

    function backed() internal view {
        assertGe(address(custody).balance, custody.locked(T.STEEM) + custody.fees(0), "STEEM missing");
        SvmBridgeTokens.Listed[] memory l = tokens.listed();
        for (uint256 i; i < l.length; ++i) {
            SvmBridgeTokens.Row memory r = l[i].row;
            if (r.info.chainId == LOCAL) {
                assertLe(ERC20(r.remoteToken).totalSupply(), custody.locked(l[i].asset), "minted on BNB, not locked");
                if (l[i].asset == T.STEEM) continue;
                assertGe(ERC20(r.svmToken).balanceOf(address(custody)), custody.locked(l[i].asset) + custody.fees(l[i].asset), "token missing");
            } else {
                assertGe(ERC20(r.svmToken).balanceOf(address(custody)), custody.fees(l[i].asset), "fees missing");
                assertLe(ERC20(r.svmToken).totalSupply(), vault.locked(r.remoteToken), "minted on SteemVM, not locked");
                assertGe(ERC20(r.remoteToken).balanceOf(address(vault)), vault.locked(r.remoteToken), "vault short");
            }
        }
    }
}
