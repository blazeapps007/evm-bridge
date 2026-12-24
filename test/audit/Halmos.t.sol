// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {Apportion} from "../../src/lib/Apportion.sol";
import {BridgeTypes as T} from "../../src/lib/BridgeTypes.sol";
import {RollingNet} from "../../src/lib/RollingNet.sol";
import {SvmBridgeCustody} from "../../src/SvmBridgeCustody.sol";
import {BridgeMinter} from "../../src/BridgeMinter.sol";
import {BridgeVault} from "../../src/BridgeVault.sol";
import {WrappedToken} from "../../src/WrappedToken.sol";

/// Halmos cheat codes (https://github.com/a16z/halmos-cheatcodes), declared here so no new dependency is needed.
interface SVM {
    function createCalldata(string memory contractOrInterfaceName) external pure returns (bytes memory);
    function enableSymbolicStorage(address) external;
    function createUint256(string memory) external pure returns (uint256);
}

SVM constant svm = SVM(address(uint160(uint256(keccak256("svm cheat code")))));

// ------------------------------------------------------------------ weights

contract ApportionHalmos is Test {
    function _check(address[] memory a, uint256[] memory s) private pure {
        uint256 n = a.length;
        uint16[] memory w = Apportion.weights(a, s);
        uint256 sum;
        for (uint256 i; i < n; ++i) {
            assert(w[i] >= 1);
            if (i > 0) assert(a[i - 1] < a[i]);
            if (i > 0 && s[i - 1] > s[i]) assert(w[i - 1] >= w[i]);
            if (i > 0 && s[i - 1] < s[i]) assert(w[i - 1] <= w[i]);
            sum += w[i];
        }
        assert(sum == 10_000);
    }

    function check_weights1(address a0, uint96 s0) public pure {
        vm.assume(s0 != 0);
        (address[] memory a, uint256[] memory s) = (new address[](1), new uint256[](1));
        (a[0], s[0]) = (a0, s0);
        _check(a, s);
    }

    function check_weights2(address a0, address a1, uint8 s0, uint8 s1) public pure {
        vm.assume(s0 != 0 && s1 != 0 && a0 != a1);
        (address[] memory a, uint256[] memory s) = (new address[](2), new uint256[](2));
        (a[0], a[1], s[0], s[1]) = (a0, a1, s0, s1);
        _check(a, s);
    }

    function check_weights2wide(uint96 s0, uint96 s1) public pure {
        vm.assume(s0 != 0 && s1 != 0);
        (address[] memory a, uint256[] memory s) = (new address[](2), new uint256[](2));
        (a[0], a[1], s[0], s[1]) = (address(1), address(2), s0, s1);
        _check(a, s);
    }

    function check_weights3(uint8 s0, uint8 s1, uint8 s2) public pure {
        vm.assume(s0 != 0 && s1 != 0 && s2 != 0);
        (address[] memory a, uint256[] memory s) = (new address[](3), new uint256[](3));
        (a[0], a[1], a[2], s[0], s[1], s[2]) = (address(3), address(1), address(2), s0, s1, s2);
        _check(a, s);
    }
}

// -------------------------------------------------------------- rolling window

