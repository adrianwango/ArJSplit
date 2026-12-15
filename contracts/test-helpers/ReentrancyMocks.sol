// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {SplitVault} from "../SplitVault.sol";

interface IHook {
    function onTokenReceived() external;
}

/// @notice 6-decimal ERC-20 that calls back into `hookTarget` whenever it receives a transfer.
contract ReentrantUSDC is ERC20 {
    address public hookTarget;

    constructor() ERC20("Evil USDC", "eUSDC") {}

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function setHook(address target) external {
        hookTarget = target;
    }

    function _update(address from, address to, uint256 value) internal override {
        super._update(from, to, value);
        if (hookTarget != address(0) && to == hookTarget && from != address(0)) {
            IHook(to).onTokenReceived();
        }
    }
}

/// @notice On token receipt, tries every nonReentrant entry point and records how each failed.
contract ReentrantAttacker is IHook {
    SplitVault public vault;
    address public victim;
    bool public armed;
    uint256 public attempts;
    uint256 public successes;
    bytes4[] public errs;

    function arm(SplitVault v, address victim_) external {
        vault = v;
        victim = victim_;
        armed = true;
    }

    function claimNow() external {
        vault.claim();
    }

    function onTokenReceived() external override {
        if (!armed) return;
        armed = false;
        try vault.claim() { ++successes; } catch (bytes memory r) { _rec(r); }
        try vault.claimFor(victim) { ++successes; } catch (bytes memory r) { _rec(r); }
        try vault.releaseWaterfall() { ++successes; } catch (bytes memory r) { _rec(r); }
        try vault.execute(1) { ++successes; } catch (bytes memory r) { _rec(r); }
    }

    function errCount() external view returns (uint256) {
        return errs.length;
    }

    function _rec(bytes memory r) private {
        ++attempts;
        errs.push(r.length >= 4 ? bytes4(r) : bytes4(0));
    }
}
