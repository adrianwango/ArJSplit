// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {SplitVault} from "./SplitVault.sol";

/// @title ArcSplitFactory
/// @notice Creates non-upgradeable revenue-splitting clones and indexes their members.
/// @dev Deploy SplitVault separately with Arc's six-decimal ERC-20 USDC at
/// 0x3600000000000000000000000000000000000000, then pass its address here.
/// Protocol fees are copied into each vault at creation, never applied retroactively.
contract ArcSplitFactory is Ownable2Step {
    uint16 public constant MAX_FEE_BPS = 100;

    address public immutable implementation;
    address public protocolFeeReceiver;
    uint16 public protocolFeeBps;
    mapping(address => bool) public isVault;

    address[] private _allVaults;
    mapping(address => address[]) private _vaultsByCreator;
    mapping(address => address[]) private _vaultsOfMember;
    mapping(address => mapping(address => bool)) private _isMemberOf;

    // Grouping creation inputs avoids a deep stack when calling the fixed initializer ABI.
    struct VaultConfig {
        string name;
        address[] recipients;
        uint16[] shares;
        address treasury;
        uint256 waterfallCap;
        SplitVault.LockMode lockMode;
    }

    error InvalidImplementation();
    error ZeroAddress();
    error FeeTooHigh();
    error NotRegisteredVault();

    event VaultCreated(
        address indexed vault,
        address indexed creator,
        string name,
        SplitVault.LockMode lockMode,
        uint256 recipientCount
    );
    event ProtocolFeeUpdated(address indexed receiver, uint16 bps);

    /// @notice Configures ownership, a separately deployed implementation, and initial fees.
    /// @param protocolFeeBps_ Initial fee in basis points; 50 represents 0.5%.
    constructor(
        address initialOwner,
        address implementation_,
        address protocolFeeReceiver_,
        uint16 protocolFeeBps_
    ) Ownable(initialOwner) {
        if (implementation_.code.length == 0) revert InvalidImplementation();
        implementation = implementation_;
        _setProtocolFee(protocolFeeReceiver_, protocolFeeBps_);
    }

    /// @notice Changes only the fee snapshot for subsequently created vaults.
    function setProtocolFee(address receiver, uint16 bps) external onlyOwner {
        _setProtocolFee(receiver, bps);
    }

    /// @notice Creates and initializes a vault, atomically registering its initial members.
    function createVault(
        string memory name,
        address[] memory recipients,
        uint16[] memory shares,
        address treasury,
        uint256 waterfallCap,
        SplitVault.LockMode lockMode
    ) external returns (address vault) {
        VaultConfig memory config;
        config.name = name;
        config.recipients = recipients;
        config.shares = shares;
        config.treasury = treasury;
        config.waterfallCap = waterfallCap;
        config.lockMode = lockMode;

        vault = Clones.clone(implementation);
        // Initialization calls back registerMembers, so authorization must be installed first.
        isVault[vault] = true;
        _allVaults.push(vault);
        _vaultsByCreator[msg.sender].push(vault);
        _initializeVault(vault, msg.sender, config);
        emit VaultCreated(vault, msg.sender, name, lockMode, recipients.length);
    }

    /// @notice Registered vaults append new members; historical memberships are never removed.
    /// @dev Removed members may still have accrued claims. Repeated registration is idempotent.
    function registerMembers(address[] calldata members) external {
        address vault = msg.sender;
        if (!isVault[vault]) revert NotRegisteredVault();
        for (uint256 i; i < members.length; ++i) {
            address member = members[i];
            if (!_isMemberOf[member][vault]) {
                _isMemberOf[member][vault] = true;
                _vaultsOfMember[member].push(vault);
            }
        }
    }

    /// @notice Total number of successfully initialized vaults.
    function vaultCount() external view returns (uint256) {
        return _allVaults.length;
    }

    /// @notice Returns at most limit vaults beginning at start; out-of-range starts return empty.
    function allVaults(uint256 start, uint256 limit) external view returns (address[] memory vaults) {
        uint256 length = _allVaults.length;
        if (start >= length) return new address[](0);
        uint256 count = length - start;
        if (limit < count) count = limit;
        vaults = new address[](count);
        for (uint256 i; i < count; ++i) {
            vaults[i] = _allVaults[start + i];
        }
    }

    /// @notice Returns all vaults created by account.
    function getVaultsByCreator(address account) external view returns (address[] memory) {
        return _vaultsByCreator[account];
    }

    /// @notice Returns all vaults where account has ever been a recipient.
    function getVaultsOfMember(address account) external view returns (address[] memory) {
        return _vaultsOfMember[account];
    }

    function _initializeVault(address vault, address creator, VaultConfig memory config) private {
        SplitVault(vault).initialize(
            address(this),
            creator,
            config.name,
            config.recipients,
            config.shares,
            config.treasury,
            config.waterfallCap,
            config.lockMode,
            protocolFeeBps,
            protocolFeeReceiver
        );
    }

    function _setProtocolFee(address receiver, uint16 bps) private {
        if (receiver == address(0)) revert ZeroAddress();
        if (bps > MAX_FEE_BPS) revert FeeTooHigh();
        protocolFeeReceiver = receiver;
        protocolFeeBps = bps;
        emit ProtocolFeeUpdated(receiver, bps);
    }
}