contract RollingHalmos is Test {
    using RollingNet for RollingNet.Window;

    RollingNet.Window w;

    /// Counted at every moment up to 24 hours later, and gone after 25.
    function check_windowIsAtLeast24h(int128 amount, uint32 start, uint32 later) public {
        vm.assume(start > 100 hours && later <= 48 hours);
        vm.warp(start);
        w.add(amount);
        vm.warp(uint256(start) + later);
        int256 s = w.sum();
        if (later <= 24 hours) assert(s == amount);
        if (later >= 25 hours) assert(s == 0);
        assert(s == amount || s == 0);
    }

    /// The same in two steps that a solver finishes: an amount counts while the hour number is at most 24 later ...
    function check_countsFor24hourSteps(int128 amount) public {
        vm.warp(1_800_000_000);
        w.add(amount);
        for (uint256 k; k <= 30; ++k) {
            vm.warp(1_800_000_000 + k * 1 hours);
            assert(w.sum() == (k <= 24 ? int256(amount) : int256(0)));
        }
    }

    /// ... and 24 hours or less can't move it by more than 24, while 25 hours or more always do.
    function check_hourNumbers(uint32 start, uint24 later) public pure {
        uint256 steps = (uint256(start) + later) / 1 hours - uint256(start) / 1 hours;
        if (later <= 24 hours) assert(steps <= 24);
        if (later >= 25 hours) assert(steps >= 25);
    }

    /// Two amounts: the sum is exact, whatever their signs and hours.
    function check_twoAdds(int128 a, int128 b, uint8 h) public {
        vm.assume(h <= 24);
        vm.warp(1_800_000_000);
        w.add(a);
        vm.warp(1_800_000_000 + uint256(h) * 1 hours);
        w.add(b);
        assert(w.sum() == int256(a) + int256(b));
    }
}

// -------------------------------------------------------------- wrapped token

contract WrappedHalmos is Test {
    WrappedToken t;

    function setUp() public {
        t = new WrappedToken("Tether", "USDT", 6); // minter = this
        svm.enableSymbolicStorage(address(t));
    }

    /// From any state, any call by anyone but the minter leaves the supply and the minter alone.
    function check_onlyMinterChangesSupply(address caller) public {
        address m = t.minter();
        vm.assume(caller != m);
        uint256 supply = t.totalSupply();
        bytes memory data = svm.createCalldata("WrappedToken");
        vm.prank(caller);
        (bool ok,) = address(t).call(data);
        ok;
        assert(t.totalSupply() == supply);
        assert(t.minter() == m);
    }

    /// From any state, mint adds exactly the amount to the supply and to one account.
    function check_mintExact(address to, address other, uint256 amount) public {
        vm.assume(other != to);
        uint256 supply = t.totalSupply();
        (uint256 b, uint256 o) = (t.balanceOf(to), t.balanceOf(other));
        vm.prank(t.minter());
        t.mint(to, amount);
        assert(t.totalSupply() == supply + amount && t.balanceOf(other) == o);
        unchecked {
            assert(t.balanceOf(to) == b + amount);
        }
    }

    function check_burnExact(address from, address other, uint256 amount) public {
        vm.assume(other != from);
        (uint256 supply, uint256 b, uint256 o) = (t.totalSupply(), t.balanceOf(from), t.balanceOf(other));
        vm.assume(b <= supply); // true of every reachable state
        vm.prank(t.minter());
        t.burn(from, amount);
        assert(b >= amount && t.totalSupply() == supply - amount);
        assert(t.balanceOf(from) == b - amount && t.balanceOf(other) == o);
    }
}

// --------------------------------------------------------------------- custody

