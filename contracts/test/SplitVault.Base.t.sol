// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SplitVault} from "../SplitVault.sol";
import {ArcSplitFactory} from "../ArcSplitFactory.sol";
import {MockERC20} from "../test-helpers/MockERC20.sol";

abstract contract SplitTestBase is Test {
    uint256 internal constant BPS = 10_000;
    uint16 internal constant FEE = 50;

    MockERC20 internal usdc;
    SplitVault internal impl;
    ArcSplitFactory internal factory;

    address internal owner = makeAddr("owner");
    address internal feeReceiver = makeAddr("feeReceiver");
    address internal treasury = makeAddr("treasury");
    address internal creator = makeAddr("creator");
    address internal payer = makeAddr("payer");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal carol = makeAddr("carol");
    address internal dave = makeAddr("dave");
    address internal stranger = makeAddr("stranger");

    function setUp() public virtual {
        usdc = new MockERC20("Mock USDC", "mUSDC");
        impl = new SplitVault(IERC20(address(usdc)));
        factory = new ArcSplitFactory(owner, address(impl), feeReceiver, FEE);
    }

    // ---------- helpers ----------

    function _a2(address a, address b) internal pure returns (address[] memory r) {
        r = new address[](2);
        r[0] = a;
        r[1] = b;
    }

    function _a3(address a, address b, address c) internal pure returns (address[] memory r) {
        r = new address[](3);
        r[0] = a;
        r[1] = b;
        r[2] = c;
    }

    function _s2(uint16 a, uint16 b) internal pure returns (uint16[] memory r) {
        r = new uint16[](2);
        r[0] = a;
        r[1] = b;
    }

    function _s3(uint16 a, uint16 b, uint16 c) internal pure returns (uint16[] memory r) {
        r = new uint16[](3);
        r[0] = a;
        r[1] = b;
        r[2] = c;
    }

    function _create(
        address[] memory rs,
        uint16[] memory bps,
        address treasury_,
        uint256 cap,
        SplitVault.LockMode mode
    ) internal returns (SplitVault) {
        vm.prank(creator);
        return SplitVault(factory.createVault("Vault", rs, bps, treasury_, cap, mode));
    }

    /// alice/bob/carol at 3333/3333/3334, no waterfall.
    function _std(SplitVault.LockMode mode) internal returns (SplitVault) {
        return _create(_a3(alice, bob, carol), _s3(3333, 3333, 3334), address(0), 0, mode);
    }

    function _pay(SplitVault v, uint256 amount) internal {
        usdc.mint(payer, amount);
        vm.prank(payer);
        usdc.transfer(address(v), amount);
    }

    /// Runs propose + enough approvals + execute using the vault's current recipients.
    function _applySplit(SplitVault v, address[] memory rs, uint16[] memory bps) internal {
        (address[] memory cur,,,) = v.getRecipients();
        uint256 need = v.threshold(SplitVault.ProposalKind.SPLIT_UPDATE);
        vm.prank(cur[0]);
        uint256 id = v.proposeSplit(rs, bps);
        for (uint256 i = 1; i < need; ++i) {
            vm.prank(cur[i]);
            v.approve(id);
        }
        v.execute(id);
    }
}
