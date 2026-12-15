// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SplitTestBase} from "./SplitVault.Base.t.sol";
import {SplitVault} from "../SplitVault.sol";

contract SplitVaultInitTest is SplitTestBase {
    SplitVault.LockMode internal constant IMM = SplitVault.LockMode.IMMUTABLE;

    function _createExpectRevert(
        bytes memory err,
        address[] memory rs,
        uint16[] memory bps,
        address treasury_,
        uint256 cap
    ) internal {
        vm.prank(creator);
        vm.expectRevert(err);
        factory.createVault("V", rs, bps, treasury_, cap, IMM);
    }

    // ---- constructor ----
    function test_Constructor_RevertsOnZeroUsdc() public {
        vm.expectRevert(SplitVault.ZeroAddress.selector);
        new SplitVault(IERC20(address(0)));
    }

    function test_Constants() public view {
        assertEq(impl.BPS(), 10_000);
        assertEq(impl.MAX_RECIPIENTS(), 20);
        assertEq(impl.MAX_FEE_BPS(), 100);
    }

    // ---- successful init ----
    function test_Init_StoresWaterfallConfig() public {
        SplitVault v = _create(_a2(alice, bob), _s2(6000, 4000), treasury, 500e6, SplitVault.LockMode.MULTISIG_UNANIMOUS);
        assertEq(v.treasury(), treasury);
        assertEq(v.waterfallCap(), 500e6);
        assertEq(uint8(v.lockMode()), uint8(SplitVault.LockMode.MULTISIG_UNANIMOUS));
        assertEq(v.splitVersion(), 0);
        assertEq(v.proposalCount(), 0);
    }

    function test_Init_GetRecipientsAndSummary() public {
        SplitVault v = _std(SplitVault.LockMode.MULTISIG_MAJORITY);
        (address[] memory accts, uint16[] memory bps, uint256[] memory cg, uint256[] memory cl) = v.getRecipients();
        assertEq(accts.length, 3);
        assertEq(accts[0], alice);
        assertEq(bps[2], 3334);
        assertEq(cg[0], 0);
        assertEq(cl[1], 0);
        (string memory n, address c, address t,,, SplitVault.LockMode m, uint16 f,,,uint32 ver, uint256 cnt) = v.summary();
        assertEq(n, "Vault");
        assertEq(c, creator);
        assertEq(t, address(0));
        assertEq(uint8(m), uint8(SplitVault.LockMode.MULTISIG_MAJORITY));
        assertEq(f, 50);
        assertEq(ver, 0);
        assertEq(cnt, 3);
    }

    function test_Init_Allows20Recipients() public {
        address[] memory rs = new address[](20);
        uint16[] memory bps = new uint16[](20);
        for (uint256 i; i < 20; ++i) {
            rs[i] = address(uint160(0x1000 + i));
            bps[i] = 500;
        }
        SplitVault v = _create(rs, bps, address(0), 0, IMM);
        (address[] memory a,,,) = v.getRecipients();
        assertEq(a.length, 20);
    }

    function test_Init_AllowsSingleRecipient() public {
        SplitVault v = _create(_a2(alice, bob), _s2(10_000 - 1, 1), address(0), 0, IMM);
        assertEq(v.shares(bob), 1);
        address[] memory one = new address[](1);
        one[0] = alice;
        uint16[] memory s1 = new uint16[](1);
        s1[0] = 10_000;
        SplitVault v2 = _create(one, s1, address(0), 0, IMM);
        assertEq(v2.shares(alice), 10_000);
    }

    function test_Init_AllowsZeroCapWithZeroTreasury() public {
        SplitVault v = _create(_a2(alice, bob), _s2(5000, 5000), address(0), 0, IMM);
        assertEq(v.waterfallCap(), 0);
    }

    // ---- validation reverts (through the factory) ----
    function test_Revert_ShareSumBelow10000() public {
        _createExpectRevert(abi.encodeWithSelector(SplitVault.InvalidShareTotal.selector, 9999), _a2(alice, bob), _s2(5000, 4999), address(0), 0);
    }

    function test_Revert_ShareSumAbove10000() public {
        _createExpectRevert(abi.encodeWithSelector(SplitVault.InvalidShareTotal.selector, 10_001), _a2(alice, bob), _s2(5000, 5001), address(0), 0);
    }

    function test_Revert_DuplicateRecipients() public {
        _createExpectRevert(abi.encodeWithSelector(SplitVault.DuplicateRecipient.selector, alice), _a3(alice, bob, alice), _s3(3333, 3333, 3334), address(0), 0);
    }

    function test_Revert_ZeroShare() public {
        _createExpectRevert(abi.encodeWithSelector(SplitVault.ZeroShare.selector, bob), _a2(alice, bob), _s2(10_000, 0), address(0), 0);
    }

    function test_Revert_ZeroAddressRecipient() public {
        _createExpectRevert(abi.encodeWithSelector(SplitVault.ZeroAddress.selector), _a2(alice, address(0)), _s2(5000, 5000), address(0), 0);
    }

    function test_Revert_MoreThan20Recipients() public {
        address[] memory rs = new address[](21);
        uint16[] memory bps = new uint16[](21);
        for (uint256 i; i < 21; ++i) {
            rs[i] = address(uint160(0x1000 + i));
            bps[i] = 476;
        }
        _createExpectRevert(abi.encodeWithSelector(SplitVault.InvalidRecipientCount.selector), rs, bps, address(0), 0);
    }

    function test_Revert_NoRecipients() public {
        _createExpectRevert(abi.encodeWithSelector(SplitVault.InvalidRecipientCount.selector), new address[](0), new uint16[](0), address(0), 0);
    }

    function test_Revert_LengthMismatch() public {
        _createExpectRevert(abi.encodeWithSelector(SplitVault.LengthMismatch.selector), _a2(alice, bob), _s3(3333, 3333, 3334), address(0), 0);
    }

    function test_Revert_CapPositiveWithZeroTreasury() public {
        _createExpectRevert(abi.encodeWithSelector(SplitVault.ZeroAddress.selector), _a2(alice, bob), _s2(5000, 5000), address(0), 1);
    }

    // ---- direct initialize paths ----
    function _fakeFactoryClone() internal returns (SplitVault clone, address fakeFactory) {
        clone = SplitVault(Clones.clone(address(impl)));
        fakeFactory = makeAddr("fakeFactory");
        vm.etch(fakeFactory, hex"00"); // has code; registerMembers call succeeds as a no-op
    }

    function _initDirect(SplitVault clone, address fakeFactory, address creator_, uint16 feeBps_, address feeRecv) internal {
        vm.prank(fakeFactory);
        clone.initialize(fakeFactory, creator_, "x", _a2(alice, bob), _s2(5000, 5000), address(0), 0, IMM, feeBps_, feeRecv);
    }

    function test_Revert_InitializeFromNonFactory() public {
        SplitVault clone = SplitVault(Clones.clone(address(impl)));
        vm.prank(stranger);
        vm.expectRevert(SplitVault.InvalidFactory.selector);
        clone.initialize(address(factory), creator, "x", _a2(alice, bob), _s2(5000, 5000), address(0), 0, IMM, 50, feeReceiver);
    }

    function test_Revert_InitializeWithEoaFactory() public {
        SplitVault clone = SplitVault(Clones.clone(address(impl)));
        vm.prank(stranger);
        vm.expectRevert(SplitVault.InvalidFactory.selector);
        clone.initialize(stranger, creator, "x", _a2(alice, bob), _s2(5000, 5000), address(0), 0, IMM, 50, feeReceiver);
    }

    function test_Revert_InitializeZeroFactory() public {
        SplitVault clone = SplitVault(Clones.clone(address(impl)));
        vm.prank(address(0));
        vm.expectRevert(SplitVault.InvalidFactory.selector);
        clone.initialize(address(0), creator, "x", _a2(alice, bob), _s2(5000, 5000), address(0), 0, IMM, 50, feeReceiver);
    }

    function test_Revert_ZeroCreator() public {
        (SplitVault clone, address ff) = _fakeFactoryClone();
        vm.expectRevert(SplitVault.ZeroAddress.selector);
        _initDirect(clone, ff, address(0), 50, feeReceiver);
    }

    function test_Revert_ZeroFeeReceiver() public {
        (SplitVault clone, address ff) = _fakeFactoryClone();
        vm.expectRevert(SplitVault.ZeroAddress.selector);
        _initDirect(clone, ff, creator, 50, address(0));
    }

    function test_Revert_FeeAboveMax() public {
        (SplitVault clone, address ff) = _fakeFactoryClone();
        vm.expectRevert(SplitVault.FeeTooHigh.selector);
        _initDirect(clone, ff, creator, 101, feeReceiver);
    }

    function test_DirectInit_FeeAtMaxOk() public {
        (SplitVault clone, address ff) = _fakeFactoryClone();
        _initDirect(clone, ff, creator, 100, feeReceiver);
        assertEq(clone.feeBps(), 100);
    }

    // ---- no double init ----
    function test_Revert_InitializeTwiceOnVault() public {
        SplitVault v = _std(IMM);
        vm.prank(address(factory));
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        v.initialize(address(factory), creator, "again", _a2(alice, bob), _s2(5000, 5000), address(0), 0, IMM, 50, feeReceiver);
    }

    function test_Revert_InitializeTwiceByAnyone() public {
        SplitVault v = _std(IMM);
        vm.prank(stranger);
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        v.initialize(stranger, stranger, "again", _a2(alice, bob), _s2(5000, 5000), address(0), 0, IMM, 50, feeReceiver);
        // state untouched
        assertEq(v.creator(), creator);
    }

    function test_Revert_ImplementationCannotBeInitialized() public {
        vm.prank(address(factory));
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        impl.initialize(address(factory), creator, "impl", _a2(alice, bob), _s2(5000, 5000), address(0), 0, IMM, 50, feeReceiver);
    }

    // ---- no native receive ----
    function test_Vault_RejectsNativeTransfer() public {
        SplitVault v = _std(IMM);
        vm.deal(alice, 1 ether);
        vm.prank(alice);
        (bool ok,) = address(v).call{value: 1 ether}("");
        assertFalse(ok);
        assertEq(address(v).balance, 0);
    }

    function test_Vault_RejectsNativeWithUnknownCalldata() public {
        SplitVault v = _std(IMM);
        vm.deal(alice, 1 ether);
        vm.prank(alice);
        (bool ok,) = address(v).call{value: 1 ether}(hex"deadbeef");
        assertFalse(ok);
        assertEq(address(v).balance, 0);
    }
}
