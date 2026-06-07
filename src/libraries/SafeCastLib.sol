// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

library SafeCastLib {
    function toUint128(uint256 x) internal pure returns (uint128) {
        require(x <= type(uint128).max, "SafeCast: OVERFLOW_UINT128");
        return uint128(x);
    }

    function toUint64(uint256 x) internal pure returns (uint64) {
        require(x <= type(uint64).max, "SafeCast: OVERFLOW_UINT64");
        return uint64(x);
    }

    function toUint32(uint256 x) internal pure returns (uint32) {
        require(x <= type(uint32).max, "SafeCast: OVERFLOW_UINT32");
        return uint32(x);
    }

    function toUint16(uint256 x) internal pure returns (uint16) {
        require(x <= type(uint16).max, "SafeCast: OVERFLOW_UINT16");
        return uint16(x);
    }

    function toUint8(uint256 x) internal pure returns (uint8) {
        require(x <= type(uint8).max, "SafeCast: OVERFLOW_UINT8");
        return uint8(x);
    }
}
