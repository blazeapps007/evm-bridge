// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// ERC-20 or STEEM receiver that calls custody or the hub back while it's being paid.
contract Reenterer is ERC20 {
    address target;
    bytes data;
    bool public tried;
    bytes public answer;

    constructor() ERC20("Re", "RE") {}

    function mint(address to, uint256 v) external {
        _mint(to, v);
    }

    function arm(address t, bytes memory d) external {
        (target, data, tried, answer) = (t, d, false, "");
    }

    function _again() private {
        if (target == address(0) || tried) return;
        tried = true;
        (bool ok, bytes memory out) = target.call(data);
        require(!ok, "got back in");
        answer = out;
    }

    function _update(address from, address to, uint256 v) internal override {
        super._update(from, to, v);
        _again();
    }

    receive() external payable {
        _again();
    }
}

/// Custody rules the 89 existing tests don't check, tested with this contract as the controller.
contract MissingCustodyTest is Test {
    SvmBridgeCustody c;
    MockToken tok;
    WrappedToken w;
    uint256 constant T0 = 1_800_000_000;
    bytes4 constant REENTRANT = bytes4(keccak256("ReentrancyGuardReentrantCall()"));
    address constant GOV = address(0x60);
    address alice = makeAddr("alice");

    receive() external payable {}

    function setUp() public {
        vm.warp(T0);
        tok = new MockToken("T", "T", 18);
        tok.mint(alice, 1e24);
        c = make(address(0), address(tok));
        vm.prank(alice);
        tok.approve(address(c), type(uint256).max);
        w = new WrappedToken("W", "W", 18);
        w.setMinter(address(c));
        c.addAsset(2, address(w), false, 1_000, 400);
    }

    function make(address t0, address t1) public returns (SvmBridgeCustody) {
        address[] memory a = new address[](2);
        (uint256[] memory caps, uint256[] memory lims) = (new uint256[](2), new uint256[](2));
        (a[0], a[1], caps[0], caps[1], lims[0], lims[1]) = (t0, t1, 1_000, 1_000, 400, 400);
        address code = address(new SvmBridgeCustody());
        bytes memory init = abi.encodeCall(SvmBridgeCustody.init, (address(this), GOV, 48 hours, a, caps, lims, new bool[](2)));
        return SvmBridgeCustody(address(new BridgeProxy(code, address(this), GOV, init)));
    }

    function test_onlyTheFirstAssetIsSteem() public {
        vm.expectRevert(SvmBridgeCustody.BadAsset.selector);
        this.make(address(tok), address(tok));
        vm.expectRevert(SvmBridgeCustody.BadAsset.selector);
        this.make(address(0), address(0));
        vm.expectRevert(SvmBridgeCustody.BadAsset.selector);
        c.addAsset(3, address(0), true, 1, 1);
    }

    function test_assetIsAddedOnce() public {
        for (uint32 i; i < 3; ++i) {
            vm.expectRevert(SvmBridgeCustody.BadAsset.selector);
            c.addAsset(i, address(w), false, 1, 1);
        }
    }

    function test_unknownAssetRefused() public {
        bytes4 e = SvmBridgeCustody.BadAsset.selector;
        vm.expectRevert(e);
        c.lock(9, alice, 1, 0, 0);
        vm.expectRevert(e);
        c.release(9, alice, 1);
        vm.expectRevert(e);
        c.setCap(9, 1);
        vm.expectRevert(e);
        c.setDailyLimit(9, 1);
    }

    function test_dailyLimitRaiseWaits48h() public {
        c.lock(1, alice, 1_000, 0, 0);
        vm.warp(T0 + 30 hours); // so the lock doesn't count any more
        c.setDailyLimit(1, 700);
        assertEq(c.dailyLimitOf(1), 400);
        SvmBridgeCustody.Limits memory l = c.limits(1);
        assertEq(l.dailyLimitAt, T0 + 78 hours);
        assertEq(l.nextDailyLimit, 700);
        vm.warp(T0 + 78 hours - 1);
        assertEq(c.dailyLimitOf(1), 400);
        vm.expectRevert(SvmBridgeCustody.DailyLimitExceeded.selector);
        c.release(1, alice, 401);
        vm.warp(T0 + 78 hours);
        assertEq(c.dailyLimitOf(1), 700); // the very second
        c.release(1, alice, 700);
    }

    /// A second change starts from what is in force, not from the value before the last raise.
    function test_raiseInForceIsTheNewBase() public {
        c.setCap(1, 2_000);
        c.setDailyLimit(1, 800);
        vm.warp(T0 + 48 hours);
        c.setCap(1, 3_000);
        c.setDailyLimit(1, 900);
        assertEq(c.capOf(1), 2_000);
        assertEq(c.dailyLimitOf(1), 800);
        c.setCap(1, 1_500); // lowering applies at once
        c.setDailyLimit(1, 700);
        assertEq(c.capOf(1), 1_500);
        assertEq(c.dailyLimitOf(1), 700);
        vm.warp(T0 + 1_000 hours); // and the waiting raise is gone
        assertEq(c.capOf(1), 1_500);
        assertEq(c.dailyLimitOf(1), 700);
    }

    /// Pausing drops what waits and keeps a raise that already took effect.
    function test_cancelKeepsWhatIsInForce() public {
        c.setCap(1, 2_000);
        c.setDailyLimit(1, 800);
        vm.warp(T0 + 48 hours);
        c.setCap(0, 5_000);
        c.setDailyLimit(0, 5_000);
        c.cancelRaises();
        assertEq(c.capOf(1), 2_000);
        assertEq(c.dailyLimitOf(1), 800);
        vm.warp(T0 + 1_000 hours);
        assertEq(c.capOf(0), 1_000);
        assertEq(c.dailyLimitOf(0), 400);
        assertEq(c.capOf(1), 2_000);
    }

    function test_sameValueAppliesAtOnce() public {
        c.setCap(1, 1_000);
        c.setDailyLimit(1, 400);
        SvmBridgeCustody.Limits memory l = c.limits(1);
        assertEq(l.capAt, 0);
        assertEq(l.dailyLimitAt, 0);
    }

    function test_wrappedMintStopsAtTheCap() public {
        for (uint256 i; i < 2; ++i) {
            c.release(2, alice, 400);
            vm.warp(T0 + (i + 1) * 25 hours); // not block.timestamp: via_ir computes that once for the loop
        }
        vm.expectRevert(SvmBridgeCustody.CapExceeded.selector);
        c.release(2, alice, 201);
        c.release(2, alice, 200); // exactly the cap
        assertEq(w.totalSupply(), 1_000);
        assertEq(c.locked(2), 0);
        c.lock(2, alice, 1_000, 0, 0);
        assertEq(w.totalSupply(), 0);
    }

    /// What comes in frees the same room on the way out.
    function test_limitIsNet() public {
        c.lock(1, alice, 1_000, 0, 0);
        assertEq(c.netReleased(1), -1_000);
        c.release(1, alice, 1_000); // more than 400, but net zero
        assertEq(c.netReleased(1), 0);
        c.lock(1, alice, 500, 0, 0);
        vm.warp(T0 + 25 hours);
        assertEq(c.netReleased(1), 0);
        vm.expectRevert(SvmBridgeCustody.DailyLimitExceeded.selector);
        c.release(1, alice, 401);
    }

    function test_feesAreCountedAndPaidOnce() public {
        vm.deal(address(this), 100);
        c.addFees{value: 30}();
        c.lock{value: 57}(0, alice, 50, 0, 7);
        assertEq(c.fees(0), 37);
        c.payFee(0, alice, 37);
        assertEq(alice.balance, 37);
        vm.expectRevert();
        c.payFee(0, alice, 1); // the 50 locked aren't fees
        assertEq(address(c).balance, 50);
        assertEq(c.locked(0), 50);
    }

    /// The guard stops a second call even when the controller itself is tricked into making it.
    function test_receiverCantReenter() public {
        Reenterer r = new Reenterer();
        vm.deal(address(this), 1_000);
        c.lock{value: 210}(0, alice, 200, 0, 10);
        c.addAsset(3, address(r), true, 1_000, 400);
        r.mint(address(r), 500);
        vm.prank(address(r));
        r.approve(address(c), 500);
        vm.prank(GOV);
        c.setController(address(r)); // worst case: the receiver is the controller
        bytes[3] memory again = [
            abi.encodeCall(c.release, (0, alice, 1)), abi.encodeCall(c.payFee, (0, alice, 1)), abi.encodeCall(c.lock, (3, alice, 1, 0, 0))
        ];
        for (uint256 i; i < 3; ++i) {
            r.arm(address(c), again[i]);
            vm.prank(address(r));
            c.release(0, address(r), 1);
            assertEq(bytes4(r.answer()), REENTRANT);
            r.arm(address(c), again[i]);
            vm.prank(address(r));
            c.payFee(0, address(r), 1);
            assertEq(bytes4(r.answer()), REENTRANT);
            r.arm(address(c), again[i]);
            vm.prank(address(r));
            c.lock(3, address(r), 1, 0, 0);
            assertEq(bytes4(r.answer()), REENTRANT);
        }
    }
}
