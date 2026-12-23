// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC1363, IERC1363Receiver, IERC1363Spender} from "./HJH.sol";

/// @title HJH1363Receiver
/// @notice 指定 HJH（ERC1363）与 LD（ERC20）代币的收款合约
///         - ERC1363 回调：仅接受 HJH 的 transferAndCall / approveAndCall
///         - 普通转账：LD 通过 approve + depositLD 充值到本合约并记账，用户可自行提取
///         - 合约余额提取：owner 可提取 LD / HJH / 任意 ERC20 及 ETH（不会动用已记账的用户存款）
///         - 特殊函数：receive / fallback 支持接收 ETH
contract HJH1363Receiver is IERC1363Receiver, IERC1363Spender {
    using SafeERC20 for IERC20;

    error OnlyHJHAllowed();
    error OnlyOwner();
    error ZeroTokenAddress();
    error ZeroAddress();
    error ZeroAmount();
    error InsufficientDeposit(uint256 available, uint256 requested);
    error ExceedsWithdrawable(uint256 available, uint256 requested);
    error EthTransferFailed();

    IERC1363 public immutable HJH;
    IERC20 public immutable LD_TOKEN;
    address public immutable owner;

    uint256 public totalLDDeposits;
    uint256 public totalHJHDeposits;
    mapping(address => uint256) public ldDeposits;
    mapping(address => uint256) public hjhDeposits;

    event TransferReceived(address indexed operator, address indexed from, uint256 value, bytes data);
    event ApprovalReceived(address indexed tokenOwner, uint256 value, bytes data);
    event LDDeposited(address indexed user, uint256 amount);
    event LDWithdrawn(address indexed user, uint256 amount);
    event HJHWithdrawn(address indexed user, uint256 amount);
    event TokenWithdrawn(address indexed token, address indexed to, uint256 amount);
    event ETHReceived(address indexed from, uint256 amount, bytes data);
    event ETHWithdrawn(address indexed to, uint256 amount);

    modifier onlyOwner() {
        if (msg.sender != owner) revert OnlyOwner();
        _;
    }

    constructor(address hjhToken, address ldToken) {
        if (hjhToken == address(0) || ldToken == address(0)) revert ZeroTokenAddress();
        HJH = IERC1363(hjhToken);
        LD_TOKEN = IERC20(ldToken);
        owner = msg.sender;
    }

    // ---------------- 普通转账：LD 充值与用户自提 ----------------

    /// @notice 通过 LD 普通转账充值（需先 LD.approve(address(this), amount)），并记账到调用方名下
    function depositLD(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();
        ldDeposits[msg.sender] += amount;
        totalLDDeposits += amount;
        LD_TOKEN.safeTransferFrom(msg.sender, address(this), amount);
        emit LDDeposited(msg.sender, amount);
    }

    /// @notice 用户提取自己通过 depositLD 充值的 LD
    function withdrawLD(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();
        uint256 available = ldDeposits[msg.sender];
        if (available < amount) revert InsufficientDeposit(available, amount);
        ldDeposits[msg.sender] = available - amount;
        totalLDDeposits -= amount;
        LD_TOKEN.safeTransfer(msg.sender, amount);
        emit LDWithdrawn(msg.sender, amount);
    }

    /// @notice 用户提取自己通过 HJH.transferAndCall 转入的 HJH
    function withdrawHJH(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();
        uint256 available = hjhDeposits[msg.sender];
        if (available < amount) revert InsufficientDeposit(available, amount);
        hjhDeposits[msg.sender] = available - amount;
        totalHJHDeposits -= amount;
        IERC20(address(HJH)).safeTransfer(msg.sender, amount);
        emit HJHWithdrawn(msg.sender, amount);
    }

    // ---------------- ERC1363 回调（仅 HJH 可调用） ----------------

    function onTransferReceived(
        address operator,
        address from,
        uint256 value,
        bytes calldata data
    ) external override returns (bytes4) {
        if (msg.sender != address(HJH)) revert OnlyHJHAllowed();
        hjhDeposits[from] += value;
        totalHJHDeposits += value;
        emit TransferReceived(operator, from, value, data);
        return IERC1363Receiver.onTransferReceived.selector;
    }

    function onApprovalReceived(
        address tokenOwner,
        uint256 value,
        bytes calldata data
    ) external override returns (bytes4) {
        if (msg.sender != address(HJH)) revert OnlyHJHAllowed();
        emit ApprovalReceived(tokenOwner, value, data);
        return IERC1363Spender.onApprovalReceived.selector;
    }

    // ---------------- 合约余额查询与提取（仅 owner） ----------------

    function tokenBalance(address token) public view returns (uint256) {
        return IERC20(token).balanceOf(address(this));
    }

    /// @notice owner 可提取的指定代币余额（已记账的用户存款不可提取）
    function withdrawableBalance(address token) public view returns (uint256) {
        uint256 balance = tokenBalance(token);
        if (token == address(LD_TOKEN)) {
            return balance > totalLDDeposits ? balance - totalLDDeposits : 0;
        }
        if (token == address(HJH)) {
            return balance > totalHJHDeposits ? balance - totalHJHDeposits : 0;
        }
        return balance;
    }

    /// @notice 提取指定 ERC20 余额；token == address(0) 时提取 ETH
    function withdrawToken(address token, address to, uint256 amount) external onlyOwner {
        if (to == address(0)) revert ZeroAddress();
        if (amount == 0) revert ZeroAmount();
        if (token == address(0)) {
            _withdrawETH(payable(to), amount);
            return;
        }
        uint256 available = withdrawableBalance(token);
        if (amount > available) revert ExceedsWithdrawable(available, amount);
        IERC20(token).safeTransfer(to, amount);
        emit TokenWithdrawn(token, to, amount);
    }

    /// @notice 提取指定 ERC20 的全部可提取余额（或全部 ETH）
    function withdrawAll(address token, address to) external onlyOwner {
        if (to == address(0)) revert ZeroAddress();
        if (token == address(0)) {
            uint256 ethAmount = address(this).balance;
            if (ethAmount == 0) revert ZeroAmount();
            _withdrawETH(payable(to), ethAmount);
            return;
        }
        uint256 amount = withdrawableBalance(token);
        if (amount == 0) revert ZeroAmount();
        IERC20(token).safeTransfer(to, amount);
        emit TokenWithdrawn(token, to, amount);
    }

    function _withdrawETH(address payable to, uint256 amount) internal {
        if (amount > address(this).balance) revert ExceedsWithdrawable(address(this).balance, amount);
        emit ETHWithdrawn(to, amount);
        (bool success, ) = to.call{value: amount}("");
        if (!success) revert EthTransferFailed();
    }

    // ---------------- 特殊函数：接收 ETH ----------------

    receive() external payable {
        emit ETHReceived(msg.sender, msg.value, "");
    }

    fallback() external payable {
        emit ETHReceived(msg.sender, msg.value, msg.data);
    }
}
