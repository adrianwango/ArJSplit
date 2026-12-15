// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {SplitTestBase} from "./SplitVault.Base.t.sol";
import {SplitVault} from "../SplitVault.sol";
import {MockERC20} from "../test-helpers/MockERC20.sol";

contract SplitVaultGovernanceTest is SplitTestBase {
    SplitVault.LockMode internal constant MAJ = SplitVault.LockMode.MULTISIG_MAJORITY;
    SplitVault.LockMode internal constant UNA = SplitVault.LockMode.MULTISIG_UNANIMOUS;
    SplitVault.LockMode internal constant IMM = SplitVault.LockMode.IMMUTABLE;

    function _propose(SplitVault v, address who) internal returns (uint256 id) {
        vm.prank(who);
        id = v.proposeSplit(_a2(alice, dave), _s2(5000, 5000));
    }

    function _approve(SplitVault v, uint256 id, address who) internal {
        vm.prank(who);
        v.approve(id);
    }

    // ---- IMMUTABLE ----
    function test_Immutable_ProposeSplitReverts() public {
        SplitVault v = _std(IMM);
        vm.prank(alice);
        vm.expectRevert(SplitVault.SplitLocked.selector);
        v.proposeSplit(_a2(alice, dave), _s2(5000, 5000));
    }

    function test_Immutable_ThresholdForSplitReverts_RescueStillWorks() public {
        SplitVault v = _std(IMM);
        vm.expectRevert(SplitVault.SplitLocked.selector);
        v.threshold(SplitVault.ProposalKind.SPLIT_UPDATE);
        assertEq(v.threshold(SplitVault.ProposalKind.RESCUE), 2);
    }

    // ---- thresholds ----
    function test_Majority_Threshold() public {
        assertEq(_std(MAJ).threshold(SplitVault.ProposalKind.SPLIT_UPDATE), 2); // 3 members
        SplitVault four = _create(_a2(alice, bob), _s2(5000, 5000), address(0), 0, MAJ);
        assertEq(four.threshold(SplitVault.ProposalKind.SPLIT_UPDATE), 2); // 2/2+1 = 2 (strict majority)
    }

    function test_Unanimous_Threshold() public {
        assertEq(_std(UNA).threshold(SplitVault.ProposalKind.SPLIT_UPDATE), 3);
    }

    function test_Majority_NeedsTwoOfThree() public {
        SplitVault v = _std(MAJ);
        uint256 id = _propose(v, alice);
        vm.expectRevert(abi.encodeWithSelector(SplitVault.InsufficientApprovals.selector, 1, 2));
        v.execute(id);
        _approve(v, id, bob);
        vm.expectEmit(true, false, false, true, address(v));
        emit SplitVault.ProposalExecuted(id);
        v.execute(id);
        assertEq(v.splitVersion(), 1);
        assertEq(v.shares(dave), 5000);
        assertEq(v.shares(alice), 5000);
        assertEq(v.shares(bob), 0);
        assertTrue(v.isRecipient(dave));
        assertFalse(v.isRecipient(bob));
    }

    function test_Unanimous_NeedsAllThree() public {
        SplitVault v = _std(UNA);
        uint256 id = _propose(v, alice);
        _approve(v, id, bob);
        vm.expectRevert(abi.encodeWithSelector(SplitVault.InsufficientApprovals.selector, 2, 3));
        v.execute(id);
        _approve(v, id, carol);
        v.execute(id);
        assertEq(v.splitVersion(), 1);
    }

    function test_SingleRecipientVault_ProposerAloneExecutes() public {
        address[] memory one = new address[](1);
        one[0] = alice;
        uint16[] memory s1 = new uint16[](1);
        s1[0] = 10_000;
        SplitVault v = _create(one, s1, address(0), 0, UNA);
        vm.prank(alice);
        uint256 id = v.proposeSplit(_a2(alice, bob), _s2(1, 9999));
        v.execute(id);
        assertEq(v.shares(bob), 9999);
    }

    // ---- events / proposal data ----
    function test_ProposeSplit_EmitsAndStoresProposal() public {
        SplitVault v = _std(MAJ);
        vm.expectEmit(true, true, false, true, address(v));
        emit SplitVault.ProposalCreated(1, SplitVault.ProposalKind.SPLIT_UPDATE, alice);
        vm.expectEmit(true, true, false, true, address(v));
        emit SplitVault.ProposalApproved(1, alice, 1);
        uint256 id = _propose(v, alice);
        assertEq(id, 1);
        assertEq(v.proposalCount(), 1);
        SplitVault.Proposal memory p = v.getProposal(id);
        assertEq(uint8(p.kind), uint8(SplitVault.ProposalKind.SPLIT_UPDATE));
        assertEq(p.proposer, alice);
        assertEq(p.approvals, 1);
        assertEq(p.version, 0);
        assertFalse(p.executed);
        assertFalse(p.cancelled);
        assertEq(p.newRecipients.length, 2);
        assertEq(p.newRecipients[1], dave);
        assertEq(p.newShares[0], 5000);
        assertTrue(v.hasApproved(id, alice));
        assertFalse(v.hasApproved(id, bob));
    }

    function test_Approve_EmitsAndCounts() public {
        SplitVault v = _std(MAJ);
        uint256 id = _propose(v, alice);
        vm.expectEmit(true, true, false, true, address(v));
        emit SplitVault.ProposalApproved(id, bob, 2);
        _approve(v, id, bob);
        assertEq(v.getProposal(id).approvals, 2);
        assertTrue(v.hasApproved(id, bob));
    }

    function test_SplitUpdated_EventAndRegistryNotified() public {
        SplitVault v = _std(MAJ);
        uint256 id = _propose(v, alice);
        _approve(v, id, bob);
        vm.expectEmit(false, false, false, true, address(v));
        emit SplitVault.SplitUpdated(1, _a2(alice, dave), _s2(5000, 5000));
        v.execute(id);
        assertEq(factory.getVaultsOfMember(dave)[0], address(v));
    }

    function test_GetProposal_InvalidIdReverts() public {
        SplitVault v = _std(MAJ);
        vm.expectRevert(abi.encodeWithSelector(SplitVault.InvalidProposal.selector, 0));
        v.getProposal(0);
        vm.expectRevert(abi.encodeWithSelector(SplitVault.InvalidProposal.selector, 1));
        v.getProposal(1);
    }

    // ---- validation of proposed split ----
    function test_ProposeSplit_ValidatesNewSplit() public {
        SplitVault v = _std(MAJ);
        vm.startPrank(alice);
        vm.expectRevert(abi.encodeWithSelector(SplitVault.InvalidShareTotal.selector, 9000));
        v.proposeSplit(_a2(alice, dave), _s2(5000, 4000));
        vm.expectRevert(abi.encodeWithSelector(SplitVault.DuplicateRecipient.selector, alice));
        v.proposeSplit(_a2(alice, alice), _s2(5000, 5000));
        vm.expectRevert(abi.encodeWithSelector(SplitVault.ZeroShare.selector, dave));
        v.proposeSplit(_a2(alice, dave), _s2(10_000, 0));
        vm.expectRevert(SplitVault.ZeroAddress.selector);
        v.proposeSplit(_a2(alice, address(0)), _s2(5000, 5000));
        vm.expectRevert(SplitVault.LengthMismatch.selector);
        v.proposeSplit(_a2(alice, dave), _s3(5000, 4000, 1000));
        vm.expectRevert(SplitVault.InvalidRecipientCount.selector);
        v.proposeSplit(new address[](0), new uint16[](0));
        vm.stopPrank();
    }

    // ---- access: only recipients ----
    function test_OnlyRecipients_CanProposeApproveCancel() public {
        SplitVault v = _std(MAJ);
        uint256 id = _propose(v, alice);

        vm.startPrank(stranger);
        vm.expectRevert(SplitVault.NotRecipient.selector);
        v.proposeSplit(_a2(alice, dave), _s2(5000, 5000));
        vm.expectRevert(SplitVault.NotRecipient.selector);
        v.proposeRescue(address(1), stranger);
        vm.expectRevert(SplitVault.NotRecipient.selector);
        v.approve(id);
        vm.expectRevert(SplitVault.NotRecipient.selector);
        v.cancel(id);
        vm.stopPrank();
    }

    function test_Approve_DoubleApprovalReverts() public {
        SplitVault v = _std(MAJ);
        uint256 id = _propose(v, alice);
        // proposer already approved
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(SplitVault.AlreadyApproved.selector, id));
        v.approve(id);
        _approve(v, id, bob);
        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(SplitVault.AlreadyApproved.selector, id));
        v.approve(id);
        assertEq(v.getProposal(id).approvals, 2);
    }

    function test_Approve_InvalidProposalReverts() public {
        SplitVault v = _std(MAJ);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(SplitVault.InvalidProposal.selector, 5));
        v.approve(5);
    }

    // ---- cancel ----
    function test_Cancel_ByProposerBlocksFurtherUse() public {
        SplitVault v = _std(MAJ);
        uint256 id = _propose(v, alice);
        vm.expectEmit(true, false, false, true, address(v));
        emit SplitVault.ProposalCancelled(id);
        vm.prank(alice);
        v.cancel(id);
        assertTrue(v.getProposal(id).cancelled);

        vm.expectRevert(abi.encodeWithSelector(SplitVault.ProposalNotPending.selector, id));
        v.execute(id);
        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(SplitVault.ProposalNotPending.selector, id));
        v.approve(id);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(SplitVault.ProposalNotPending.selector, id));
        v.cancel(id);
    }

    function test_Cancel_NonProposerRecipientReverts() public {
        SplitVault v = _std(MAJ);
        uint256 id = _propose(v, alice);
        vm.prank(bob);
        vm.expectRevert(SplitVault.NotProposer.selector);
        v.cancel(id);
    }

    function test_Execute_Twice_Reverts() public {
        SplitVault v = _std(MAJ);
        uint256 id = _propose(v, alice);
        _approve(v, id, bob);
        v.execute(id);
        vm.expectRevert(abi.encodeWithSelector(SplitVault.ProposalNotPending.selector, id));
        v.execute(id);
    }

    function test_Execute_InvalidIdReverts() public {
        SplitVault v = _std(MAJ);
        vm.expectRevert(abi.encodeWithSelector(SplitVault.InvalidProposal.selector, 1));
        v.execute(1);
    }

    function test_Execute_CallableByAnyoneOnceApproved() public {
        SplitVault v = _std(MAJ);
        uint256 id = _propose(v, alice);
        _approve(v, id, bob);
        vm.prank(stranger);
        v.execute(id);
        assertEq(v.splitVersion(), 1);
    }

    // ---- stale proposals ----
    function test_StaleProposal_RevertsAfterSplitUpdate() public {
        SplitVault v = _std(MAJ);
        uint256 first = _propose(v, alice);
        vm.prank(bob);
        uint256 second = v.proposeSplit(_a2(bob, carol), _s2(4000, 6000));
        _approve(v, first, bob);
        _approve(v, second, carol); // second now has 2 approvals too

        v.execute(first);

        vm.expectRevert(abi.encodeWithSelector(SplitVault.StaleProposal.selector, second));
        v.execute(second);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(SplitVault.StaleProposal.selector, second));
        v.approve(second);
        vm.prank(alice); // bob (proposer of `second`) was removed by the update
        vm.expectRevert(abi.encodeWithSelector(SplitVault.StaleProposal.selector, second));
        v.cancel(second);
        vm.prank(bob);
        vm.expectRevert(SplitVault.NotRecipient.selector);
        v.cancel(second);
    }

    function test_StaleRescueProposal_RevertsAfterSplitUpdate() public {
        SplitVault v = _std(MAJ);
        MockERC20 other = new MockERC20("O", "O");
        vm.prank(alice);
        uint256 rescueId = v.proposeRescue(address(other), stranger);
        uint256 splitId = _propose(v, alice);
        _approve(v, splitId, bob);
        _approve(v, rescueId, bob);
        v.execute(splitId);
        vm.expectRevert(abi.encodeWithSelector(SplitVault.StaleProposal.selector, rescueId));
        v.execute(rescueId);
    }

    // ---- removed members lose governance rights ----
    function test_RemovedMember_CannotProposeOrApprove() public {
        SplitVault v = _std(MAJ);
        uint256 id = _propose(v, alice);
        _approve(v, id, bob);
        v.execute(id); // bob & carol removed
        vm.prank(bob);
        vm.expectRevert(SplitVault.NotRecipient.selector);
        v.proposeSplit(_a2(alice, bob), _s2(5000, 5000));
        // dave (new) can propose
        vm.prank(dave);
        v.proposeSplit(_a2(alice, bob), _s2(5000, 5000));
    }

    // ---- settle-before-change ----
    function test_SplitUpdate_SettlesOldRevenueAtOldRatios() public {
        SplitVault v = _std(MAJ);
        _pay(v, 100e6); // old ratios: 33.33 / 33.33 / 33.34

        _applySplit(v, _a2(alice, dave), _s2(5000, 5000)); // bob & carol removed

        // old revenue untouched by the new ratios
        assertEq(v.claimable(alice), 33_330_000);
        assertEq(v.claimable(bob), 33_330_000);
        assertEq(v.claimable(carol), 33_340_000);
        assertEq(v.claimable(dave), 0);

        _pay(v, 100e6); // new ratios: 50 / 50
        assertEq(v.claimable(alice), 33_330_000 + 50e6);
        assertEq(v.claimable(dave), 50e6);
        // removed members get nothing from new revenue
        assertEq(v.claimable(bob), 33_330_000);
        assertEq(v.claimable(carol), 33_340_000);
    }

    function test_RemovedMember_CanStillClaimAccrued() public {
        SplitVault v = _std(MAJ);
        _pay(v, 100e6);
        _applySplit(v, _a2(alice, dave), _s2(5000, 5000));
        _pay(v, 100e6);

        vm.prank(bob);
        v.claim();
        assertEq(usdc.balanceOf(bob), 33_163_350);
        v.claimFor(carol);
        assertEq(usdc.balanceOf(carol), 33_340_000 - 166_700);
        assertEq(v.claimable(bob), 0);
        // still nothing more for removed members after later revenue
        _pay(v, 100e6);
        vm.prank(bob);
        vm.expectRevert(SplitVault.NothingToClaim.selector);
        v.claim();

        // everyone else can claim; vault stays solvent
        v.claimFor(alice);
        v.claimFor(dave);
        assertEq(v.claimedGross(alice), 33_330_000 + 100e6);
        assertEq(v.claimedGross(dave), 100e6);
        assertLt(usdc.balanceOf(address(v)), 3);
    }

    function test_SplitUpdate_ClaimsBeforeUpdateAreNotDoubleCounted() public {
        SplitVault v = _std(MAJ);
        _pay(v, 100e6);
        vm.prank(alice);
        v.claim(); // claimed 33.33 gross
        _applySplit(v, _a2(alice, bob), _s2(2000, 8000));
        assertEq(v.claimable(alice), 0);
        _pay(v, 100e6);
        assertEq(v.claimable(alice), 20e6);
        assertEq(v.claimable(bob), 33_330_000 + 80e6);
        assertEq(v.claimable(carol), 33_340_000);
    }

    function test_SplitUpdate_NoRevenueYet_NewSplitOnlyApplies() public {
        SplitVault v = _std(MAJ);
        _applySplit(v, _a2(alice, dave), _s2(7000, 3000));
        _pay(v, 10e6);
        assertEq(v.claimable(alice), 7e6);
        assertEq(v.claimable(dave), 3e6);
        assertEq(v.claimable(bob), 0);
    }

    function test_SplitUpdate_WithWaterfall_AccountsOnlyPostCapRevenue() public {
        SplitVault v = _create(_a3(alice, bob, carol), _s3(3333, 3333, 3334), treasury, 500e6, MAJ);
        _pay(v, 700e6); // 200 distributable
        _applySplit(v, _a2(alice, dave), _s2(5000, 5000));
        assertEq(v.claimable(bob), 200e6 * 3333 / BPS);
        _pay(v, 100e6); // all distributable (cap already filled)
        assertEq(v.claimable(dave), 50e6);
        assertEq(v.waterfallDue(), 500e6); // nothing released yet
    }

    function test_ReAddedMember_KeepsOldAccrualPlusNew() public {
        SplitVault v = _std(MAJ);
        _pay(v, 100e6);
        _applySplit(v, _a2(alice, dave), _s2(5000, 5000)); // bob removed
        _pay(v, 100e6);
        _applySplit(v, _a2(bob, dave), _s2(5000, 5000)); // bob back
        _pay(v, 100e6);
        assertEq(v.claimable(bob), 33_330_000 + 50e6);
        assertEq(v.claimable(alice), 33_330_000 + 50e6);
        assertEq(v.claimable(dave), 50e6 + 50e6);
        assertEq(v.splitVersion(), 2);
    }

    // ---- rescue ----
    function _rescueSetup() internal returns (SplitVault v, MockERC20 other) {
        v = _std(MAJ);
        other = new MockERC20("Other", "OTH");
        other.mint(address(v), 50e6);
    }

    function test_Rescue_MajorityMovesTokenToTo() public {
        (SplitVault v, MockERC20 other) = _rescueSetup();
        address to = makeAddr("rescueTo");
        vm.prank(alice);
        uint256 id = v.proposeRescue(address(other), to);
        SplitVault.Proposal memory p = v.getProposal(id);
        assertEq(uint8(p.kind), uint8(SplitVault.ProposalKind.RESCUE));
        assertEq(p.token, address(other));
        assertEq(p.to, to);

        vm.expectRevert(abi.encodeWithSelector(SplitVault.InsufficientApprovals.selector, 1, 2));
        v.execute(id);

        _approve(v, id, bob);
        vm.expectEmit(true, true, false, true, address(v));
        emit SplitVault.ERC20Rescued(address(other), to, 50e6);
        v.execute(id);
        assertEq(other.balanceOf(to), 50e6);
        assertEq(other.balanceOf(address(v)), 0);
        assertEq(other.balanceOf(alice), 0); // not to the proposer
        assertEq(other.balanceOf(stranger), 0); // nor the executor
    }

    function test_Rescue_NeverNeedsMoreThanMajorityEvenWhenUnanimousVault() public {
        SplitVault v = _std(UNA);
        MockERC20 other = new MockERC20("Other", "OTH");
        other.mint(address(v), 5e6);
        vm.prank(alice);
        uint256 id = v.proposeRescue(address(other), dave);
        _approve(v, id, bob);
        v.execute(id);
        assertEq(other.balanceOf(dave), 5e6);
    }

    function test_Rescue_WorksInImmutableMode() public {
        SplitVault v = _std(IMM);
        MockERC20 other = new MockERC20("Other", "OTH");
        other.mint(address(v), 5e6);
        vm.prank(alice);
        uint256 id = v.proposeRescue(address(other), dave);
        _approve(v, id, carol);
        v.execute(id);
        assertEq(other.balanceOf(dave), 5e6);
    }

    function test_Rescue_UsdcTokenReverts() public {
        SplitVault v = _std(MAJ);
        vm.prank(alice);
        vm.expectRevert(SplitVault.InvalidRescueToken.selector);
        v.proposeRescue(address(usdc), dave);
    }

    function test_Rescue_ZeroTokenOrZeroToReverts() public {
        SplitVault v = _std(MAJ);
        vm.startPrank(alice);
        vm.expectRevert(SplitVault.InvalidRescueToken.selector);
        v.proposeRescue(address(0), dave);
        vm.expectRevert(SplitVault.ZeroAddress.selector);
        v.proposeRescue(address(1234), address(0));
        vm.stopPrank();
    }

    function test_Rescue_DoesNotTouchUsdcRevenue() public {
        (SplitVault v, MockERC20 other) = _rescueSetup();
        _pay(v, 100e6);
        vm.prank(alice);
        uint256 id = v.proposeRescue(address(other), dave);
        _approve(v, id, bob);
        v.execute(id);
        assertEq(usdc.balanceOf(address(v)), 100e6);
        assertEq(v.claimable(alice), 33_330_000);
    }
}
