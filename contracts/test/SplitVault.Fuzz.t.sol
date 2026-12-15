// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {SplitTestBase} from "./SplitVault.Base.t.sol";
import {SplitVault} from "../SplitVault.sol";

contract SplitVaultFuzzTest is SplitTestBase {
    SplitVault internal v;

    function setUp() public override {
        super.setUp();
        v = _std(SplitVault.LockMode.IMMUTABLE);
    }

    function _members() internal view returns (address[3] memory m) {
        m = [alice, bob, carol];
    }

    /// Interleaved deposits and partial claims never over/under-pay beyond 1 base unit.
    function testFuzz_InterleavedDepositsAndClaims(uint256 a, uint256 b, uint256 c, uint256 d, uint16 mask) public {
        uint256[4] memory amts = [bound(a, 1, 1e15), bound(b, 1, 1e15), bound(c, 0, 1e15), bound(d, 1, 1e15)];
        uint16[3] memory sh = [uint16(3333), 3333, 3334];
        address[3] memory m = _members();
        uint256 received;

        for (uint256 i; i < 4; ++i) {
            if (amts[i] != 0) _pay(v, amts[i]);
            received += amts[i];
            for (uint256 j; j < 3; ++j) {
                if ((mask >> (i * 3 + j)) & 1 == 1 && v.claimable(m[j]) > 0) v.claimFor(m[j]);
            }
            // conservation after each step
            assertLe(v.totalPaidOut(), received, "paid more than received");
            assertEq(usdc.balanceOf(address(v)) + v.totalPaidOut(), received);
            for (uint256 j; j < 3; ++j) {
                assertLe(v.claimedGross(m[j]), received * sh[j] / BPS, "over-paid member");
            }
        }
        for (uint256 j; j < 3; ++j) {
            if (v.claimable(m[j]) > 0) v.claimFor(m[j]);
        }

        uint256 sum;
        for (uint256 j; j < 3; ++j) {
            uint256 exact = received * sh[j] / BPS;
            uint256 got = v.claimedGross(m[j]);
            assertLe(got, exact);
            assertLe(exact - got, 1, "member short by more than 1 unit");
            sum += got;
        }
        assertLe(sum, received);
        assertLt(received - sum, 3);
        assertEq(sum, v.totalPaidOut());
        // every paid unit went to a member or the fee receiver
        assertEq(
            usdc.balanceOf(alice) + usdc.balanceOf(bob) + usdc.balanceOf(carol) + usdc.balanceOf(feeReceiver), sum
        );
    }

    function testFuzz_ClaimNetPlusFeeEqualsGross(uint256 amount) public {
        amount = bound(amount, 1e4, 1e18);
        _pay(v, amount);
        uint256 gross = v.claimable(alice);
        vm.assume(gross > 0);
        uint256 fee = gross * 50 / BPS;
        assertEq(v.claimableNet(alice), gross - fee);
        v.claimFor(alice);
        assertEq(usdc.balanceOf(alice), gross - fee);
        assertEq(usdc.balanceOf(feeReceiver), fee);
    }

    /// Across a split update, each member is within 1 unit per epoch of exact entitlement.
    function testFuzz_SplitUpdateEpochs(uint256 d1, uint256 d2, uint16 newAliceBps) public {
        d1 = bound(d1, 1, 1e15);
        d2 = bound(d2, 1, 1e15);
        newAliceBps = uint16(bound(newAliceBps, 1, 9999));
        SplitVault w = _std(SplitVault.LockMode.MULTISIG_MAJORITY);

        _pay(w, d1);
        _applySplit(w, _a2(alice, dave), _s2(newAliceBps, uint16(BPS) - newAliceBps));
        _pay(w, d2);

        address[4] memory all = [alice, bob, carol, dave];
        for (uint256 i; i < 4; ++i) {
            if (w.claimable(all[i]) > 0) w.claimFor(all[i]);
        }
        uint256 exactAlice = d1 * 3333 / BPS + d2 * newAliceBps / BPS;
        assertEq(w.claimedGross(alice), exactAlice);
        assertEq(w.claimedGross(bob), d1 * 3333 / BPS);
        assertEq(w.claimedGross(carol), d1 * 3334 / BPS);
        assertEq(w.claimedGross(dave), d2 * (BPS - newAliceBps) / BPS);

        uint256 paid = w.totalPaidOut();
        assertLe(paid, d1 + d2);
        // dust: < recipientCount per epoch (3 + 2)
        assertLt(d1 + d2 - paid, 5);
    }

    /// Waterfall: treasury gets min(received, cap); members split only the excess; nothing is over-paid.
    function testFuzz_Waterfall_NeverOverpays(uint256 d1, uint256 d2) public {
        d1 = bound(d1, 1, 2000e6);
        d2 = bound(d2, 0, 2000e6);
        uint256 cap = 500e6;
        SplitVault w = _create(_a3(alice, bob, carol), _s3(3333, 3333, 3334), treasury, cap, SplitVault.LockMode.IMMUTABLE);
        _pay(w, d1);
        if (w.waterfallDue() > 0) w.releaseWaterfall();
        if (d2 > 0) _pay(w, d2);
        if (w.waterfallDue() > 0) w.releaseWaterfall();
        address[3] memory m = _members();
        for (uint256 j; j < 3; ++j) {
            if (w.claimable(m[j]) > 0) w.claimFor(m[j]);
        }
        uint256 received = d1 + d2;
        uint256 expectTreasury = received < cap ? received : cap;
        assertEq(usdc.balanceOf(treasury), expectTreasury);
        uint256 dist = received > cap ? received - cap : 0;
        uint256 memberGross = w.claimedGross(alice) + w.claimedGross(bob) + w.claimedGross(carol);
        assertLe(memberGross, dist);
        assertLt(dist - memberGross, 3);
        assertEq(usdc.balanceOf(address(w)), received - expectTreasury - memberGross);
    }

    /// claimFor never pays anyone but the target account.
    function testFuzz_ClaimFor_PaysTargetOnly(address caller, uint256 amount) public {
        vm.assume(caller != address(v) && caller != alice && caller != feeReceiver && caller != address(0));
        amount = bound(amount, 1e4, 1e15);
        _pay(v, amount);
        vm.prank(caller);
        v.claimFor(alice);
        assertEq(usdc.balanceOf(caller), 0);
        assertGt(usdc.balanceOf(alice), 0);
    }
}
