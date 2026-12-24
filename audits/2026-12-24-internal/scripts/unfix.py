#!/usr/bin/env python3
"""Takes one fix after another out of a scratch copy and runs the tests that should notice.

usage (in the container, after prepare.py): python3 unfix.py /w/contracts/evm-bridge out.jsonl [name]
"""
import json, re, subprocess, sys

ROOT, OUT = sys.argv[1], sys.argv[2]
ONLY = sys.argv[3] if len(sys.argv) > 3 else None
M, H, V, C, S, F, R, K, P = ('BridgeMinter', 'SvmBridgeHub', 'SvmBridgeVotes', 'SvmBridgeCustody', 'SvmBridgeSets',
                             'SvmBridgeFees', 'SvmBridgeRpcs', 'SvmBridgeTokens', 'BridgeProxy')

# name, what is taken out, [(file, old, new)], tests that should fail
CASES = [
 ('H-1a', 'a payout hands over all gas', [(C, 'if (!_send(to, amount, PAYOUT_GAS)) {', 'if (!_send(to, amount, gasleft())) {')], 'test_H1_'),
 ('H-1b', 'no check that enough gas is left', [(C, 'if (gasleft() < PAYOUT_GAS + PAYOUT_GAS / 32 + 60_000) revert NotEnoughGas();', '')], 'test_H1_'),
 ('H-1c', 'a refused payout reverts, as before', [(C, 'unclaimed[to] += amount;\n                emit Unclaimed(to, amount);', 'revert TransferFailed();')], 'test_H1_'),
 ('H-1d', 'a fee payout hands over all gas', [(C, 'else if (!_send(to, amount, PAYOUT_GAS)) revert TransferFailed();', 'else if (!_send(to, amount, gasleft())) revert TransferFailed();')], 'test_H1_'),
 ('H-2a', 'BNB accepts numbers at most 256 ahead', [(M, 'bytes32 group = _group(kind, target);\n        if (nonce', 'uint256 n_ = uint32(nonce);\n        if (n_ > _top() + 256) revert StaleNonce();\n        if (n_ > _top()) assembly { sstore(0xffffff, n_) }\n        bytes32 group = _group(kind, target);\n        if (nonce'), (M, 'function _group(', 'function _top() private view returns (uint256 t) { assembly { t := sload(0xffffff) } }\n    function _group(')], 'test_H2_|test_M11_'),
 ('H-2b', 'no limit on proposals', [(V, 'if (at > block.timestamp + 1 days) revert TooMany();', '')], 'test_H2_'),
 ('H-3a', 'one unpause vote at a time, and a passed one stays open', [(V, 'keccak256(abi.encode(kind, target, value))]', 'keccak256(abi.encode(kind, target, kind == BridgeTypes.UNPAUSE ? 0 : value))]'), (V, 'if (a.applied || a.carried || !_counts(number, a)) return false;', 'if (a.applied || a.carried) return false;\n        if (a.passedAt != 0) return true;\n        if (!_counts(number, a)) return false;')], 'test_H3_'),
 ('H-3b', "BNB doesn't check which pause is lifted", [(M, 'if (pauseNonce < lastPause() || BridgeTypes', 'if (BridgeTypes')], 'test_H3_'),
 ('H-3c', "SteemVM doesn't check which pause is lifted", [(V, 'if (a.kind == BridgeTypes.UNPAUSE) return a.value >= pauseNonce;', 'if (a.kind == BridgeTypes.UNPAUSE) return true;')], 'test_H3_'),
 ('H-4a', 'a set counts at once', [(M, 'uint64(block.timestamp + setDelay)', 'uint64(block.timestamp)')], 'test_H4_'),
 ('H-4b', "a pause doesn't delete a waiting set", [(M, 'delete nextSet;\n        delete nextUpgrade;', 'delete nextUpgrade;')], 'test_H4_'),
 ('H-4c', 'only messengers carry a pause (also L-1)', [(M, 'allowed = set.signers[i] == msg.sender;', 'allowed = false;')], 'test_H4_|test_L1_'),
 ('H-4d', "a pause doesn't delete a waiting upgrade", [(M, 'delete nextSet;\n        delete nextUpgrade;', 'delete nextSet;')], 'test_H4_|test_pauseCancelsAWaitingUpgrade'),
 ('H-4e', 'an upgrade signed before the pause can be queued again', [(M, 'if (BridgeTypes.timeOf(nonce) <= pausedAt) revert Expired();\n        _action(nonce, BridgeTypes.UPGRADE_REMOTE', '_action(nonce, BridgeTypes.UPGRADE_REMOTE')], 'test_H4_|test_pauseCancelsAWaitingUpgrade'),
 ('H-4f', 'new code runs at once', [(M, 'uint64 readyAt = uint64(block.timestamp + upgradeDelay);', 'uint64 readyAt = uint64(block.timestamp);')], 'test_H4_|test_minterUpgradeKeepsEverything'),
 ('M-1', 'an unpause leaves older pause votes alive', [(V, 'if (a.kind == BridgeTypes.PAUSE) return _nonce(number, a) > lifted;', 'if (a.kind == BridgeTypes.PAUSE) return true;')], 'test_M1_'),
 ('M-1 on BNB', 'BNB accepts a pause older than the last unpause', [(M, 'if (nonce <= lifted) revert StaleNonce();', '')], 'test_M1_|test_H3_|test_pauseThatWasLifted'),
 ('M-3', 'everything recorded is on the list', [(R, '_rpcs[id] = Rpc(provider, url, false);', '_rpcs[id] = Rpc(provider, url, false);\n            _active.push(id);')], 'test_M3_|test_H2_'),
 ('M-4', "messenger changes don't count as proposals", [(V, '_spend(by);\n        return _create(kind, messenger', 'return _create(kind, messenger')], 'test_M4_|test_H2_'),
 ('M-5a', 'SteemVM refuses set updates while paused', [(H, 'function startSetUpdate() external live {', 'function startSetUpdate() external live notPaused {')], 'test_M5_'),
 ('M-5b', 'BNB refuses set updates while paused', [(M, 'if (nextSet.readyAt != 0) revert AlreadyQueued();', 'if (nextSet.readyAt != 0) revert AlreadyQueued();\n        if (paused) revert IsPaused();')], 'test_M5_'),
 ('M-7a', 'a raise can be queued on BNB while paused', [(M, 'if (paused) revert IsPaused();\n            if (BridgeTypes', 'if (BridgeTypes')], 'test_M7_'),
 ('M-7b', 'BNB takes a raise from before the pause', [(M, 'if (BridgeTypes.timeOf(nonce) <= pausedAt) revert Expired();\n            queued', 'queued')], 'test_M7_'),
 ('M-7c', 'a queued raise survives a pause on BNB', [(M, 'if (paused || pausedAt >= q.queuedAt) revert IsPaused();', '')], 'test_M7_'),
 ('M-7d', 'a passed raise survives a pause on SteemVM', [(V, 'if (ends && a.createdAt <= IHubState(hub).pausedAt()) return false;', '')], 'test_M7_'),
 ('M-7e', "custody's waiting raises survive a pause", [(H, 'custody.cancelRaises();', '')], 'test_M7_'),
 ('M-9', 'zero can be delivered', [(M, 'if (paused) revert IsPaused();\n        if (amount == 0) revert BadAmount();\n        _verify', 'if (paused) revert IsPaused();\n        _verify')], 'test_M9_'),
 ('M-10a', 'BNB queues any address as code', [(M, 'if (!BridgeProxy(payable(target)).acceptsCode(code)) revert BadTarget();', '')], 'test_wrongCodeRefused|test_M10_|test_proxyRefusesOtherCode'),
 ('M-10b', 'the proxy takes any code', [(P, 'if (!acceptsCode(next)) revert BadCode();', '')], 'test_wrongCodeRefused|test_M10_|test_proxyRefusesOtherCode'),
 ('M-11', 'BNB accepts votes from the future', [(M, 'time > block.timestamp + CLOCK_SKEW\n                || block', 'block')], 'test_M11_'),
 ('L-3a', 'huge limits on BNB', [(M, 'if (kind != BridgeTypes.SET_TOKEN_OPEN && value > BridgeTypes.MAX_AMOUNT) revert BadAmount();', '')], 'test_L3_'),
 ('L-3b', 'huge limits on SteemVM', [(V, '!tokens.isListed(uint160(target)) || value > BridgeTypes.MAX_AMOUNT) revert BadAction();\n            if (kind', '!tokens.isListed(uint160(target))) revert BadAction();\n            if (kind')], 'test_L3_'),
 ('L-4, L-5', 'signed actions never expire', [(M, 'time > block.timestamp + CLOCK_SKEW\n                || block.timestamp > time + (kind == BridgeTypes.PAUSE ? PAUSE_LIFETIME : ACTION_LIFETIME)', 'time > block.timestamp + CLOCK_SKEW')], 'test_L4_|test_H3_unpauseCarriedTooLate'),
 ('L-6a', 'no limit on tokens on BNB', [(M, '_assetIds.length >= BridgeTypes.MAX_TOKENS || ', '')], 'test_L6_|test_tokenLimitOnBNB'),
 ('L-6b', 'no limit on tokens on SteemVM', [(K, ' || _listed.length >= BridgeTypes.MAX_TOKENS', '')], 'test_L6_|test_tokenLimitOnBNB'),
 ('L-8', "a messenger can't carry its own removal", [(M, 'if (!isMessenger(msg.sender) && msg.sender != messenger) revert OnlyMessenger();\n        _action(nonce, BridgeTypes.REMOVE', 'if (!isMessenger(msg.sender)) revert OnlyMessenger();\n        _action(nonce, BridgeTypes.REMOVE')], 'test_H4_|test_L8_|[mM]essenger'),
 ('L-9', 'a bridge key can set the payee of its validator', [(F, '_payee[msg.sender] = payee;', '_payee[IHubSetsOnly(hub).sets().operatorOf(msg.sender)] = payee;')], 'test_L9_'),
 ('L-11', 'no fee needed', [(F, 'if (forMessenger < messengerFee) revert FeeTooLow(messengerFee);', '')], '[fF]ee'),
 ('L-12', 'a set can confirm itself without signatures', [(H, 'if (!_setSigned[setHash]) revert NotPassed();', '')], 'test_L12_'),
 ('L-12b', 'any stored set can be activated', [(S, 'if (_sets[setHash].nonce != _sets[activeHash].nonce + 1) revert Unknown();', '')], 'test_L12_'),
 ('L-13', 'an overtaken vote that passed stays open', [(V, 'if (a.applied || a.carried || !_counts(number, a)) return false;', 'if (a.applied || a.carried) return false;\n        if (a.passedAt != 0) return true;\n        if (!_counts(number, a)) return false;')], 'test_L13_'),
 ('L-14', 'no grace in the block of the jailing', [(S, 'v.status != 3\n                    && (v.unbondingHeight', '(v.unbondingHeight')], 'test_L14_'),
 ('I-7', 'the fixed minimum may be above the daily limit', [(V, 'if (kind == BridgeTypes.SET_MIN_AMOUNT && value > custody.dailyLimitOf(uint32(uint160(target)))) {\n                revert BadAction();\n            }', '')], '.*'),
 ('I-9a', "BNB doesn't check its addresses", [(M, "svmHub_ == address(0) || svmCustody_ == address(0) || svmChainId_ == 0 || svmChainId_ == block.chainid\n                || vault_", 'vault_')], 'test_I9_'),
 ('I-9b', "the hub doesn't check its parts", [(H, 'c.custody.controller() != me || c.sets.hub() != me || c.rpcs.hub() != me || c.tokens.hub() != me', 'c.tokens.hub() != me')], 'test_I9_|test_hubChecksItsHelpers|test_everyWrongPartIsRefused|test_partOfAnotherHubIsRefused'),
]
# The other way round: a proposed fix for a problem that is still open. Its `open` test must fail then.
PROPOSED = [
 ('proposed M-7', 'a pause ends every vote that waits 48 hours', [
   (V, 'bool ends = a.kind == BridgeTypes.UPGRADE_LOCAL',
    'bool ends = a.kind == BridgeTypes.ADD_RPC || a.kind == BridgeTypes.SET_BRIDGE_FEE\n'
    '            || a.kind == BridgeTypes.SET_MESSENGER_MIN_BALANCE || a.kind == BridgeTypes.UPGRADE_LOCAL')],
  'test_M7_|test_rpc|test_hubSettings'),
 ('proposed M-10', 'an upgrade of BridgeMinter is undone unless the new code still knows the validator set', [
   (M, 'BridgeProxy(payable(n.target)).upgradeCode(n.code);',
    'bytes32 h = setHash;\n        BridgeProxy(payable(n.target)).upgradeCode(n.code);\n'
    '        if (n.target == address(this) && BridgeMinter(address(this)).setHash() != h) revert BadTarget();')],
  'test_M10_|test_minterUpgrade|test_vaultUpgrade'),
 ('proposed H-2', 'no unpause vote counts as a proposal', [
   (V, '(kind == BridgeTypes.UNPAUSE && value == pauseNonce)', 'kind == BridgeTypes.UNPAUSE')], 'test_H2_open_|test_M13_'),
 ('proposed M-1', '`lifted` only goes up', [(V, 'lifted = a.value;', 'if (a.value > lifted) lifted = a.value;')], 'test_M1_open_'),
 ('proposed I-9', 'init checks the delays', [(M, '(vault, svmHub, svmCustody, svmChainId) = (vault_', 'for (uint256 i; i < 4; ++i) if (delays[i] <= CLOCK_SKEW) revert BadTarget();\n        (vault, svmHub, svmCustody, svmChainId) = (vault_')], 'test_I9_open_'),
 # A set signed by 90%, which can also unpause at once, stays. Whoever holds less can't delete it any more.
 ('proposed M-5', 'a pause leaves a set signed by 9000 alone', [
   (M, '_verify(BridgeTypes.hashSetStruct(next), set, sigs, BridgeTypes.THRESHOLD);',
    'uint256 w;\n        for (uint256 i; i < sigs.length; ++i) if (sigs[i].index < set.weights.length) w += set.weights[sigs[i].index];\n'
    '        bool strong = w >= BridgeTypes.FAST_UNPAUSE_THRESHOLD;\n        assembly { sstore(0xfffffe, strong) }\n'
    '        _verify(BridgeTypes.hashSetStruct(next), set, sigs, strong ? BridgeTypes.FAST_UNPAUSE_THRESHOLD : BridgeTypes.THRESHOLD);'),
   (M, 'delete nextSet;\n        delete nextUpgrade;', 'bool strong;\n        assembly { strong := sload(0xfffffe) }\n        if (!strong) delete nextSet;\n        delete nextUpgrade;')],
  'test_M5_|test_H4_'),
]

