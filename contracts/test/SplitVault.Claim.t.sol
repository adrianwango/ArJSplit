// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {SplitTestBase} from "./SplitVault.Base.t.sol";
import {SplitVault} from "../SplitVault.sol";

contract SplitVaultClaimTest is SplitTestBase {
    SplitVault internal v;

    function setUp() public override {
        super.setUp();
        v = _std(SplitVault.LockMode.IMMUTABLE);
    }

    // ---- pay then claim ----
    function test_Pay_IncreasesTotalReceived() public {
        _pay(v, 100e6);
        assertEq(v.totalReceived(), 100e6);
        assertEq(v.distributable(), 100e6);
        assertEq(v.claimable(alice), 33_330_000);
    }

    function test_Claim_NetIs99_5Percent_FeeToReceiver() public {
        _pay(v, 100e6);
        // alice gross 33.33 USDC, fee 0.5% = 166_650, net 33_163_350
        assertEq(v.claimableNet(alice), 33_163_350);
        vm.prank(alice);
        v.claim();
        assertEq(usdc.balanceOf(alice), 33_163_350);
        assertEq(usdc.balanceOf(feeReceiver), 166_650);
        assertEq(v.claimedGross(alice), 33_330_000);
        assertEq(v.totalPaidOut(), 33_330_000);
        assertEq(v.claimable(alice), 0);
        assertEq(usdc.balanceOf(address(v)), 100e6 - 33_330_000);
        assertEq(v.totalReceived(), 100e6); // balance + paid unchanged by claims
    }

    function test_Claim_EmitsClaimed() public {
        _pay(v, 100e6);
        vm.expectEmit(true, false, false, true, address(v));
        emit SplitVault.Claimed(alice, 33_330_000, 33_163_350, 166_650);
        vm.prank(alice);
        v.claim();
    }

    function test_Claim_FeeReceiverGetsExactlyOneHalfPercentOfSimpleAmount() public {
        // 2 members 50/50, 200 USDC -> alice gross 100 USDC, fee exactly 0.5
        SplitVault w = _create(_a2(alice, bob), _s2(5000, 5000), address(0), 0, SplitVault.LockMode.IMMUTABLE);
        _pay(w, 200e6);
        vm.prank(alice);
        w.claim();
        assertEq(usdc.balanceOf(alice), 99_500_000);
        assertEq(usdc.balanceOf(feeReceiver), 500_000);
    }

    function test_Claim_ZeroFeeVaultPaysFullGross() public {
        vm.prank(owner);
        factory.setProtocolFee(feeReceiver, 0);
        SplitVault w = _create(_a2(alice, bob), _s2(5000, 5000), address(0), 0, SplitVault.LockMode.IMMUTABLE);
        _pay(w, 10e6);
        vm.prank(alice);
        w.claim();
        assertEq(usdc.balanceOf(alice), 5e6);
        assertEq(usdc.balanceOf(feeReceiver), 0);
    }

    // ---- 3333/3333/3334 split of 100 USDC ----
    function test_Split_100USDC_3333_3333_3334() public {
        _pay(v, 100e6);
        assertEq(v.claimable(alice), 33_330_000);
        assertEq(v.claimable(bob), 33_330_000);
        assertEq(v.claimable(carol), 33_340_000);
        v.claimFor(alice);
        v.claimFor(bob);
        v.claimFor(carol);
        assertEq(usdc.balanceOf(address(v)), 0);
        assertEq(usdc.balanceOf(alice) + usdc.balanceOf(bob) + usdc.balanceOf(carol) + usdc.balanceOf(feeReceiver), 100e6);
        assertEq(usdc.balanceOf(carol), 33_340_000 - 166_700);
    }

    function test_Split_OddAmount_DustBounded() public {
        uint256 amt = 100e6 + 7;
        _pay(v, amt);
        v.claimFor(alice);
        v.claimFor(bob);
        v.claimFor(carol);
        uint256 dust = usdc.balanceOf(address(v));
        assertLt(dust, 3, "dust must be < recipientCount");
        assertEq(v.totalPaidOut() + dust, amt);
        // each member within 1 unit of exact share
        assertApproxEqAbs(v.claimedGross(alice), amt * 3333 / BPS, 1);
        assertApproxEqAbs(v.claimedGross(carol), amt * 3334 / BPS, 1);
    }

    // ---- multiple deposits, interleaved claims ----
    function test_MultipleDeposits_InterleavedClaims_ExactCumulative() public {
        _pay(v, 10e6 + 1);
        v.claimFor(alice);
        _pay(v, 7e6 + 3);
        v.claimFor(bob);
        _pay(v, 1);
        v.claimFor(alice);
        _pay(v, 12_345_679);
        uint256 received = 10e6 + 1 + 7e6 + 3 + 1 + 12_345_679;
        v.claimFor(alice);
        v.claimFor(bob);
        v.claimFor(carol);
        // cumulative flooring: no compounding rounding loss across partial claims
        assertEq(v.claimedGross(alice), received * 3333 / BPS);
        assertEq(v.claimedGross(bob), received * 3333 / BPS);
        assertEq(v.claimedGross(carol), received * 3334 / BPS);
        assertLe(v.totalPaidOut(), received);
        assertLt(received - v.totalPaidOut(), 3);
    }

    function test_ClaimTwice_SecondRevertsUntilNewDeposit() public {
        _pay(v, 100e6);
        vm.prank(alice);
        v.claim();
        vm.prank(alice);
        vm.expectRevert(SplitVault.NothingToClaim.selector);
        v.claim();
        _pay(v, 100e6);
        vm.prank(alice);
        v.claim();
        assertEq(v.claimedGross(alice), 66_660_000);
    }

    // ---- claimFor ----
    function test_ClaimFor_PaysAccountNotCaller() public {
        _pay(v, 100e6);
        vm.prank(stranger);
        v.claimFor(alice);
        assertEq(usdc.balanceOf(alice), 33_163_350);
        assertEq(usdc.balanceOf(stranger), 0);
        assertEq(usdc.balanceOf(feeReceiver), 166_650);
        assertEq(v.claimedGross(stranger), 0);
    }

    function test_ClaimFor_EmitsForAccount() public {
        _pay(v, 100e6);
        vm.expectEmit(true, false, false, true, address(v));
        emit SplitVault.Claimed(bob, 33_330_000, 33_163_350, 166_650);
        vm.prank(stranger);
        v.claimFor(bob);
    }

    // ---- NothingToClaim ----
    function test_Claim_NothingToClaimWhenEmpty() public {
        vm.prank(alice);
        vm.expectRevert(SplitVault.NothingToClaim.selector);
        v.claim();
    }

    function test_Claim_NonRecipientNothingToClaim() public {
        _pay(v, 100e6);
        vm.prank(stranger);
        vm.expectRevert(SplitVault.NothingToClaim.selector);
        v.claim();
    }

    function test_ClaimFor_NothingToClaim() public {
        vm.expectRevert(SplitVault.NothingToClaim.selector);
        v.claimFor(alice);
        vm.expectRevert(SplitVault.NothingToClaim.selector);
        v.claimFor(address(0));
    }

    function test_Claim_TinyAmountThatFloorsToZeroReverts() public {
        _pay(v, 1); // 1 * 3333 / 10000 = 0
        vm.prank(alice);
        vm.expectRevert(SplitVault.NothingToClaim.selector);
        v.claim();
    }

    // ---- waterfall ----
    function _wf() internal returns (SplitVault w) {
        w = _create(_a3(alice, bob, carol), _s3(3333, 3333, 3334), treasury, 500e6, SplitVault.LockMode.IMMUTABLE);
    }

    function test_Waterfall_FirstCapGoesToTreasuryThenSplit() public {
        SplitVault w = _wf();
        _pay(w, 1000e6);
        assertEq(w.waterfallDue(), 500e6);
        assertEq(w.distributable(), 500e6);

        vm.expectEmit(true, false, false, true, address(w));
        emit SplitVault.WaterfallReleased(treasury, 500e6);
        vm.prank(stranger); // anyone
        w.releaseWaterfall();

        assertEq(usdc.balanceOf(treasury), 500e6); // fee-free
        assertEq(w.waterfallReleased(), 500e6);
        assertEq(w.waterfallDue(), 0);

        w.claimFor(alice);
        w.claimFor(bob);
        w.claimFor(carol);
        // members split the 500 USDC remainder
        assertEq(w.claimedGross(alice), 166_650_000);
        assertEq(w.claimedGross(bob), 166_650_000);
        assertEq(w.claimedGross(carol), 166_700_000);
        assertEq(usdc.balanceOf(address(w)), 0);
        assertEq(usdc.balanceOf(feeReceiver), 500e6 * 50 / BPS);
    }

    function test_Waterfall_PartialFill() public {
        SplitVault w = _wf();
        _pay(w, 300e6);
        assertEq(w.waterfallDue(), 300e6);
        assertEq(w.distributable(), 0);
        assertEq(w.claimable(alice), 0);
        w.releaseWaterfall();
        assertEq(usdc.balanceOf(treasury), 300e6);
        assertEq(w.waterfallDue(), 0);
        vm.expectRevert(SplitVault.NothingToClaim.selector);
        w.releaseWaterfall();
        vm.expectRevert(SplitVault.NothingToClaim.selector);
        w.claimFor(alice);

        // second deposit completes the cap and overflows into distribution
        _pay(w, 400e6);
        assertEq(w.waterfallDue(), 200e6);
        assertEq(w.distributable(), 200e6);
        w.releaseWaterfall();
        assertEq(usdc.balanceOf(treasury), 500e6);
        assertEq(w.claimable(carol), 200e6 * 3334 / BPS);
        // further revenue is all distributable; no more waterfall
        _pay(w, 100e6);
        assertEq(w.waterfallDue(), 0);
        assertEq(w.distributable(), 300e6);
    }

    function test_Waterfall_MembersCanClaimBeforeRelease_Solvent() public {
        SplitVault w = _wf();
        _pay(w, 1000e6);
        w.claimFor(alice);
        w.claimFor(bob);
        w.claimFor(carol);
        w.releaseWaterfall(); // treasury is still fully funded
        assertEq(usdc.balanceOf(treasury), 500e6);
        assertEq(usdc.balanceOf(address(w)), 0);
    }

    function test_ReleaseWaterfall_NoCapReverts() public {
        _pay(v, 100e6);
        assertEq(v.waterfallDue(), 0);
        vm.expectRevert(SplitVault.NothingToClaim.selector);
        v.releaseWaterfall();
    }

    function test_ReleaseWaterfall_NothingReceivedReverts() public {
        SplitVault w = _wf();
        vm.expectRevert(SplitVault.NothingToClaim.selector);
        w.releaseWaterfall();
    }

    // ---- views ----
    function test_GetRecipients_ReflectsClaims() public {
        _pay(v, 100e6);
        vm.prank(alice);
        v.claim();
        (, uint16[] memory bps, uint256[] memory cg, uint256[] memory cl) = v.getRecipients();
        assertEq(bps[0], 3333);
        assertEq(cg[0], 33_330_000);
        assertEq(cl[0], 0);
        assertEq(cl[2], 33_340_000);
        (,,,,,,, uint256 received, uint256 paidOut,,) = v.summary();
        assertEq(received, 100e6);
        assertEq(paidOut, 33_330_000);
    }
}
