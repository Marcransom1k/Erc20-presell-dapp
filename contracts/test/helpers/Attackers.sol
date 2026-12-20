// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TokenPresale} from "../../src/TokenPresale.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @dev Reenters {TokenPresale.claimRefund} from the ETH receive hook.
contract RefundReenterer {
    TokenPresale public immutable presale;
    bool public entered;

    constructor(TokenPresale presale_) {
        presale = presale_;
    }

    function contribute() external payable {
        presale.contribute{value: msg.value}();
    }

    function attack() external {
        presale.claimRefund();
    }

    receive() external payable {
        if (!entered) {
            entered = true;
            presale.claimRefund();
        }
    }
}

/// @dev ERC-20 that reenters {TokenPresale.claimTokens} during transfer.
contract ReentrantToken is ERC20 {
    TokenPresale public presale;
    bool public armed;

    constructor() ERC20("Reentrant", "RNT") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function arm(TokenPresale presale_) external {
        presale = presale_;
        armed = true;
    }

    function transfer(address to, uint256 amount) public override returns (bool) {
        bool ok = super.transfer(to, amount);
        if (armed && address(presale) != address(0)) {
            armed = false;
            presale.claimTokens();
        }
        return ok;
    }
}

/// @dev Buyer that claims through a helper so the malicious token's `to` is this contract.
contract ClaimReenterer {
    TokenPresale public immutable presale;

    constructor(TokenPresale presale_) {
        presale = presale_;
    }

    function contribute() external payable {
        presale.contribute{value: msg.value}();
    }

    function attack() external {
        presale.claimTokens();
    }
}

/// @dev Owner stand-in that rejects ETH, used to assert withdraw failure handling.
contract RejectEther {
    TokenPresale public presale;

    function setPresale(TokenPresale presale_) external {
        presale = presale_;
    }

    function withdraw() external {
        presale.withdrawProceeds();
    }

    receive() external payable {
        revert("no eth");
    }
}
