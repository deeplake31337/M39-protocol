// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

library BoolUtils {
    function toUint8(bool b) internal pure returns (uint8) {
        return b ? 1 : 0;
    }

    function toBool(uint8 v) internal pure returns (bool) {
        return v != 0;
    }
}