def run(tests):
    p = subprocess.run(['forge', 'test', '--match-test', tests, '--no-match-test', 'test_publishedCode', '--json'], cwd=ROOT, capture_output=True, text=True, timeout=900)
    line = next((x for x in p.stdout.splitlines() if x.startswith('{"')), None)
    if line is None:
        return None, (p.stdout + p.stderr)[-1500:]
    good, bad = [], []
    for suite, r in json.loads(line).items():
        for name, t in r['test_results'].items():
            (good if t['status'] == 'Success' else bad).append(name.split('(')[0])
    return (good, bad), ''

with open(OUT, 'a') as out:
    for name, what, edits, tests in CASES + PROPOSED:
        if ONLY and not re.fullmatch(ONLY, name):
            continue
        saved = {}
        ok = True
        for f, old, new in edits:
            path = f'{ROOT}/src/{f}.sol'
            text = open(path).read()
            saved.setdefault(path, text)
            n = text.count(old)
            if n == 0 or (n > 1 and 'abi.encode(kind, target, value)' not in old):
                ok = False
                print(name, 'text found', n, 'times:', old[:60])
            open(path, 'w').write(text.replace(old, new))
        try:
            res, err = run(tests) if ok else (None, 'not applied')
        finally:
            for path, text in saved.items():
                open(path, 'w').write(text)
        row = {'fix': name, 'without': what, 'failed': sorted(res[1]) if res else None, 'passed': len(res[0]) if res else None, 'error': err}
        out.write(json.dumps(row) + '\n')
        out.flush()
        print(name, '|', what, '| FAILED:', row['failed'], '| passed', row['passed'], err[-600:], flush=True)