contract CustodyHalmos is Test {
    SvmBridgeCustody c;
    address constant CTRL = address(0xC0);
    address constant GOV = address(0x60);
    uint256 constant DELAY = 48 hours;
    uint256 constant NOW = 1_800_000_000;

    function setUp() public {
        vm.warp(NOW);
        address[] memory a = new address[](1);
        uint256[] memory l = new uint256[](1);
        l[0] = 1;
        c = new SvmBridgeCustody(CTRL, GOV, DELAY, a, l, l);
        svm.enableSymbolicStorage(address(c)); // every proof below starts from an arbitrary state
    }

    /// Nobody but the controller (or gov, for one function) can change anything or take STEEM out.
    /// The one exception is someone whose own payout failed: `check_claim` covers it.
    function check_onlyControllerActs(address caller, uint32 asset, uint256 balance) public {
        address ctrl = c.controller();
        vm.assume(caller != ctrl && caller != GOV && caller != address(c));
        vm.assume(c.unclaimed(caller) == 0);
        vm.deal(address(c), balance);
        vm.deal(caller, 0);
        uint256 locked = c.locked(asset);
        uint256 fees = c.fees(0);
        uint256 id = c.lastId();
        uint256 cap = c.capOf(asset);
        uint256 lim = c.dailyLimitOf(asset);
        bytes memory data = svm.createCalldata("SvmBridgeCustody");
        vm.prank(caller);
        (bool ok,) = address(c).call(data);
        ok;
        assert(address(c).balance == balance);
        assert(c.controller() == ctrl && c.locked(asset) == locked && c.fees(0) == fees && c.lastId() == id);
        assert(c.capOf(asset) == cap && c.dailyLimitOf(asset) == lim);
    }

    /// A claim pays exactly the caller's own unclaimed STEEM, once, and leaves every other number alone.
    function check_claim(address caller, address other, uint32 asset, uint256 balance) public {
        address to = address(0xBEEF);
        vm.assume(caller != address(c) && other != caller);
        vm.deal(address(c), balance);
        uint256 mine = c.unclaimed(caller);
        uint256 theirs = c.unclaimed(other);
        uint256 locked = c.locked(asset);
        uint256 fees = c.fees(0);
        vm.prank(caller);
        c.claim(to);
        assert(mine > 0 && to.balance == mine && address(c).balance == balance - mine);
        assert(c.unclaimed(caller) == 0 && c.unclaimed(other) == theirs);
        assert(c.locked(asset) == locked && c.fees(0) == fees);
    }

    /// Gov can change the controller and nothing else.
    function check_govOnlySetsController(uint32 asset, uint256 balance) public {
        vm.assume(c.controller() != GOV && c.unclaimed(GOV) == 0);
        vm.deal(address(c), balance);
        uint256 locked = c.locked(asset);
        uint256 fees = c.fees(0);
        uint256 cap = c.capOf(asset);
        bytes memory data = svm.createCalldata("SvmBridgeCustody");
        vm.prank(GOV);
        (bool ok,) = address(c).call(data);
        ok;
        assert(address(c).balance == balance && c.locked(asset) == locked && c.fees(0) == fees);
        assert(c.capOf(asset) == cap);
    }

    /// STEEM: a release pays exactly `amount`, never more than is locked, never more than the net daily limit.
    function check_releaseSteem(uint32 asset, uint32 other, uint256 amount, uint256 balance) public {
        address to = address(0xBEEF);
        vm.assume(c.kindOf(asset) == SvmBridgeCustody.AssetKind.Steem && other != asset);
        vm.deal(address(c), balance);
        (uint256 l, uint256 lo) = (c.locked(asset), c.locked(other));
        int256 net = c.netReleased(asset);
        uint256 fees = c.fees(0);
        vm.prank(c.controller());
        c.release(asset, to, amount);
        assert(amount <= l);
        assert(c.locked(asset) == l - amount && c.locked(other) == lo && c.fees(0) == fees);
        assert(address(c).balance == balance - amount && to.balance == amount);
        int256 limit = int256(c.dailyLimitOf(asset));
        assert(c.netReleased(asset) <= limit);
        if (limit >= 0 && amount <= uint256(type(int256).max)) assert(c.netReleased(asset) == net + int256(amount));
    }

    /// STEEM: a lock takes exactly the amount and both fees, adds them to the books and respects the cap.
    function check_lockSteem(address from, uint256 amount, uint256 bridgeFee, uint256 fee, uint256 value) public {
        uint32 asset = 0;
        vm.assume(c.kindOf(asset) == SvmBridgeCustody.AssetKind.Steem);
        address ctrl = c.controller();
        vm.assume(ctrl != address(c));
        vm.deal(ctrl, value);
        vm.deal(address(c), 0);
        (uint256 l, uint256 f, uint256 id) = (c.locked(asset), c.fees(0), c.lastId());
        vm.prank(ctrl);
        uint256 got = c.lock{value: value}(asset, from, amount, bridgeFee, fee);
        assert(value == amount + bridgeFee + fee && amount != 0);
        assert(c.locked(asset) == l + amount && c.fees(0) == f + bridgeFee + fee && c.locked(asset) <= c.capOf(asset));
        assert(got == id + 1 && c.lastId() == got && address(c).balance == value);
    }

    /// Fees come only out of the fee balance.
    function check_payFee(uint256 amount, uint256 balance, uint32 asset) public {
        vm.deal(address(c), balance);
        (uint256 f, uint256 l) = (c.fees(0), c.locked(asset));
        vm.prank(c.controller());
        c.payFee(0, address(0xBEEF), amount);
        assert(amount <= f && c.fees(0) == f - amount && c.locked(asset) == l);
        assert(address(c).balance == balance - amount);
    }

    /// From any state (raises waiting or not): a lower value counts at once, a higher one not within 48 hours, and what was
    /// waiting before is dropped. In three parts, to keep the number of paths small.
    function check_setCapNeverEarly(uint32 asset, uint256 v, uint64 later) public {
        vm.assume(later < DELAY);
        uint256 capNow = c.capOf(asset);
        vm.prank(c.controller());
        c.setCap(asset, v);
        vm.warp(NOW + later);
        assert(c.capOf(asset) == (v < capNow ? v : capNow));
    }

    function check_setDailyLimitNeverEarly(uint32 asset, uint256 v, uint64 later) public {
        vm.assume(later < DELAY);
        uint256 limNow = c.dailyLimitOf(asset);
        vm.prank(c.controller());
        c.setDailyLimit(asset, v);
        vm.warp(NOW + later);
        assert(c.dailyLimitOf(asset) == (v < limNow ? v : limNow));
    }

    /// Each setter leaves the other value, and every other asset, as they were, now and at any later time.
    function check_setCapTouchesNothingElse(uint32 asset, uint32 which, uint256 v, uint64 later) public {
        vm.warp(NOW + uint256(later));
        uint256 lim = c.dailyLimitOf(asset);
        uint256 cap = which == asset ? 0 : c.capOf(asset);
        vm.warp(NOW);
        vm.prank(c.controller());
        c.setCap(which, v);
        vm.warp(NOW + uint256(later));
        assert(c.dailyLimitOf(asset) == lim);
        if (which != asset) assert(c.capOf(asset) == cap);
    }

    function check_setDailyLimitTouchesNothingElse(uint32 asset, uint32 which, uint256 v, uint64 later) public {
        vm.warp(NOW + uint256(later));
        uint256 cap = c.capOf(asset);
        uint256 lim = which == asset ? 0 : c.dailyLimitOf(asset);
        vm.warp(NOW);
        vm.prank(c.controller());
        c.setDailyLimit(which, v);
        vm.warp(NOW + uint256(later));
        assert(c.capOf(asset) == cap);
        if (which != asset) assert(c.dailyLimitOf(asset) == lim);
    }

    /// Listing a token can't change an existing one.
    function check_addAssetKeepsTheOthers(uint32 asset, uint32 which, address token, bool home, uint256 v, uint256 v2) public {
        SvmBridgeCustody.AssetKind k = c.kindOf(asset);
        vm.assume(k != SvmBridgeCustody.AssetKind.None);
        (uint256 cap, uint256 lim, address t) = (c.capOf(asset), c.dailyLimitOf(asset), c.tokenOf(asset));
        vm.assume(c.lastId() < 1); // unrelated slot, only keeps the state small
        vm.prank(c.controller());
        c.addAsset(which, token, home, v, v2);
        assert(which != asset && c.kindOf(asset) == k && c.tokenOf(asset) == t);
        assert(c.capOf(asset) == cap && c.dailyLimitOf(asset) == lim);
    }
}

