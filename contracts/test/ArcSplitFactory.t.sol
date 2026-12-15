// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {SplitTestBase} from "./SplitVault.Base.t.sol";
import {SplitVault} from "../SplitVault.sol";
import {ArcSplitFactory} from "../ArcSplitFactory.sol";

contract ArcSplitFactoryTest is SplitTestBase {
    // ---- constructor ----
    function test_Constructor_SetsState() public view {
        assertEq(factory.owner(), owner);
        assertEq(factory.implementation(), address(impl));
        assertEq(factory.protocolFeeReceiver(), feeReceiver);
        assertEq(factory.protocolFeeBps(), 50);
        assertEq(factory.vaultCount(), 0);
    }

    function test_Constructor_RevertsOnNoCodeImplementation() public {
        vm.expectRevert(ArcSplitFactory.InvalidImplementation.selector);
        new ArcSplitFactory(owner, makeAddr("eoa"), feeReceiver, 50);
    }

    function test_Constructor_RevertsOnZeroReceiver() public {
        vm.expectRevert(ArcSplitFactory.ZeroAddress.selector);
        new ArcSplitFactory(owner, address(impl), address(0), 50);
    }

    function test_Constructor_RevertsOnFeeTooHigh() public {
        vm.expectRevert(ArcSplitFactory.FeeTooHigh.selector);
        new ArcSplitFactory(owner, address(impl), feeReceiver, 101);
    }

    // ---- createVault ----
    function test_CreateVault_RegistersAndConfigures() public {
        SplitVault v = _std(SplitVault.LockMode.MULTISIG_MAJORITY);
        assertTrue(factory.isVault(address(v)));
        assertEq(factory.vaultCount(), 1);
        assertEq(v.factory(), address(factory));
        assertEq(v.creator(), creator);
        assertEq(v.name(), "Vault");
        assertEq(v.feeBps(), 50);
        assertEq(v.feeReceiver(), feeReceiver);
        assertEq(address(v.USDC()), address(usdc));
        assertEq(uint8(v.lockMode()), uint8(SplitVault.LockMode.MULTISIG_MAJORITY));
        assertEq(v.shares(alice), 3333);
        assertEq(v.shares(carol), 3334);
        assertTrue(v.isRecipient(bob));
        assertFalse(v.isRecipient(stranger));
    }

    function test_CreateVault_EmitsVaultCreated() public {
        vm.expectEmit(false, true, false, true, address(factory));
        emit ArcSplitFactory.VaultCreated(address(0), creator, "Vault", SplitVault.LockMode.IMMUTABLE, 3);
        _std(SplitVault.LockMode.IMMUTABLE);
    }

    function test_CreateVault_EmitsInitializedOnVault() public {
        vm.expectEmit(true, true, false, true);
        emit SplitVault.Initialized(address(factory), creator, "Vault");
        _std(SplitVault.LockMode.IMMUTABLE);
    }

    function test_CreateVault_ClonesAreDistinct() public {
        SplitVault a = _std(SplitVault.LockMode.IMMUTABLE);
        SplitVault b = _std(SplitVault.LockMode.IMMUTABLE);
        assertNotEq(address(a), address(b));
        assertEq(factory.vaultCount(), 2);
    }

    function test_CreateVault_NameOf64CharsOkAnd65Reverts() public {
        bytes memory n64 = new bytes(64);
        for (uint256 i; i < 64; ++i) n64[i] = "a";
        vm.prank(creator);
        factory.createVault(string(n64), _a2(alice, bob), _s2(5000, 5000), address(0), 0, SplitVault.LockMode.IMMUTABLE);

        bytes memory n65 = new bytes(65);
        for (uint256 i; i < 65; ++i) n65[i] = "a";
        vm.prank(creator);
        vm.expectRevert(SplitVault.NameTooLong.selector);
        factory.createVault(string(n65), _a2(alice, bob), _s2(5000, 5000), address(0), 0, SplitVault.LockMode.IMMUTABLE);
    }

    function test_FailedCreateDoesNotRegister() public {
        vm.prank(creator);
        vm.expectRevert(abi.encodeWithSelector(SplitVault.InvalidShareTotal.selector, 9999));
        factory.createVault("x", _a2(alice, bob), _s2(5000, 4999), address(0), 0, SplitVault.LockMode.IMMUTABLE);
        assertEq(factory.vaultCount(), 0);
        assertEq(factory.getVaultsByCreator(creator).length, 0);
        assertEq(factory.getVaultsOfMember(alice).length, 0);
    }

    // ---- registry ----
    function test_GetVaultsByCreator() public {
        SplitVault a = _std(SplitVault.LockMode.IMMUTABLE);
        SplitVault b = _std(SplitVault.LockMode.IMMUTABLE);
        address[] memory list = factory.getVaultsByCreator(creator);
        assertEq(list.length, 2);
        assertEq(list[0], address(a));
        assertEq(list[1], address(b));
        assertEq(factory.getVaultsByCreator(stranger).length, 0);
    }

    function test_GetVaultsOfMember() public {
        SplitVault a = _std(SplitVault.LockMode.IMMUTABLE);
        SplitVault b = _create(_a2(alice, dave), _s2(5000, 5000), address(0), 0, SplitVault.LockMode.IMMUTABLE);
        address[] memory al = factory.getVaultsOfMember(alice);
        assertEq(al.length, 2);
        assertEq(al[0], address(a));
        assertEq(al[1], address(b));
        assertEq(factory.getVaultsOfMember(bob).length, 1);
        assertEq(factory.getVaultsOfMember(dave).length, 1);
        assertEq(factory.getVaultsOfMember(dave)[0], address(b));
        assertEq(factory.getVaultsOfMember(stranger).length, 0);
    }

    function test_GetVaultsOfMember_UpdatedBySplitChange_NoDuplicatesNoRemoval() public {
        SplitVault v = _std(SplitVault.LockMode.MULTISIG_MAJORITY);
        _applySplit(v, _a2(alice, dave), _s2(5000, 5000));
        // dave newly registered
        assertEq(factory.getVaultsOfMember(dave).length, 1);
        assertEq(factory.getVaultsOfMember(dave)[0], address(v));
        // alice re-registered idempotently
        assertEq(factory.getVaultsOfMember(alice).length, 1);
        // removed member keeps historical membership
        assertEq(factory.getVaultsOfMember(bob).length, 1);
    }

    function test_RegisterMembers_RevertsForNonVault() public {
        vm.prank(stranger);
        vm.expectRevert(ArcSplitFactory.NotRegisteredVault.selector);
        factory.registerMembers(_a2(alice, bob));
    }

    // ---- pagination ----
    function test_AllVaults_Pagination() public {
        address[] memory made = new address[](5);
        for (uint256 i; i < 5; ++i) made[i] = address(_std(SplitVault.LockMode.IMMUTABLE));
        assertEq(factory.vaultCount(), 5);

        address[] memory p = factory.allVaults(0, 2);
        assertEq(p.length, 2);
        assertEq(p[0], made[0]);
        assertEq(p[1], made[1]);

        p = factory.allVaults(3, 10); // limit exceeds remainder
        assertEq(p.length, 2);
        assertEq(p[0], made[3]);
        assertEq(p[1], made[4]);

        assertEq(factory.allVaults(0, 100).length, 5);
        assertEq(factory.allVaults(5, 1).length, 0); // start == length
        assertEq(factory.allVaults(99, 1).length, 0); // out of range
        assertEq(factory.allVaults(0, 0).length, 0); // zero limit
        assertEq(factory.allVaults(4, 1)[0], made[4]);
    }

    // ---- setProtocolFee ----
    function test_SetProtocolFee_OwnerUpdatesAndEmits() public {
        address newReceiver = makeAddr("newReceiver");
        vm.expectEmit(true, false, false, true, address(factory));
        emit ArcSplitFactory.ProtocolFeeUpdated(newReceiver, 100);
        vm.prank(owner);
        factory.setProtocolFee(newReceiver, 100);
        assertEq(factory.protocolFeeReceiver(), newReceiver);
        assertEq(factory.protocolFeeBps(), 100);
    }

    function test_SetProtocolFee_AllowsZeroFee() public {
        vm.prank(owner);
        factory.setProtocolFee(feeReceiver, 0);
        assertEq(factory.protocolFeeBps(), 0);
    }

    function test_SetProtocolFee_RevertsForNonOwner() public {
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        factory.setProtocolFee(feeReceiver, 10);
    }

    function test_SetProtocolFee_RevertsOnZeroReceiver() public {
        vm.prank(owner);
        vm.expectRevert(ArcSplitFactory.ZeroAddress.selector);
        factory.setProtocolFee(address(0), 10);
    }

    function test_SetProtocolFee_RevertsAboveMax() public {
        vm.prank(owner);
        vm.expectRevert(ArcSplitFactory.FeeTooHigh.selector);
        factory.setProtocolFee(feeReceiver, 101);
    }

    function test_SetProtocolFee_DoesNotAffectExistingVaults() public {
        SplitVault old = _std(SplitVault.LockMode.IMMUTABLE);
        address newReceiver = makeAddr("newReceiver");
        vm.prank(owner);
        factory.setProtocolFee(newReceiver, 100);
        SplitVault fresh = _std(SplitVault.LockMode.IMMUTABLE);
        assertEq(old.feeBps(), 50);
        assertEq(old.feeReceiver(), feeReceiver);
        assertEq(fresh.feeBps(), 100);
        assertEq(fresh.feeReceiver(), newReceiver);

        // economic effect: old vault still charges 0.5% to old receiver
        _pay(old, 100e6);
        old.claimFor(alice);
        assertEq(usdc.balanceOf(feeReceiver), 166_650);
        assertEq(usdc.balanceOf(newReceiver), 0);
    }

    // ---- Ownable2Step ----
    function test_OwnershipTransfer_TwoStep() public {
        vm.prank(owner);
        factory.transferOwnership(alice);
        assertEq(factory.owner(), owner);
        vm.prank(alice);
        factory.acceptOwnership();
        assertEq(factory.owner(), alice);
    }
}
