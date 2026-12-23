// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ERC20} from "openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

/// @title IERC1363
/// @notice ERC1363 代币侧接口：继承 IERC20，支持转账/授权后回调
interface IERC1363 is IERC20 {
    function transferAndCall(address to, uint256 value) external returns (bool);

    function transferAndCall(address to, uint256 value, bytes calldata data) external returns (bool);

    function transferFromAndCall(address from, address to, uint256 value) external returns (bool);

    function transferFromAndCall(address from, address to, uint256 value, bytes calldata data) external returns (bool);

    function approveAndCall(address spender, uint256 value) external returns (bool);

    function approveAndCall(address spender, uint256 value, bytes calldata data) external returns (bool);
}

/// @title IERC1363Receiver
/// @notice ERC1363 接收方回调接口
interface IERC1363Receiver {
    function onTransferReceived(
        address operator,
        address from,
        uint256 value,
        bytes calldata data
    ) external returns (bytes4);
}

/// @title IERC1363Spender
/// @notice ERC1363 授权消费方回调接口
interface IERC1363Spender {
    function onApprovalReceived(
        address owner,
        uint256 value,
        bytes calldata data
    ) external returns (bytes4);
}

/// @title ERC1363
/// @notice 基于 OpenZeppelin ERC20 的 ERC1363 标准实现
abstract contract ERC1363 is ERC20, IERC1363 {
    error ERC1363RecipientNotContract(address recipient);
    error ERC1363InvalidOnTransferReceived(address recipient);
    error ERC1363InvalidOnApprovalReceived(address spender);
    error ERC1363TransferAndCallFailed(address recipient);
    error ERC1363ApproveAndCallFailed(address spender);

    function transferAndCall(address to, uint256 value) public virtual override returns (bool) {
        return transferAndCall(to, value, "");
    }

    function transferAndCall(address to, uint256 value, bytes memory data) public virtual override returns (bool) {
        if (!transfer(to, value)) return false;
        _checkOnTransferReceived(_msgSender(), _msgSender(), to, value, data);
        return true;
    }

    function transferFromAndCall(address from, address to, uint256 value) public virtual override returns (bool) {
        return transferFromAndCall(from, to, value, "");
    }

    function transferFromAndCall(
        address from,
        address to,
        uint256 value,
        bytes memory data
    ) public virtual override returns (bool) {
        if (!transferFrom(from, to, value)) return false;
        _checkOnTransferReceived(_msgSender(), from, to, value, data);
        return true;
    }

    function approveAndCall(address spender, uint256 value) public virtual override returns (bool) {
        return approveAndCall(spender, value, "");
    }

    function approveAndCall(address spender, uint256 value, bytes memory data) public virtual override returns (bool) {
        if (!approve(spender, value)) return false;
        _checkOnApprovalReceived(_msgSender(), spender, value, data);
        return true;
    }

    function _checkOnTransferReceived(
        address operator,
        address from,
        address to,
        uint256 value,
        bytes memory data
    ) internal {
        if (to.code.length == 0) revert ERC1363RecipientNotContract(to);

        try IERC1363Receiver(to).onTransferReceived(operator, from, value, data) returns (bytes4 retval) {
            if (retval != IERC1363Receiver.onTransferReceived.selector) {
                revert ERC1363InvalidOnTransferReceived(to);
            }
        } catch (bytes memory reason) {
            if (reason.length == 0) revert ERC1363TransferAndCallFailed(to);
            assembly {
                revert(add(reason, 32), mload(reason))
            }
        }
    }

    function _checkOnApprovalReceived(
        address owner,
        address spender,
        uint256 value,
        bytes memory data
    ) internal {
        if (spender.code.length == 0) revert ERC1363RecipientNotContract(spender);

        try IERC1363Spender(spender).onApprovalReceived(owner, value, data) returns (bytes4 retval) {
            if (retval != IERC1363Spender.onApprovalReceived.selector) {
                revert ERC1363InvalidOnApprovalReceived(spender);
            }
        } catch (bytes memory reason) {
            if (reason.length == 0) revert ERC1363ApproveAndCallFailed(spender);
            assembly {
                revert(add(reason, 32), mload(reason))
            }
        }
    }
}

/// @title HJH Token
/// @notice 继承 ERC1363 的代币，发行量 10000（18 位小数，即 10000 * 1e18），初始全部铸造给部署者
contract HJH is ERC1363 {
    uint256 public constant INITIAL_SUPPLY = 10000 * 1e18;

    constructor() ERC20("HJH Token", "HJH") {
        _mint(msg.sender, INITIAL_SUPPLY);
    }
}