/// cancelRaises and an ERC-20 need a real asset list, so these start from a deployed custody with symbolic amounts.
contract HalmosToken {
    mapping(address => uint256) public balanceOf;

    constructor(address who, uint256 v) {
        balanceOf[who] = v;
    }

    function decimals() external pure returns (uint8) {
        return 18;
    }

    function transferFrom(address f, address t, uint256 v) external returns (bool) {
        balanceOf[f] -= v;
        balanceOf[t] += v;
        return true;
    }

    function transfer(address t, uint256 v) external returns (bool) {
        balanceOf[msg.sender] -= v;
        balanceOf[t] += v;
        return true;
    }
}

contract CustodyFlowHalmos is Test {
    SvmBridgeCustody c;
    HalmosToken tok;
    address constant USER = address(0xA11CE);

    function deploy(uint256 cap, uint256 lim) internal {
        vm.warp(1_800_000_000);
        tok = new HalmosToken(USER, type(uint128).max);
        address[] memory a = new address[](2);
        (uint256[] memory caps, uint256[] memory lims) = (new uint256[](2), new uint256[](2));
        a[1] = address(tok);
        (caps[1], lims[1]) = (cap, lim);
        c = new SvmBridgeCustody(address(this), address(0x60), 48 hours, a, caps, lims);
    }

    /// The bridge fee of an ERC-20 is taken on top of what's locked, and paying it out can't touch the locked part.
    function check_tokenFee(uint128 cap, uint128 x, uint128 b, uint256 pay, uint256 more) public {
        deploy(cap, 0);
        c.lock(1, USER, x, b, 0);
        assert(tok.balanceOf(address(c)) == uint256(x) + b && c.locked(1) == x && c.fees(1) == b && c.fees(0) == 0);
        c.payFee(1, address(0xBEEF), pay);
        c.payFee(1, address(0xBEEF), more);
        assert(pay <= b && more <= b - pay && c.locked(1) == x);
        assert(tok.balanceOf(address(c)) == c.locked(1) + c.fees(1) && c.fees(1) == uint256(b) - pay - more);
        assert(tok.balanceOf(address(0xBEEF)) == pay + more);
    }

    /// lock, release, release of an ERC-20: books and balance agree, and the releases of one day exceed neither what was locked
    /// nor the net limit.
    function check_tokenLockReleaseRelease(uint128 cap, uint128 lim, uint128 x, uint128 y, uint128 z) public {
        deploy(cap, lim);
        c.lock(1, USER, x, 0, 0);
        assert(tok.balanceOf(address(c)) == x && c.locked(1) == x && x <= cap);
        c.release(1, address(0xBEEF), y);
        c.release(1, address(0xBEEF), z);
        assert(uint256(y) + z <= x);
        assert(tok.balanceOf(address(c)) == c.locked(1) && c.locked(1) == uint256(x) - y - z);
        assert(int256(uint256(y)) + int256(uint256(z)) - int256(uint256(x)) <= int256(uint256(lim)));
    }

    /// The same, with the lock more than a day earlier: now the limit alone bounds the releases.
    function check_tokenLimitNextDay(uint128 cap, uint128 lim, uint128 x, uint128 y, uint128 z) public {
        deploy(cap, lim);
        c.lock(1, USER, x, 0, 0);
        vm.warp(1_800_000_000 + 26 hours);
        c.release(1, address(0xBEEF), y);
        vm.warp(1_800_000_000 + 49 hours);
        c.release(1, address(0xBEEF), z); // 23 hours later: both count
        assert(uint256(y) + z <= lim && uint256(y) + z <= x);
    }

    /// A pause (cancelRaises) drops waiting raises for good and keeps the values of now.
    function check_cancelRaises(uint128 cap, uint128 lim, uint256 newCap, uint256 newLim, uint32 wait, uint32 later) public {
        deploy(cap, lim);
        c.setCap(1, newCap);
        c.setDailyLimit(1, newLim);
        vm.warp(1_800_000_000 + uint256(wait));
        (uint256 a, uint256 b) = (c.capOf(1), c.dailyLimitOf(1));
        if (wait < 48 hours) assert(a == (newCap < cap ? newCap : cap) && b == (newLim < lim ? newLim : lim));
        c.cancelRaises();
        assert(c.capOf(1) == a && c.dailyLimitOf(1) == b);
        vm.warp(1_800_000_000 + uint256(wait) + later);
        assert(c.capOf(1) == a && c.dailyLimitOf(1) == b);
    }
}

