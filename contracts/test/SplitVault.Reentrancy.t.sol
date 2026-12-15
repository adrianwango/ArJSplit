// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {SplitVault} from "../SplitVault.sol";
import {ArcSplitFactory} from "../ArcSplitFactory.sol";
import {ReentrantUSDC, ReentrantAttacker} from "../test-helpers/ReentrancyMocks.sol";

contract SplitVaultReentrancyTest is Test {
    ReentrantUSDC internal evil;
    ReentrantAttacker internal attacker;
    address internal bob = makeAddr("bob");
    address internal alice = makeAddr("alice");
    address internal owner = makeAddr("owner");
    address internal creator = makeAddr("creator");
    address internal normalFeeReceiver = makeAddr("normalFeeReceiver");

    function _factory(address feeRecv) internal returns (ArcSplitFactory) {
        SplitVault impl = new SplitVault(IERC20(address(evil)));
        return new ArcSplitFactory(owner, address(impl), feeRecv, 50);
    }

    function _vault(ArcSplitFactory f, address a, address b) internal returns (SplitVault) {
        address[] memory rs = new address[](2);
        rs[0] = a;
        rs[1] = b;
        uint16[] memory bps = new uint16[](2);
        bps[0] = 5000;
        bps[1] = 5000;
        vm.prank(creator);
        return SplitVault(f.createVault("V", rs, bps, address(0), 0, SplitVault.LockMode.IMMUTABLE));
    }

    function setUp() public {
        evil = new ReentrantUSDC();
        attacker = new ReentrantAttacker();
    }

    function _assertAllBlocked() internal view {
        assertEq(attacker.successes(), 0, "a reentrant call succeeded");
        assertEq(attacker.attempts(), 4);
        for (uint256 i; i < attacker.errCount(); ++i) {
            assertEq(attacker.errs(i), ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        }
    }

    /// Attacker is a recipient: token hook fires when it receives its net payout.
    function test_Reentrancy_FromRecipientPayoutHook_Blocked() public {
        ArcSplitFactory f = _factory(normalFeeReceiver);
        SplitVault v = _vault(f, address(attacker), bob);
        evil.mint(address(v), 100e6);
        evil.setHook(address(attacker));
        attacker.arm(v, bob);

        attacker.claimNow();

        _assertAllBlocked();
        // attacker paid exactly once: 50 USDC gross, 0.5% fee
        assertEq(evil.balanceOf(address(attacker)), 50e6 - 250_000);
        assertEq(evil.balanceOf(normalFeeReceiver), 250_000);
        assertEq(v.claimedGross(address(attacker)), 50e6);
        // victim was not paid out via the reentrant claimFor
        assertEq(evil.balanceOf(bob), 0);
        assertEq(v.claimable(bob), 50e6);
        assertEq(v.totalPaidOut(), 50e6);
        assertEq(evil.balanceOf(address(v)), 50e6);
    }

    /// Attacker is the protocol fee receiver: hook fires during the fee transfer.
    function test_Reentrancy_FromFeeReceiverHook_Blocked() public {
        ArcSplitFactory f = _factory(address(attacker));
        SplitVault v = _vault(f, alice, bob);
        evil.mint(address(v), 100e6);
        evil.setHook(address(attacker));
        attacker.arm(v, bob);

        v.claimFor(alice);

        _assertAllBlocked();
        assertEq(evil.balanceOf(alice), 50e6 - 250_000);
        assertEq(evil.balanceOf(address(attacker)), 250_000);
        assertEq(evil.balanceOf(bob), 0);
        assertEq(v.claimable(bob), 50e6);
        assertEq(evil.balanceOf(address(v)) + v.totalPaidOut(), 100e6);
    }

    /// After the guarded call finishes, the vault is usable again (no stuck lock).
    function test_Reentrancy_GuardReleasedAfterwards() public {
        ArcSplitFactory f = _factory(normalFeeReceiver);
        SplitVault v = _vault(f, address(attacker), bob);
        evil.mint(address(v), 100e6);
        evil.setHook(address(attacker));
        attacker.arm(v, bob);
        attacker.claimNow();

        v.claimFor(bob);
        assertEq(evil.balanceOf(bob), 50e6 - 250_000);
        assertEq(v.claimable(bob), 0);
    }
}
