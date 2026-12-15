// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {SplitTestBase} from "./SplitVault.Base.t.sol";
import {SplitVault} from "../SplitVault.sol";
import {MockERC20} from "../test-helpers/MockERC20.sol";

/// Deposits, claims, toggles the fee receiver's blocklist status and withdraws parked fees.
contract PendingFeesHandler is Test {
    SplitVault public vault;
    MockERC20 public usdc;
    address public feeReceiver;
    address[3] public actors;
    uint256 public ghostDeposited;
    uint256 public ghostParked; // sum of fees parked, minus withdrawn

    constructor(SplitVault v, MockERC20 u, address[3] memory a, address feeReceiver_) {
        vault = v;
        usdc = u;
        actors = a;
        feeReceiver = feeReceiver_;
    }

    function deposit(uint256 amount) external {
        amount = bound(amount, 1, 300e6);
        usdc.mint(address(vault), amount);
        ghostDeposited += amount;
    }

    function setBlocked(bool blocked) external {
        usdc.setBlocked(feeReceiver, blocked);
    }

    function claim(uint256 idx) external {
        address who = actors[bound(idx, 0, 2)];
        if (vault.claimable(who) == 0) return;
        uint256 before = vault.pendingFees();
        uint256 gross = vault.claimable(who);
        vault.claimFor(who);
        uint256 parked = vault.pendingFees() - before;
        // parked is either nothing or exactly the fee
        assertTrue(parked == 0 || parked == gross * vault.feeBps() / 10_000);
        ghostParked += parked;
    }

    function withdrawFees() external {
        uint256 amt = vault.pendingFees();
        if (amt == 0) return;
        if (usdc.isBlocked(feeReceiver)) {
            vm.expectRevert();
            vault.withdrawFees();
            return;
        }
        vault.withdrawFees();
        ghostParked -= amt;
    }
}

contract SplitVaultPendingFeesInvariantTest is SplitTestBase {
    SplitVault internal v;
    PendingFeesHandler internal handler;
    address[3] internal actors;

    function setUp() public override {
        super.setUp();
        v = _std(SplitVault.LockMode.IMMUTABLE);
        actors = [alice, bob, carol];
        handler = new PendingFeesHandler(v, usdc, actors, feeReceiver);
        targetContract(address(handler));
    }

    /// Solvency: balance covers unpaid member entitlements plus parked fees.
    function invariant_BalanceCoversClaimsAndPendingFees() public view {
        uint256 owed = v.pendingFees();
        for (uint256 i; i < 3; ++i) owed += v.claimable(actors[i]);
        assertGe(usdc.balanceOf(address(v)), owed);
    }

    /// Parking never changes how much revenue the vault believes it received.
    function invariant_TotalReceivedEqualsDeposits() public view {
        assertEq(v.totalReceived(), handler.ghostDeposited());
    }

    /// pendingFees tracks exactly the fees parked and not yet withdrawn.
    function invariant_PendingFeesMatchGhost() public view {
        assertEq(v.pendingFees(), handler.ghostParked());
    }

    /// Conservation of funds across vault, members and fee receiver.
    function invariant_Conservation() public view {
        uint256 total = usdc.balanceOf(address(v)) + usdc.balanceOf(feeReceiver);
        for (uint256 i; i < 3; ++i) total += usdc.balanceOf(actors[i]);
        assertEq(total, handler.ghostDeposited());
    }
}
