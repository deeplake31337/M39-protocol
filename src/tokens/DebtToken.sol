// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../libraries/Errors.sol";

interface IPoolForDebt {
    function borrowIndex() external view returns (uint256);
}

contract DebtToken {
    string public name;
    string public symbol;
    uint8 public decimals = 18;

    // scaled balances; real debt = scaled * borrowIndex / RAY
    mapping(address => uint256) internal _scaledBalances;
    uint256 internal _totalScaledSupply;
    mapping(address => mapping(address => uint256)) public allowance;

    address public owner;
    address public minter;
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

    function setPool(address _pool) external {
        if (_pool == address(0)) revert ZeroAddress();
        // allow factory (owner) or designated minter (pool) to set the pool
        if (msg.sender != owner && msg.sender != minter) revert Unauthorized();
        // once set, only owner can change
        if (pool != address(0) && msg.sender != owner) revert Unauthorized();
        pool = _pool;
    }

    function _borrowIndex() internal view returns (uint256) {
        if (pool == address(0)) return RAY;
        return IPoolForDebt(pool).borrowIndex();
    }

    function balanceOf(address who) external view returns (uint256) {
        uint256 scaled = _scaledBalances[who];
        if (scaled == 0) return 0;
        return (scaled * _borrowIndex()) / RAY;
    }

    function totalSupply() external view returns (uint256) {
        if (_totalScaledSupply == 0) return 0;
        return (_totalScaledSupply * _borrowIndex()) / RAY;
    }

    // expose scaled total for pool accrual calculations
    function totalScaledSupply() external view returns (uint256) {
        return _totalScaledSupply;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address, /*to*/ uint256 /*amount*/ ) external pure returns (bool) {
        revert NonTransferable();
    }

    function transferFrom(address, /*from*/ address, /*to*/ uint256 /*amount*/ ) external pure returns (bool) {
        revert NonTransferable();
    }

    // mint raw debt amount (principal) to `to` — stored as scaled
    function mint(address to, uint256 amount) external onlyMinter {
        uint256 liq = _borrowIndex();
        uint256 scaled = (amount * RAY) / liq;
        _scaledBalances[to] += scaled;
        _totalScaledSupply += scaled;
        emit Transfer(address(0), to, amount);
    }

    // burn raw debt amount from `from`
    function burn(address from, uint256 amount) external onlyMinter {
        uint256 liq = _borrowIndex();
        uint256 scaled = (amount * RAY) / liq;
        if (_scaledBalances[from] < scaled) revert InsufficientBalance();
        _scaledBalances[from] -= scaled;
        _totalScaledSupply -= scaled;
        emit Transfer(from, address(0), amount);
    }
}
