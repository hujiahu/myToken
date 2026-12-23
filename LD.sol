// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ERC20} from "openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";

/// @title LD Token
/// @notice 标准 ERC20 代币，发行量 1000（18 位小数，即 1000 * 1e18），初始全部铸造给部署者
/// @dev 重写了 approve / transfer / transferFrom，增加零地址校验与自定义事件（保留 ERC20 语义）
contract LD is ERC20 {
    uint256 public constant INITIAL_SUPPLY = 1000 * 1e18;

    error LDZeroAddress();

    event LDApproval(address indexed owner, address indexed spender, uint256 value);
    event LDTransfer(address indexed from, address indexed to, uint256 value);

    constructor() ERC20("LD Token", "LD") {
        _mint(msg.sender, INITIAL_SUPPLY);
    }

    /// @notice 重写授权：禁止授权给零地址，并发出自定义事件
    function approve(address spender, uint256 value) public override returns (bool) {
        if (spender == address(0)) revert LDZeroAddress();
        bool success = super.approve(spender, value);
        emit LDApproval(msg.sender, spender, value);
        return success;
    }

    /// @notice 重写转账：禁止转给零地址，并发出自定义事件
    function transfer(address to, uint256 value) public override returns (bool) {
        if (to == address(0)) revert LDZeroAddress();
        bool success = super.transfer(to, value);
        emit LDTransfer(msg.sender, to, value);
        return success;
    }

    /// @notice 重写授权转账：禁止转给零地址，并发出自定义事件
    function transferFrom(address from, address to, uint256 value) public override returns (bool) {
        if (to == address(0)) revert LDZeroAddress();
        bool success = super.transferFrom(from, to, value);
        emit LDTransfer(from, to, value);
        return success;
    }
}
