// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {SplitTestBase} from "./SplitVault.Base.t.sol";
import {SplitVault} from "../SplitVault.sol";
import {MockERC20} from "../test-helpers/MockERC20.sol";

contract SplitVaultPendingFeesTest is SplitTestBase {
    SplitVault internal v;

    event Claimed(address indexed account, uint256 gross, uint256 net, uint256 fee);
    event FeesWithdrawn(address indexed receiver, uint256 amount);

    function setUp() public override {
        super.setUp();
        v = _std(SplitVault.LockMode.MULTISIG_MAJORITY);
    }

    function _fee(uint256 gross) internal view returns (uint256) {
        return gross * v.feeBps() / BPS;
    }

    // ---------- normal path ----------

    function test_NormalClaimsLeavePendingFeesZero() public {
        _pay(v, 1_000e6);
        vm.prank(alice);
        v.claim();
        v.claimFor(bob);
        vm.prank(carol);
        v.claim();
        assertEq(v.pendingFees(), 0);
        assertGt(usdc.balanceOf(feeReceiver), 0);
    }

    function test_WithdrawFeesRevertsWhenNothingPending() public {
        vm.expectRevert(SplitVault.NothingToClaim.selector);
        v.withdrawFees();

        _pay(v, 1_000e6);
        vm.prank(alice);
        v.claim();
        vm.expectRevert(SplitVault.NothingToClaim.selector);
        v.withdrawFees();
    }

    // ---------- blocklisted fee receiver ----------

    function test_ClaimSucceedsAndParksFeeWhenReceiverBlocklisted() public {
        _pay(v, 1_000e6);
        usdc.setBlocked(feeReceiver, true);
        uint256 gross = v.claimable(alice);
        uint256 fee = _fee(gross);
        assertGt(fee, 0);

        vm.expectEmit(true, false, false, true, address(v));
        emit Claimed(alice, gross, gross - fee, fee);
        vm.prank(alice);
        v.claim();

        assertEq(usdc.balanceOf(alice), gross - fee, "member got net");
        assertEq(usdc.balanceOf(feeReceiver), 0, "receiver got nothing");
        assertEq(v.pendingFees(), fee, "fee parked");
        assertEq(v.claimable(alice), 0);
        assertEq(v.claimedGross(alice), gross);
        assertEq(usdc.balanceOf(address(v)), 1_000e6 - (gross - fee));
    }

    function test_ClaimForParksFeeWhenReceiverBlocklisted() public {
        _pay(v, 1_000e6);
        usdc.setBlocked(feeReceiver, true);
        uint256 gross = v.claimable(bob);
        vm.prank(stranger);
        v.claimFor(bob);
        assertEq(usdc.balanceOf(bob), gross - _fee(gross));
        assertEq(v.pendingFees(), _fee(gross));
    }

    function test_ParkingDoesNotDistortOtherMembersOrTotals() public {
        _pay(v, 1_000e6);
        uint256 recvBefore = v.totalReceived();
        uint256 distBefore = v.distributable();
        uint256 bobBefore = v.claimable(bob);
        uint256 carolBefore = v.claimable(carol);
        usdc.setBlocked(feeReceiver, true);

        vm.prank(alice);
        v.claim();

        assertGt(v.pendingFees(), 0);
        assertEq(v.totalReceived(), recvBefore, "totalReceived unchanged");
        assertEq(v.distributable(), distBefore, "distributable unchanged");
        assertEq(v.claimable(bob), bobBefore, "bob entitlement unchanged");
        assertEq(v.claimable(carol), carolBefore, "carol entitlement unchanged");

        // others can still claim in full
        vm.prank(bob);
        v.claim();
        vm.prank(carol);
        v.claim();
        assertEq(usdc.balanceOf(bob), bobBefore - _fee(bobBefore));
        assertEq(usdc.balanceOf(carol), carolBefore - _fee(carolBefore));
        assertEq(v.totalReceived(), recvBefore, "totalReceived still unchanged");
    }

    function test_ParkingDoesNotDistortWaterfall() public {
        SplitVault w = _create(_a3(alice, bob, carol), _s3(3333, 3333, 3334), treasury, 400e6,
            SplitVault.LockMode.MULTISIG_MAJORITY);
        _pay(w, 1_000e6);
        usdc.setBlocked(feeReceiver, true);
        uint256 dueBefore = w.waterfallDue();
        uint256 distBefore = w.distributable();
        vm.prank(alice);
        w.claim();
        assertGt(w.pendingFees(), 0);
        assertEq(w.waterfallDue(), dueBefore);
        assertEq(w.distributable(), distBefore);
        w.releaseWaterfall();
        assertEq(usdc.balanceOf(treasury), 400e6, "treasury gets fee-free cap");
    }

    function test_ParkedFeesAccumulateAcrossClaims() public {
        _pay(v, 1_000e6);
        usdc.setBlocked(feeReceiver, true);
        uint256 expected = _fee(v.claimable(alice)) + _fee(v.claimable(bob));
        vm.prank(alice);
        v.claim();
        vm.prank(bob);
        v.claim();
        assertEq(v.pendingFees(), expected);
    }

    function test_ParkedFeesExcludedFromRevenueOnNewDeposit() public {
        _pay(v, 1_000e6);
        usdc.setBlocked(feeReceiver, true);
        vm.prank(alice);
        v.claim();
        uint256 parked = v.pendingFees();
        _pay(v, 500e6);
        assertEq(v.totalReceived(), 1_500e6, "parked fee is not new revenue");
        assertEq(usdc.balanceOf(address(v)) - parked + v.totalPaidOut(), 1_500e6);
    }

    function test_SplitUpdateWithParkedFeesKeepsAccountingConsistent() public {
        _pay(v, 1_000e6);
        usdc.setBlocked(feeReceiver, true);
        vm.prank(alice);
        v.claim();
        uint256 bobBefore = v.claimable(bob);
        _applySplit(v, _a2(bob, dave), _s2(5000, 5000));
        assertEq(v.claimable(bob), bobBefore, "settled claim preserved");
        _pay(v, 100e6);
        assertEq(v.claimable(dave), 50e6);
    }

    function test_WithdrawFeesRevertsWhileBlocklistedThenSucceedsAfterUnblock() public {
        _pay(v, 1_000e6);
        usdc.setBlocked(feeReceiver, true);
        vm.prank(alice);
        v.claim();
        uint256 parked = v.pendingFees();

        vm.expectRevert(abi.encodeWithSelector(MockERC20.Blocked.selector, feeReceiver));
        v.withdrawFees();
        assertEq(v.pendingFees(), parked, "state rolled back on failure");

        usdc.setBlocked(feeReceiver, false);
        uint256 vaultBefore = usdc.balanceOf(address(v));
        uint256 recvBefore = v.totalReceived();
        vm.expectEmit(true, false, false, true, address(v));
        emit FeesWithdrawn(feeReceiver, parked);
        vm.prank(stranger); // permissionless
        v.withdrawFees();

        assertEq(v.pendingFees(), 0);
        assertEq(usdc.balanceOf(feeReceiver), parked);
        assertEq(usdc.balanceOf(address(v)), vaultBefore - parked);
        assertEq(v.totalReceived(), recvBefore, "withdraw does not change totalReceived");

        vm.expectRevert(SplitVault.NothingToClaim.selector);
        v.withdrawFees();
    }

    function test_FeeFlowsDirectlyAgainAfterUnblock() public {
        _pay(v, 1_000e6);
        usdc.setBlocked(feeReceiver, true);
        vm.prank(alice);
        v.claim();
        uint256 parked = v.pendingFees();
        usdc.setBlocked(feeReceiver, false);
        vm.prank(bob);
        v.claim();
        assertEq(v.pendingFees(), parked, "no new parking");
        assertEq(usdc.balanceOf(feeReceiver), _fee(v.claimedGross(bob)));
    }

    function test_SolvencyWithParkedFees() public {
        _pay(v, 1_000e6);
        usdc.setBlocked(feeReceiver, true);
        vm.prank(alice);
        v.claim();
        uint256 owed = v.claimable(bob) + v.claimable(carol) + v.claimable(alice) + v.pendingFees();
        assertGe(usdc.balanceOf(address(v)), owed);
    }

    // ---------- fuzz ----------

    function testFuzz_ParkedFeeMatchesAndNoDistortion(uint256 amount, bool blockFirst) public {
        amount = bound(amount, 1e3, 1e15);
        _pay(v, amount);
        usdc.setBlocked(feeReceiver, blockFirst);
        uint256 recv = v.totalReceived();
        uint256 gross = v.claimable(alice);
        uint256 bobBefore = v.claimable(bob);
        if (gross == 0) return;
        vm.prank(alice);
        v.claim();
        assertEq(v.pendingFees(), blockFirst ? _fee(gross) : 0);
        assertEq(v.totalReceived(), recv);
        assertEq(v.claimable(bob), bobBefore);
        assertGe(
            usdc.balanceOf(address(v)),
            v.claimable(alice) + v.claimable(bob) + v.claimable(carol) + v.pendingFees()
        );
        if (blockFirst) {
            usdc.setBlocked(feeReceiver, false);
            v.withdrawFees();
            assertEq(v.pendingFees(), 0);
            assertEq(usdc.balanceOf(feeReceiver), _fee(gross));
        }
    }
}
