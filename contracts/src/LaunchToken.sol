// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Burnable} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import {ERC20Capped} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Capped.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";

/**
 * @title LaunchToken
 * @author Aperture Labs (portfolio)
 * @notice Fixed-cap ERC-20 used as the sale asset for {TokenPresale}.
 * @dev Combines OpenZeppelin v5 {ERC20}, {ERC20Capped}, {ERC20Burnable}, and {Ownable2Step}.
 *      The supply cap is immutable and enforced on every mint via {ERC20Capped-_update}.
 *      Ownership uses a two-step transfer so a mistyped owner cannot brick mint authority.
 */
contract LaunchToken is ERC20, ERC20Capped, ERC20Burnable, Ownable2Step {
    /// @notice The mint recipient was the zero address.
    error ZeroAddress();
    /// @notice Mint amount must be greater than zero.
    error ZeroAmount();

    /**
     * @notice Emitted when the owner mints new tokens.
     * @param to Recipient of the newly minted tokens.
     * @param amount Token amount minted (18 decimals).
     */
    event TokensMinted(address indexed to, uint256 amount);

    /**
     * @notice Deploy a capped launch token.
     * @param name_ ERC-20 name.
     * @param symbol_ ERC-20 symbol.
     * @param cap_ Maximum total supply, in wei (18 decimals). Must be non-zero.
     * @param initialOwner Account that receives mint and ownership rights.
     */
    constructor(string memory name_, string memory symbol_, uint256 cap_, address initialOwner)
        ERC20(name_, symbol_)
        ERC20Capped(cap_)
        Ownable(initialOwner)
    {}

    /**
     * @notice Mint `amount` tokens to `to`, reverting if the supply cap would be exceeded.
     * @dev Restricted to the current owner. Cap checks live in {ERC20Capped-_update}.
     * @param to Recipient of the minted tokens.
     * @param amount Amount to mint, in token wei.
     */
    function mint(address to, uint256 amount) external onlyOwner {
        if (to == address(0)) revert ZeroAddress();
        if (amount == 0) revert ZeroAmount();
        _mint(to, amount);
        emit TokensMinted(to, amount);
    }

    /// @inheritdoc ERC20Capped
    function cap() public view override returns (uint256) {
        return super.cap();
    }

    /// @dev Required override because both {ERC20} and {ERC20Capped} define `_update`.
    function _update(address from, address to, uint256 value) internal override(ERC20, ERC20Capped) {
        super._update(from, to, value);
    }
}
