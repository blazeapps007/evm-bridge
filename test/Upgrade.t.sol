// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "./Base.t.sol";

/// Later versions, as a release would bring them: one more variable, one more function, and a step that fills it once.
contract HubV2 is SvmBridgeHub {
    uint256 public added;

    function bridgeRelease() external pure virtual override returns (uint256) {
        return 4;
    }

    function onUpgrade() external override reinitializer(2) {
        added = 7;
    }
}

contract MinterV2 is BridgeMinter {
    uint256 public added;

    function bridgeRelease() external pure virtual override returns (uint256) {
        return 3;
    }

    function onUpgrade() external override reinitializer(2) {
        added = 7;
    }
}

contract VaultV2 is BridgeVault {
    function bridgeRelease() external pure virtual override returns (uint256) {
        return 3;
    }

    function version() external pure returns (uint256) {
        return 2;
    }
}

contract CustodyV2 is SvmBridgeCustody {
    function bridgeRelease() external pure virtual override returns (uint256) {
        return 3;
    }

    function version() external pure returns (uint256) {
        return 2;
    }
}

/// A release that breaks the hub: every call fails.
contract BrokenHub is Upgradable {
    function bridgeRelease() external pure virtual override returns (uint256) {
        return 4;
    }

    function bridgePart() external pure override returns (bytes32) {
        return "hub";
    }
}

contract BadStep is BridgeMinter {
    function bridgeRelease() external pure virtual override returns (uint256) {
        return 3;
    }

    function onUpgrade() external pure override {
        revert("step failed");
    }
}

/// Says yes to everything and does nothing.
contract Permissive {
    fallback() external {}
}

