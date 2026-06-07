// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../libraries/Errors.sol";

interface IPoolForAToken {
    function liquidityIndex() external view returns (uint256);
}

/// @notice Minimal rebasing aToken: stores scaled balances and reads `liquidityIndex` from pool
contract AToken {
    string public name;
    string public symbol;
    uint8 public decimals = 18;

    // scaled balances; real balance = scaled * liquidityIndex / RAY
    mapping(address => uint256) internal _scaledBalances;
    uint256 internal _totalScaledSupply;
    mapping(address => mapping(address => uint256)) public allowance;

    address public owner; // deployer or admin
    address public minter; // pool address able to mint/burn
    address public pool;

    uint256 private constant RAY = 1e27;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    modifier onlyOwner() {
        if (msg.sender != owner) revert Unauthorized();
        _;
    }

    modifier onlyMinter() {
        if (msg.sender != minter) revert Unauthorized();
        _;
    }

    constructor(string memory _name, string memory _symbol, address _owner) {
        if (_owner == address(0)) revert ZeroAddress();
        name = _name;
        symbol = _symbol;
        owner = _owner;
    }

    function setMinter(address _minter) external onlyOwner {
        minter = _minter;
    }

    function setPool(address _pool) external onlyOwner {
        if (_pool == address(0)) revert ZeroAddress();
        pool = _pool;
    }

    function _liquidityIndex() internal view returns (uint256) {
        if (pool == address(0)) return RAY;
        return IPoolForAToken(pool).liquidityIndex();
    }

    function balanceOf(address who) external view returns (uint256) {
        uint256 scaled = _scaledBalances[who];
        if (scaled == 0) return 0;
        return (scaled * _liquidityIndex()) / RAY;
    }

    function totalSupply() external view returns (uint256) {
        if (_totalScaledSupply == 0) return 0;
        return (_totalScaledSupply * _liquidityIndex()) / RAY;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        uint256 liq = _liquidityIndex();
        uint256 scaled = (amount * RAY) / liq;
        if (_scaledBalances[msg.sender] < scaled) revert InsufficientBalance();
        _scaledBalances[msg.sender] -= scaled;
        _scaledBalances[to] += scaled;
        emit Transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (msg.sender != from) {
            if (allowed < amount) revert InsufficientBalance();
            allowance[from][msg.sender] = allowed - amount;
        }
        uint256 liq = _liquidityIndex();
        uint256 scaled = (amount * RAY) / liq;
        if (_scaledBalances[from] < scaled) revert InsufficientBalance();
        _scaledBalances[from] -= scaled;
        _scaledBalances[to] += scaled;
        emit Transfer(from, to, amount);
        return true;
    }

    // mint `amount` raw underlying to `to` — stored as scaled
    function mint(address to, uint256 amount) external onlyMinter {
        uint256 liq = _liquidityIndex();
        uint256 scaled = (amount * RAY) / liq;
        _scaledBalances[to] += scaled;
        _totalScaledSupply += scaled;
        emit Transfer(address(0), to, amount);
    }

    // burn `amount` raw underlying from `from` — stored as scaled
    function burn(address from, uint256 amount) external onlyMinter {
        uint256 liq = _liquidityIndex();
        uint256 scaled = (amount * RAY) / liq;
        if (_scaledBalances[from] < scaled) revert InsufficientBalance();
        _scaledBalances[from] -= scaled;
        _totalScaledSupply -= scaled;
        emit Transfer(from, address(0), amount);
    }
}
