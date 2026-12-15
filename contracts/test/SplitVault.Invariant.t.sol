// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {SplitTestBase} from "./SplitVault.Base.t.sol";
import {SplitVault} from "../SplitVault.sol";
import {MockERC20} from "../test-helpers/MockERC20.sol";

/// Drives deposits, claims, waterfall releases and split updates; tracks ghost totals.
contract SplitHandler is Test {
    SplitVault public vault;
    MockERC20 public usdc;
    address[4] public actors;
    uint256 public ghostDeposited;
    uint256 public ghostTreasuryPaid;
    address public treasury;
    uint256 public updates;

    constructor(SplitVault v, MockERC20 u, address[4] memory a, address treasury_) {
        vault = v;
        usdc = u;
        actors = a;
        treasury = treasury_;
    }

    function deposit(uint256 amount) external {
        amount = bound(amount, 1, 300e6);
        usdc.mint(address(vault), amount);
        ghostDeposited += amount;
    }

    function claim(uint256 idx) external {
        address who = actors[bound(idx, 0, 3)];
        if (vault.claimable(who) == 0) return;
        vault.claimFor(who);
    }

    function release() external {
        uint256 due = vault.waterfallDue();
        if (due == 0) return;
        vault.releaseWaterfall();
        ghostTreasuryPaid += due;
    }

    function updateSplit(uint256 seed) external {
        uint256 pick = seed % 3;
        address[] memory rs;
        uint16[] memory bps;
        if (pick == 0) {
            rs = new address[](3);
            rs[0] = actors[0]; rs[1] = actors[1]; rs[2] = actors[2];
            bps = new uint16[](3);
            bps[0] = 3333; bps[1] = 3333; bps[2] = 3334;
        } else if (pick == 1) {
            rs = new address[](2);
            rs[0] = actors[1]; rs[1] = actors[3];
            bps = new uint16[](2);
            bps[0] = 7001; bps[1] = 2999;
        } else {
            rs = new address[](3);
            rs[0] = actors[0]; rs[1] = actors[2]; rs[2] = actors[3];
            bps = new uint16[](3);
            bps[0] = 1999; bps[1] = 3001; bps[2] = 5000;
        }
        (address[] memory cur,,,) = vault.getRecipients();
        uint256 need = cur.length / 2 + 1;
        vm.prank(cur[0]);
        uint256 id = vault.proposeSplit(rs, bps);
        for (uint256 i = 1; i < need; ++i) {
            vm.prank(cur[i]);
            vault.approve(id);
        }
        vault.execute(id);
        ++updates;
    }
}

contract SplitVaultInvariantTest is SplitTestBase {
    SplitVault internal v;
    SplitHandler internal handler;
    address[4] internal actors;

    function setUp() public override {
        super.setUp();
        v = _create(_a3(alice, bob, carol), _s3(3333, 3333, 3334), treasury, 500e6, SplitVault.LockMode.MULTISIG_MAJORITY);
        actors = [alice, bob, carol, dave];
        handler = new SplitHandler(v, usdc, actors, treasury);
        targetContract(address(handler));
    }

    /// Conservation: every deposited unit is either still in the vault or was paid out.
    function invariant_ConservationOfFunds() public view {
        uint256 outflow = usdc.balanceOf(treasury) + usdc.balanceOf(feeReceiver);
        for (uint256 i; i < 4; ++i) outflow += usdc.balanceOf(actors[i]);
        assertEq(usdc.balanceOf(address(v)) + outflow, handler.ghostDeposited());
        assertEq(v.totalReceived(), handler.ghostDeposited());
        assertLe(v.totalPaidOut(), v.totalReceived());
    }

    /// Solvency: vault balance always covers all outstanding claims plus the treasury's due amount.
    function invariant_VaultSolvent() public view {
        uint256 owed = v.waterfallDue();
        for (uint256 i; i < 4; ++i) owed += v.claimable(actors[i]);
        assertGe(usdc.balanceOf(address(v)), owed);
    }

    /// Paid-out accounting: totalPaidOut = member gross claims + waterfall released.
    function invariant_PaidOutMatchesComponents() public view {
        uint256 grossClaims;
        for (uint256 i; i < 4; ++i) grossClaims += v.claimedGross(actors[i]);
        assertEq(v.totalPaidOut(), grossClaims + v.waterfallReleased());
        assertEq(v.waterfallReleased(), handler.ghostTreasuryPaid());
        assertLe(v.waterfallReleased(), v.waterfallCap());
    }

    /// Shares of the active split always total 10000.
    function invariant_SharesSumTo10000() public view {
        (, uint16[] memory bps,,) = v.getRecipients();
        uint256 total;
        for (uint256 i; i < bps.length; ++i) total += bps[i];
        assertEq(total, BPS);
    }
}