contract UpgradeTest is BaseTest {
    address constant A0 = address(0);

    function code(address target) internal view returns (address) {
        return BridgeProxy(payable(target)).currentCode();
    }

    function carryExternal(uint256 n) external {
        carry(n);
    }

    function parts() internal view returns (address[7] memory) {
        return [
            address(hub), address(custody), address(votes), address(sets), address(rpcs), address(tokens), address(book)
        ];
    }

    // ---- BNB

    /// The address, the tokens, what was delivered and today's limit all stay; only the code is new.
    function test_minterUpgradeKeepsEverything() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        uint256 open = outSteem(alice, bob, 10 * ONE, 0);
        signWithdrawal(open, who(0, 1, 2));
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 5 * ONE, alice);
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory first = stored(set, hub.withdrawalDigest(1));
        int256 net = minter.netMinted(T.STEEM);

        uint256 n = vote(T.UPGRADE_REMOTE, address(minter), uint160(address(new MinterV2())), who(0, 1, 2));
        carry(n);
        vm.warp(block.timestamp + 48 hours - 1);
        vm.expectRevert(BridgeMinter.NotReady.selector);
        vm.prank(messenger);
        minter.applyUpgrade();
        assertEq(minter.netMinted(T.STEEM), 0); // a day later the window is empty by itself
        net;
        vm.warp(block.timestamp + 1);
        vm.prank(messenger);
        minter.applyUpgrade();
        confirmAction(n, messenger, who(0, 1, 2));

        assertEq(MinterV2(address(minter)).added(), 7);
        vm.expectRevert(); // the step runs once
        MinterV2(address(minter)).onUpgrade();
        assertEq(minter.setHash(), sets.activeHash());
        assertTrue(minter.isMessenger(messenger));
        assertEq(address(minter.vault()), address(vault));
        assertEq(minter.domainSeparator(), T.minterDomain(REMOTE, address(minter)));
        assertEq(wSTEEM.minter(), address(minter));
        vm.expectRevert(BridgeMinter.AlreadyDelivered.selector);
        vm.prank(messenger);
        minter.deliver(1, T.STEEM, bob, 100 * ONE, set, first);
        deliver(open); // signed before the upgrade, delivered after it
        assertEq(wSTEEM.balanceOf(bob), 105 * ONE);
        confirmReturn(1, who(0, 1, 2)); // sent back before the upgrade
        pay(1);
        backed();
        // Tokens listed later still land where SteemVM expects them.
        MockToken late = new MockToken("Late", "LATE", 18);
        uint32 id = addToken(T.Token(LOCAL, address(late), 18, "Late", "LATE", ONE, ONE, 1));
        assertEq(minter.tokenOf(id), tokens.token(id).remoteToken);
    }

    function test_vaultUpgradeKeepsTheFunds() public {
        MockToken usdt = new MockToken("Tether USD", "USDT", 18);
        usdt.mint(alice, 1_000 * ONE);
        uint32 id = addToken(T.Token(REMOTE, address(usdt), 18, "Tether USD", "USDT", 1_000 * ONE, 500 * ONE, ONE));
        vm.startPrank(alice);
        usdt.approve(address(vault), 1_000 * ONE);
        minter.depositTokens(id, 300 * ONE, bob);
        vm.stopPrank();
        upgradeRemote(address(vault), address(new VaultV2()), who(0, 1, 2));
        assertEq(VaultV2(address(vault)).version(), 2);
        assertEq(vault.controller(), address(minter));
        vm.prank(alice);
        minter.depositTokens(id, 200 * ONE, bob); // same approval as before
        assertEq(vault.locked(address(usdt)), 500 * ONE);
        assertEq(usdt.balanceOf(address(vault)), 500 * ONE);
    }

    /// 75% of the weight, like every other change.
    function test_remoteUpgradeNeeds7500() public {
        address next = address(new MinterV2());
        T.ValidatorSet memory set = activeSet();
        bytes32 h = T.hashAction(at(50), T.UPGRADE_REMOTE, address(minter), uint160(next));
        T.Sig[] memory s = bundle(set, T.digest(minter.domainSeparator(), h), who(0, 1, 3));
        vm.expectRevert(abi.encodeWithSelector(BridgeMinter.NotEnoughWeight.selector, 7_499, 7_500));
        vm.prank(messenger);
        minter.queueUpgrade(at(50), address(minter), next, set, s);
        // And only for the code and the contract that were signed.
        s = bundle(set, T.digest(minter.domainSeparator(), h), who(0, 1, 2));
        address other = release("Minter", 3);
        vm.expectRevert(T.BadSignature.selector);
        vm.prank(messenger);
        minter.queueUpgrade(at(50), address(minter), other, set, s);
        vm.prank(messenger);
        minter.queueUpgrade(at(50), address(minter), next, set, s);
        assertEq(code(address(minter)) == next, false);
    }

    function test_wrongCodeRefusedOnBnb() public {
        address[5] memory bad =
            [bob, address(new Permissive()), deployCode("BridgeVault.sol:BridgeVault"), address(wSTEEM), address(vault)];
        for (uint256 i; i < bad.length; ++i) {
            uint256 n = vote(T.UPGRADE_REMOTE, address(minter), uint160(bad[i]), who(0, 1, 2));
            vm.expectRevert(BridgeMinter.BadTarget.selector);
            this.carryExternal(n);
        }
        // Nor for something that isn't part of the bridge.
        T.ValidatorSet memory set = activeSet();
        address next = address(new MinterV2());
        T.Sig[] memory s = bundle(
            set,
            T.digest(minter.domainSeparator(), T.hashAction(at(50), T.UPGRADE_REMOTE, address(wSTEEM), uint160(next))),
            who(0, 1, 2)
        );
        vm.expectRevert(BridgeMinter.BadTarget.selector);
        vm.prank(messenger);
        minter.queueUpgrade(at(50), address(wSTEEM), next, set, s);
    }

    /// Whoever steals 75% of the keys can sign for new code, but a pause during the wait ends it.
    function test_pauseCancelsAWaitingUpgrade() public {
        uint256 n = vote(T.UPGRADE_REMOTE, address(minter), uint160(address(new MinterV2())), who(0, 1, 2));
        carry(n);
        assertGt(minter.snapshot(1, 0, 1, new uint256[](0)).nextUpgrade.readyAt, 0);
        vm.warp(block.timestamp + 47 hours);
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 2 hours);
        vm.expectRevert(BridgeMinter.NotReady.selector);
        vm.prank(messenger);
        minter.applyUpgrade();
        vm.expectRevert(BridgeMinter.Expired.selector); // nor can it be carried again
        this.carryExternal(n);
    }

    /// One proposed after the pause goes through while everything stands still: that's how a bug gets fixed.
    function test_upgradesWorkWhilePaused() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 1);
        upgradeRemote(address(minter), address(new MinterV2()), who(0, 1, 2));
        upgradeLocal(address(hub), address(new HubV2()), who(0, 1, 2));
        assertEq(MinterV2(address(minter)).added(), 7);
        assertEq(HubV2(address(hub)).added(), 7);
        assertTrue(minter.paused() && hub.paused());
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        vm.prank(vals[0].signer);
        hub.applyVote(u);
        carry(u);
        sendOut(T.STEEM, bob, 10 * ONE);
    }

    /// A mistake is cancelled with a vote for the code in use, and a newer upgrade replaces an older one.
    function test_upgradeCanBeCancelledOrReplaced() public {
        address now_ = code(address(minter));
        carry(vote(T.UPGRADE_REMOTE, address(minter), uint160(address(new MinterV2())), who(0, 1, 2)));
        carry(vote(T.UPGRADE_REMOTE, address(minter), uint160(now_), who(0, 1, 2)));
        vm.warp(block.timestamp + 48 hours);
        vm.expectRevert(BridgeMinter.NotReady.selector);
        vm.prank(messenger);
        minter.applyUpgrade();
        uint256 old = vote(T.UPGRADE_REMOTE, address(minter), uint160(release("Minter", 3)), who(0, 1, 2));
        carry(old);
        address next = address(new MinterV2());
        carry(vote(T.UPGRADE_REMOTE, address(minter), uint160(next), who(0, 1, 2)));
        vm.warp(block.timestamp + 48 hours);
        vm.prank(messenger);
        minter.applyUpgrade();
        assertEq(code(address(minter)), next);
        // The older one can't come back: it isn't the release after this one.
        vm.expectRevert(BridgeMinter.BadTarget.selector);
        this.carryExternal(old);
    }

    /// If the new version's own step fails, nothing changes.
    function test_failedStepChangesNothing() public {
        address before = code(address(minter));
        carry(vote(T.UPGRADE_REMOTE, address(minter), uint160(address(new BadStep())), who(0, 1, 2)));
        vm.warp(block.timestamp + 48 hours);
        vm.expectRevert("step failed");
        vm.prank(messenger);
        minter.applyUpgrade();
        assertEq(code(address(minter)), before);
        sendOut(T.STEEM, bob, 10 * ONE);
    }

    // ---- SteemVM

    function test_everyContractOnSteemVMCanBeUpgraded() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        address[7] memory next = [
            address(new HubV2()),
            address(new CustodyV2()),
            release("Votes", 3),
            release("Sets", 4),
            release("Rpcs", 2),
            release("Tokens", 3),
            release("Fees", 3)
        ];
        bytes32 set = sets.activeHash();
        uint256 count = votes.count();
        for (uint256 i; i < 7; ++i) {
            upgradeLocal(parts()[i], next[i], who(0, 1, 2));
            assertEq(code(parts()[i]), next[i]);
        }
        assertEq(HubV2(address(hub)).added(), 7);
        assertEq(CustodyV2(address(custody)).version(), 2);
        assertEq(custody.locked(T.STEEM), 100 * ONE);
        assertEq(sets.activeHash(), set);
        assertEq(votes.count(), count + 7);
        assertEq(rpcs.list().length, 4);
        sendOut(T.STEEM, bob, 10 * ONE);
        backed();
    }

    function test_localUpgradeWaits() public {
        address next = address(new HubV2());
        uint256 n = vote(T.UPGRADE_LOCAL, address(hub), uint160(next), who(0, 1, 2));
        vm.warp(block.timestamp + 48 hours - 1);
        vm.expectRevert(SvmBridgeVotes.TooEarly.selector);
        vm.prank(vals[0].signer);
        hub.applyVote(n);
        // A pause ends it here too.
        vote(T.PAUSE, A0, 0, who(0, 1, 2));
        vm.warp(block.timestamp + 1);
        vm.expectRevert(SvmBridgeVotes.Expired.selector);
        vm.prank(vals[0].signer);
        hub.applyVote(n);
    }

    function test_localUpgradeCancelledByTheCodeInUse() public {
        address now_ = code(address(custody));
        uint256 n = vote(T.UPGRADE_LOCAL, address(custody), uint160(address(new CustodyV2())), who(0, 1, 2));
        uint256 stop = vote(T.UPGRADE_LOCAL, address(custody), uint160(now_), who(0, 1, 2));
        vm.prank(vals[0].signer);
        hub.applyVote(stop); // no wait
        vm.warp(block.timestamp + 48 hours);
        vm.expectRevert(SvmBridgeVotes.Expired.selector);
        vm.prank(vals[0].signer);
        hub.applyVote(n);
        assertEq(code(address(custody)), now_);
    }

    function test_wrongCodeRefusedOnSteemVM() public {
        address next = address(new HubV2());
        address[4] memory bad = [bob, address(new Permissive()), deployCode("SvmBridgeVotes.sol:SvmBridgeVotes"), A0];
        vm.startPrank(vals[0].signer);
        for (uint256 i; i < bad.length; ++i) {
            vm.expectRevert(SvmBridgeVotes.BadAction.selector);
            votes.propose(T.UPGRADE_LOCAL, address(hub), uint160(bad[i]));
        }
        vm.expectRevert(SvmBridgeVotes.BadAction.selector);
        votes.propose(T.UPGRADE_LOCAL, bob, uint160(next));
        vm.expectRevert(SvmBridgeVotes.BadAction.selector);
        votes.propose(T.UPGRADE_LOCAL, address(minter), uint160(next));
        vm.expectRevert(SvmBridgeVotes.BadAction.selector);
        votes.propose(T.UPGRADE_LOCAL, address(hub), (1 << 160) | uint160(next));
        vm.stopPrank();
    }

    /// If a release breaks the hub, a chain upgrade can still put another one in its place.
    function test_govRescuesABrokenHub() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        address good = code(address(hub));
        upgradeLocal(address(hub), address(new BrokenHub()), who(0, 1, 2));
        vm.expectRevert();
        hub.paused();
        vm.prank(GOV);
        BridgeProxy(payable(address(hub))).upgradeCode(good);
        assertFalse(hub.paused());
        sendOut(T.STEEM, bob, 10 * ONE);
        backed();
    }

    // ---- who may

    /// Nobody else can: no validator, messenger, deployer or stranger. On BNB not even gov's address.
    function test_nobodyElseCanUpgrade() public {
        address[7] memory p = parts();
        address[7] memory who_ = [bob, vals[0].op, vals[0].signer, messenger, address(this), bscDeployer(), treasury];
        address next = address(new HubV2());
        for (uint256 i; i < p.length; ++i) {
            for (uint256 k; k < who_.length; ++k) {
                vm.expectRevert(BridgeProxy.NotUpgrader.selector);
                vm.prank(who_[k]);
                BridgeProxy(payable(p[i])).upgradeCode(next);
            }
            assertTrue(BridgeProxy(payable(p[i])).mayUpgrade(address(hub)));
            assertTrue(BridgeProxy(payable(p[i])).mayUpgrade(GOV));
            assertFalse(BridgeProxy(payable(p[i])).mayUpgrade(A0));
        }
        address[2] memory far = [address(minter), address(vault)];
        for (uint256 i; i < 2; ++i) {
            BridgeProxy x = BridgeProxy(payable(far[i]));
            assertTrue(x.mayUpgrade(address(minter)));
            assertFalse(x.mayUpgrade(GOV) || x.mayUpgrade(A0) || x.mayUpgrade(messenger) || x.mayUpgrade(address(hub)));
            vm.expectRevert(BridgeProxy.NotUpgrader.selector);
            vm.prank(GOV);
            x.upgradeCode(next);
        }
    }

    /// `init` ran in the deployment, and the bare code can't be set up by anyone.
    function test_initOnlyOnce() public {
        bytes4 no = bytes4(keccak256("InvalidInitialization()"));
        uint256[4] memory d = delays();
        T.ValidatorSet memory set = activeSet();
        T.Token[] memory none;
        SvmBridgeHub.Config memory c = hubConfig(address(minter));
        address[2] memory at_ = [address(minter), code(address(minter))];
        for (uint256 i; i < 2; ++i) {
            vm.expectRevert(no);
            BridgeMinter(at_[i]).init(set, vault, bob, bob, 5, none, d);
        }
        at_ = [address(vault), code(address(vault))];
        for (uint256 i; i < 2; ++i) {
            vm.expectRevert(no);
            BridgeVault(at_[i]).init(bob);
        }
        at_ = [address(hub), code(address(hub))];
        for (uint256 i; i < 2; ++i) {
            vm.expectRevert(no);
            SvmBridgeHub(at_[i]).init(c);
        }
        address[] memory a;
        uint256[] memory l;
        at_ = [address(custody), code(address(custody))];
        for (uint256 i; i < 2; ++i) {
            vm.expectRevert(no);
            SvmBridgeCustody(at_[i]).init(bob, bob, 0, a, l, l, new bool[](0));
        }
        at_ = [address(votes), code(address(votes))];
        for (uint256 i; i < 2; ++i) {
            vm.expectRevert(no);
            SvmBridgeVotes(at_[i]).init(bob, custody, sets, rpcs, tokens, 0, 0);
        }
        at_ = [address(sets), code(address(sets))];
        for (uint256 i; i < 2; ++i) {
            vm.expectRevert(no);
            SvmBridgeSets(at_[i]).init(bob, 0);
        }
        at_ = [address(rpcs), code(address(rpcs))];
        for (uint256 i; i < 2; ++i) {
            vm.expectRevert(no);
            SvmBridgeRpcs(at_[i]).init(bob, rpcList());
        }
        at_ = [address(tokens), code(address(tokens))];
        for (uint256 i; i < 2; ++i) {
            vm.expectRevert(no);
            SvmBridgeTokens(at_[i]).init(bob, custody, 5, bob, none, priceRules(0), 0, remoteNames());
        }
        at_ = [address(book), code(address(book))];
        for (uint256 i; i < 2; ++i) {
            vm.expectRevert(no);
            SvmBridgeFees(at_[i]).init(bob, bob, 0, 0);
        }
    }

    /// The proxy's own functions hide any with the same name behind it, so there must be none.
    function test_noNameTwice() public view {
        string[5] memory own = ["upgradeCode(address)", "mayUpgrade(address)", "acceptsCode(address)", "currentCode()", "proxyRights()"];
        string[9] memory files = [
            "SvmBridgeHub", "SvmBridgeCustody", "SvmBridgeVotes", "SvmBridgeSets", "SvmBridgeRpcs", "SvmBridgeTokens",
            "SvmBridgeFees", "BridgeMinter", "BridgeVault"
        ];
        for (uint256 i; i < files.length; ++i) {
            string memory json = vm.readFile(string.concat("out/", files[i], ".sol/", files[i], ".json"));
            string[] memory names = vm.parseJsonKeys(json, ".methodIdentifiers");
            assertGt(names.length, 5);
            for (uint256 k; k < names.length; ++k) {
                for (uint256 o; o < own.length; ++o) {
                    assertTrue(bytes4(keccak256(bytes(names[k]))) != bytes4(keccak256(bytes(own[o]))), names[k]);
                }
            }
        }
    }

    /// The hub refuses to start with helpers that belong to another one.
    function test_hubChecksItsHelpers() public {
        address code_ = deployCode("SvmBridgeHub.sol:SvmBridgeHub");
        SvmBridgeHub.Config memory c = hubConfig(address(minter));
        vm.expectRevert(SvmBridgeHub.BadConfig.selector);
        new BridgeProxy(code_, A0, GOV, abi.encodeCall(SvmBridgeHub.init, (c)));
    }

    /// The oracles vote only for code whose hash is in this file. If it fails: ./export-abi.sh
    function test_publishedCode() public {
        string memory file = vm.readFile("../../oracle/evmbridge/code.json");
        address[9] memory code = [
            deployCode("SvmBridgeHub.sol:SvmBridgeHub"), deployCode("SvmBridgeSets.sol:SvmBridgeSets"), deployCode("SvmBridgeRpcs.sol:SvmBridgeRpcs"),
            deployCode("SvmBridgeTokens.sol:SvmBridgeTokens"), deployCode("SvmBridgeCustody.sol:SvmBridgeCustody"), deployCode("SvmBridgeVotes.sol:SvmBridgeVotes"),
            deployCode("SvmBridgeFees.sol:SvmBridgeFees"), deployCode("BridgeMinter.sol:BridgeMinter"), deployCode("BridgeVault.sol:BridgeVault")
        ];
        string[9] memory names = [".hub", ".sets", ".rpcs", ".tokens", ".custody", ".votes", ".fees", ".minter", ".vault"];
        for (uint256 i; i < 9; ++i) {
            assertEq(sha256(code[i].code), vm.parseJsonBytes32(file, names[i]), names[i]);
        }
    }
}