// ---------------------------------------------------------------------- vault

contract VaultHalmos is Test {
    BridgeVault v;

    function setUp() public {
        v = new BridgeVault();
        svm.enableSymbolicStorage(address(v));
    }

    function check_onlyControllerActs(address caller, address token) public {
        address ctrl = v.controller();
        vm.assume(caller != ctrl);
        uint256 l = v.locked(token);
        bytes memory data = svm.createCalldata("BridgeVault");
        vm.prank(caller);
        (bool ok,) = address(v).call(data);
        ok;
        assert(v.controller() == ctrl && v.locked(token) == l);
    }
}

// --------------------------------------------------------------- signature check

/// Stands in for the minter being replaced, so the real `adopt` gives the contract under test its set, a messenger and a token without
/// needing any signature.
contract PreviousMock {
    BridgeVault public vault;
    WrappedToken public token;
    bytes32 public setHash;
    uint64 public setNonce = 1;
    address public setCarrier;
    bool public paused;
    uint64 public pausedAt;
    uint256 public lifted;
    uint256 public lastPause;
    uint256 cap;
    uint256 lim;

    constructor(bytes32 h, uint256 cap_, uint256 lim_) {
        vault = new BridgeVault();
        token = new WrappedToken("X", "X", 18);
        (setHash, cap, lim) = (h, cap_, lim_);
    }

    function messengers() external pure returns (address[] memory r) {
        r = new address[](1);
        r[0] = address(0x4E1);
    }

    function assetIds() external pure returns (uint32[] memory ids) {
        ids = new uint32[](1);
    }

    function assetInfo(uint32) external view returns (BridgeMinter.Asset memory) {
        return BridgeMinter.Asset(address(token), false, true, address(0), cap, lim, 1);
    }

    function netMinted(uint32) external pure returns (int256) {
        return 0;
    }

    function delivered(uint256) external pure returns (bool) {
        return false;
    }

    function hand(BridgeMinter m) external {
        token.setMinter(address(m));
        vault.setController(address(m));
        m.adopt();
    }
}

contract MinterHalmos is Test {
    BridgeMinter m;
    WrappedToken t;
    uint256 constant N = 3;
    address constant MESSENGER = address(0x4E1);

    function deploy(T.ValidatorSet memory set, uint256 cap, uint256 lim) internal {
        vm.warp(1_800_000_000);
        PreviousMock p = new PreviousMock(T.setHash(set), cap, lim);
        T.ValidatorSet memory none;
        m = new BridgeMinter(
            none, address(1), address(2), 81630, address(p), new T.Token[](0), [uint256(1), 1, 1, 1]
        );
        p.hand(m);
        t = p.token();
    }

    function mk(address[3] memory s, uint16[3] memory w, uint64 nonce) internal pure returns (T.ValidatorSet memory set) {
        (set.nonce, set.signers, set.weights) = (nonce, new address[](N), new uint16[](N));
        for (uint256 i; i < N; ++i) {
            (set.signers[i], set.weights[i]) = (s[i], w[i]);
        }
    }

    function valid(address[3] memory s, uint16[3] memory w) internal pure {
        vm.assume(s[0] != address(0) && s[0] < s[1] && s[1] < s[2]);
        vm.assume(w[0] != 0 && w[1] != 0 && w[2] != 0 && uint256(w[0]) + w[1] + w[2] == 10_000);
    }

    function cut(T.Sig[3] memory g, uint256 n) internal pure returns (T.Sig[] memory out) {
        out = new T.Sig[](n);
        for (uint256 i; i < n; ++i) {
            out[i] = g[i];
            // One path per position, so Halmos can follow the array access. Positions of 3 and more stay symbolic.
            if (g[i].index == 0) out[i].index = 0;
            else if (g[i].index == 1) out[i].index = 1;
            else if (g[i].index == 2) out[i].index = 2;
        }
    }

    /// Weight of the different validators that really signed `digest` with one of the given signatures.
    function signedWeight(bytes32 digest, T.ValidatorSet memory set, T.Sig[] memory g) internal pure returns (uint256 sum) {
        for (uint256 k; k < N; ++k) {
            bool yes;
            for (uint256 i; i < g.length; ++i) {
                if (g[i].index == k && ecrecover(digest, g[i].v, g[i].r, g[i].s) == set.signers[k]) yes = true;
            }
            if (yes) sum += set.weights[k];
        }
    }

    function ascending(T.Sig[] memory g, T.ValidatorSet memory set, uint256 need) internal pure returns (bool) {
        uint256 w; // only the signatures read before the threshold is reached matter
        for (uint256 i; i < g.length; ++i) {
            if (i > 0 && w < need && g[i].index <= g[i - 1].index) return false;
            if (g[i].index < N) w += set.weights[g[i].index];
        }
        return true;
    }

    function _pause(address[3] memory s, uint16[3] memory w, T.Sig[3] memory g, uint256 n, uint256 nonce) private {
        valid(s, w);
        T.ValidatorSet memory set = mk(s, w, 1);
        deploy(set, 1, 1);
        T.Sig[] memory sigs = cut(g, n);
        vm.prank(MESSENGER);
        m.pause(nonce, set, sigs); // a revert ends the path; what follows holds for every success
        bytes32 d = T.digest(m.domainSeparator(), T.hashAction(nonce, T.PAUSE, address(0), 0));
        assert(signedWeight(d, set, sigs) >= 6_700);
        assert(ascending(sigs, set, 6_700));
        assert(m.paused());
    }

    /// 3 validators with any addresses and weights, any signatures: a success needs 6700 from different validators.
    function check_pauseNeeds6700_1sig(address[3] memory s, uint16[3] memory w, T.Sig[3] memory g, uint256 nonce) public {
        _pause(s, w, g, 1, nonce);
    }

    function check_pauseNeeds6700_2sigs(address[3] memory s, uint16[3] memory w, T.Sig[3] memory g, uint256 nonce) public {
        _pause(s, w, g, 2, nonce);
    }

    function check_pauseNeeds6700_3sigs(address[3] memory s, uint16[3] memory w, T.Sig[3] memory g, uint256 nonce) public {
        _pause(s, w, g, 3, nonce);
    }

    function check_noSignatureNoEffect(address[3] memory s, uint16[3] memory w, uint256 nonce) public {
        valid(s, w);
        T.ValidatorSet memory set = mk(s, w, 1);
        deploy(set, 1, 1);
        vm.prank(MESSENGER);
        (bool ok,) = address(m).call(abi.encodeCall(m.pause, (nonce, set, new T.Sig[](0))));
        assert(!ok);
    }

    function _deliver(address[3] memory s, uint16[3] memory w, T.Sig[3] memory g, uint256 n, uint256 id, uint256 amount)
        private
    {
        valid(s, w);
        uint256 cap = svm.createUint256("cap");
        uint256 lim = svm.createUint256("limit");
        vm.assume(cap < 2 ** 128 && lim < 2 ** 128);
        T.ValidatorSet memory set = mk(s, w, 1);
        deploy(set, cap, lim);
        T.Sig[] memory sigs = cut(g, n);
        address to = address(0xB0B);
        vm.prank(MESSENGER);
        m.deliver(id, 0, to, amount, set, sigs);
        bytes32 d = T.digest(m.domainSeparator(), T.hashDeliver(id, 0, to, amount));
        assert(signedWeight(d, set, sigs) >= 7_500);
        assert(ascending(sigs, set, 7_500));
        assert(t.totalSupply() == amount && t.balanceOf(to) == amount && amount <= cap && amount <= lim);
        assert(m.delivered(id));
        vm.prank(MESSENGER);
        (bool again,) = address(m).call(abi.encodeCall(m.deliver, (id, 0, to, amount, set, sigs)));
        assert(!again);
    }

    /// deliver: 7500, the exact amount, inside cap and limit, and only once.
    function check_deliverNeeds7500_2sigs(address[3] memory s, uint16[3] memory w, T.Sig[3] memory g, uint256 id, uint256 amount) public {
        _deliver(s, w, g, 2, id, amount);
    }

    function check_deliverNeeds7500_3sigs(address[3] memory s, uint16[3] memory w, T.Sig[3] memory g, uint256 id, uint256 amount) public {
        _deliver(s, w, g, 3, id, amount);
    }

    /// Any set of up to 3 members that isn't exactly the stored one is refused, whatever the signatures.
    function check_wrongSetRefused(
        address[3] memory s,
        uint16[3] memory w,
        address[3] memory s2,
        uint16[3] memory w2,
        uint64 nonce2,
        T.Sig[3] memory g
    ) public {
        valid(s, w);
        deploy(mk(s, w, 1), 1, 1);
        vm.prank(MESSENGER);
        m.pause(T.nonceAt(block.timestamp, 1), mk(s2, w2, nonce2), cut(g, 2));
        assert(nonce2 == 1);
        for (uint256 i; i < N; ++i) {
            assert(s[i] == s2[i] && w[i] == w2[i]);
        }
    }

    /// A new set is taken only with the next number, ascending signers, no zero weight and a sum of 10000.
    function check_newSetIsWellFormed(address[3] memory s, uint16[3] memory w, address[3] memory s2, uint16[3] memory w2, uint64 nonce2, T.Sig[3] memory g) public {
        valid(s, w);
        T.ValidatorSet memory set = mk(s, w, 1);
        T.ValidatorSet memory next = mk(s2, w2, nonce2);
        deploy(set, 1, 1);
        T.Sig[] memory sigs = cut(g, 3);
        vm.prank(MESSENGER);
        m.updateValidatorSet(next, set, sigs);
        assert(m.setHash() == T.setHash(set) && m.setNonce() == 1); // not before the wait
        vm.warp(1_800_000_001);
        vm.prank(MESSENGER);
        m.applySet();
        assert(nonce2 == 2 && s2[0] != address(0) && s2[0] < s2[1] && s2[1] < s2[2]);
        assert(w2[0] != 0 && w2[1] != 0 && w2[2] != 0 && uint256(w2[0]) + w2[1] + w2[2] == 10_000);
        assert(signedWeight(T.digest(m.domainSeparator(), T.hashSetStruct(next)), set, sigs) >= 7_500);
        assert(m.setHash() == T.setHash(next) && m.setNonce() == 2);
    }

    /// Only a messenger gets past the door of the messenger functions, even with every signature right.
    function check_strangersCantDeliver(address caller, address[3] memory s, uint16[3] memory w, T.Sig[3] memory g, uint256 id, uint256 amount) public {
        vm.assume(caller != MESSENGER);
        valid(s, w);
        T.ValidatorSet memory set = mk(s, w, 1);
        deploy(set, type(uint128).max, type(uint128).max);
        vm.prank(caller);
        (bool ok,) = address(m).call(abi.encodeCall(m.deliver, (id, 0, address(0xB0B), amount, set, cut(g, 3))));
        assert(!ok && t.totalSupply() == 0);
    }

    /// Someone who is neither a messenger nor in the set can't pause, whatever set they claim to be in.
    function check_strangersCantPause(address caller, address[3] memory s, uint16[3] memory w, address[3] memory s2, T.Sig[3] memory g, uint256 nonce) public {
        vm.assume(caller != MESSENGER && caller != s[0] && caller != s[1] && caller != s[2]);
        valid(s, w);
        deploy(mk(s, w, 1), 1, 1);
        vm.prank(caller);
        (bool ok,) = address(m).call(abi.encodeCall(m.pause, (nonce, mk(s2, w, 1), cut(g, 3))));
        assert(!ok && !m.paused());
    }
}
