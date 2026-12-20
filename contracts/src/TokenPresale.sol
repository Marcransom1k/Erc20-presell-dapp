// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title TokenPresale
 * @author Aperture Labs (portfolio)
 * @notice ETH-funded token presale with a soft cap, hard cap, per-wallet bounds, and refunds.
 * @dev Security properties:
 *      - Checks-Effects-Interactions on every state-changing path that moves ETH or tokens.
 *      - {ReentrancyGuard} on contribute, claim, refund, withdraw, and recovery.
 *      - {Pausable} emergency stop on contributions only; claims and refunds stay open.
 *      - {Ownable2Step} for privileged operations.
 *      - {SafeERC20} for token transfers.
 *      - Custom errors instead of revert strings.
 *
 *      Lifecycle:
 *      1. Owner funds the contract with at least {tokensFor}(`hardCap`) sale tokens.
 *      2. Wallets call {contribute} with ETH during `[startTime, endTime]`.
 *      3. Anyone may call {finalize} after `endTime` or once `hardCap` is reached.
 *      4a. Soft cap met: buyers {claimTokens}; owner {withdrawProceeds} and {recoverUnsoldTokens}.
 *      4b. Soft cap missed: buyers {claimRefund}; owner {recoverUnsoldTokens}.
 */
contract TokenPresale is Ownable2Step, Pausable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    /// @notice Sale token distributed to buyers after a successful raise.
    IERC20 public immutable token;
    /// @notice Token wei credited per 1 ETH contributed (18-decimal rate).
    uint256 public immutable rate;
    /// @notice Unix timestamp when contributions open (inclusive).
    uint256 public immutable startTime;
    /// @notice Unix timestamp when contributions close (inclusive).
    uint256 public immutable endTime;
    /// @notice Minimum ETH that must be raised for the sale to succeed.
    uint256 public immutable softCap;
    /// @notice Maximum ETH the sale will accept.
    uint256 public immutable hardCap;
    /// @notice Minimum ETH a wallet must contribute in total (first fill may be lower; see {contribute}).
    uint256 public immutable minContribution;
    /// @notice Maximum ETH a single wallet may contribute in total.
    uint256 public immutable maxContribution;

    /// @notice ETH raised so far.
    uint256 public totalRaised;
    /// @notice Sale tokens owed to buyers, equal to {tokensFor}(`totalRaised`).
    uint256 public tokensSold;
    /// @notice Sale tokens already claimed by buyers after a successful finalize.
    uint256 public tokensClaimed;
    /// @notice True after {finalize} has locked the sale outcome.
    bool public finalized;
    /// @notice True if {finalize} recorded `totalRaised >= softCap`.
    bool public saleSucceeded;
    /// @notice True after the owner has withdrawn ETH from a successful sale.
    bool public proceedsWithdrawn;

    /// @notice ETH contributed by each wallet.
    mapping(address => uint256) public contributions;
    /// @notice True if the wallet has claimed sale tokens.
    mapping(address => bool) public hasClaimed;
    /// @notice True if the wallet has claimed an ETH refund.
    mapping(address => bool) public hasRefunded;

    /// @notice High-level sale phase derived from time, raise, and finalization.
    enum SalePhase {
        Pending,
        Active,
        Ended,
        Succeeded,
        Failed
    }

    error ZeroAddress();
    error ZeroAmount();
    error InvalidTimeWindow();
    error InvalidCaps();
    error InvalidContributionBounds();
    error InvalidRate();
    error SaleNotStarted();
    error SaleClosed();
    error SaleStillActive();
    error SaleAlreadyFinalized();
    error SaleNotFinalized();
    error SoftCapNotMet();
    error SoftCapMet();
    error HardCapExceeded();
    error BelowMinContribution();
    error AboveMaxContribution();
    error AlreadyClaimed();
    error AlreadyRefunded();
    error NothingToClaim();
    error NothingToRefund();
    error ProceedsAlreadyWithdrawn();
    error InsufficientTokenInventory();
    error EthTransferFailed();
    error ZeroTokenOut();
    error DirectEthNotAccepted();

    event Contributed(address indexed buyer, uint256 ethAmount, uint256 tokenAmount, uint256 totalRaised);
    event Finalized(bool succeeded, uint256 totalRaised, uint256 tokensSold);
    event TokensClaimed(address indexed buyer, uint256 tokenAmount);
    event RefundClaimed(address indexed buyer, uint256 ethAmount);
    event ProceedsWithdrawn(address indexed owner, uint256 ethAmount);
    event UnsoldTokensRecovered(address indexed owner, uint256 tokenAmount);
    event PausedByOwner(address indexed owner);
    event UnpausedByOwner(address indexed owner);

    /**
     * @notice Configure an immutable presale.
     * @param token_ ERC-20 sold in this presale.
     * @param rate_ Token wei credited per 1 ETH (e.g. `10_000 ether` = 10,000 tokens / ETH).
     * @param startTime_ Contribution open timestamp (inclusive).
     * @param endTime_ Contribution close timestamp (inclusive). Must be after `startTime_`.
     * @param softCap_ Minimum raise in wei for success.
     * @param hardCap_ Maximum raise in wei.
     * @param minContribution_ Per-wallet minimum contribution in wei.
     * @param maxContribution_ Per-wallet maximum contribution in wei.
     * @param initialOwner Owner of pause, withdraw, and recovery rights.
     */
    constructor(
        IERC20 token_,
        uint256 rate_,
        uint256 startTime_,
        uint256 endTime_,
        uint256 softCap_,
        uint256 hardCap_,
        uint256 minContribution_,
        uint256 maxContribution_,
        address initialOwner
    ) Ownable(initialOwner) {
        if (address(token_) == address(0) || initialOwner == address(0)) revert ZeroAddress();
        if (rate_ == 0) revert InvalidRate();
        if (startTime_ < block.timestamp || endTime_ <= startTime_) revert InvalidTimeWindow();
        if (softCap_ == 0 || hardCap_ == 0 || softCap_ > hardCap_) revert InvalidCaps();
        if (minContribution_ == 0 || maxContribution_ < minContribution_ || maxContribution_ > hardCap_) {
            revert InvalidContributionBounds();
        }
        // Dust contributions that would mint zero tokens are rejected later; require the
        // minimum ticket itself to purchase a non-zero amount so the sale is usable.
        if ((minContribution_ * rate_) / 1 ether == 0) revert ZeroTokenOut();
        if ((hardCap_ * rate_) / 1 ether == 0) revert ZeroTokenOut();

        token = token_;
        rate = rate_;
        startTime = startTime_;
        endTime = endTime_;
        softCap = softCap_;
        hardCap = hardCap_;
        minContribution = minContribution_;
        maxContribution = maxContribution_;
    }

    /**
     * @notice Contribute ETH to the presale.
     * @dev Reverts if paused, outside the time window, or if wallet / hard-cap bounds break.
     *      A wallet's first contribution must be at least `minContribution`, unless the remaining
     *      hard-cap room is smaller than the minimum — in that case the buyer may fill the cap.
     *      Follow-on contributions may be any positive amount that keeps the wallet at or below
     *      `maxContribution` and the sale at or below `hardCap`.
     */
    function contribute() external payable nonReentrant whenNotPaused {
        if (block.timestamp < startTime) revert SaleNotStarted();
        if (block.timestamp > endTime || totalRaised >= hardCap) revert SaleClosed();
        if (msg.value == 0) revert ZeroAmount();

        uint256 remainingHardCap = hardCap - totalRaised;
        if (msg.value > remainingHardCap) revert HardCapExceeded();

        uint256 previous = contributions[msg.sender];
        uint256 updated = previous + msg.value;
        if (updated > maxContribution) revert AboveMaxContribution();

        if (previous == 0 && msg.value < minContribution) {
            // Allow a sub-minimum ticket only when it exactly fills the remaining hard cap.
            bool fillsRemainingCap = msg.value == remainingHardCap;
            if (!fillsRemainingCap) revert BelowMinContribution();
        }

        uint256 tokenAmount = tokensFor(msg.value);
        if (tokenAmount == 0) revert ZeroTokenOut();

        uint256 inventory = token.balanceOf(address(this));
        uint256 reserved = tokensSold - tokensClaimed;
        if (inventory < reserved + tokenAmount) revert InsufficientTokenInventory();

        contributions[msg.sender] = updated;
        totalRaised += msg.value;
        tokensSold += tokenAmount;

        emit Contributed(msg.sender, msg.value, tokenAmount, totalRaised);
    }

    /**
     * @notice Lock the sale outcome after the deadline or once the hard cap is reached.
     * @dev Callable by anyone so a missing owner cannot trap buyer funds.
     */
    function finalize() external nonReentrant {
        if (finalized) revert SaleAlreadyFinalized();
        bool hardCapReached = totalRaised >= hardCap;
        bool deadlinePassed = block.timestamp > endTime;
        if (!hardCapReached && !deadlinePassed) revert SaleStillActive();

        finalized = true;
        saleSucceeded = totalRaised >= softCap;

        emit Finalized(saleSucceeded, totalRaised, tokensSold);
    }

    /**
     * @notice Claim purchased tokens after a successful finalization.
     */
    function claimTokens() external nonReentrant {
        if (!finalized) revert SaleNotFinalized();
        if (!saleSucceeded) revert SoftCapNotMet();
        if (hasClaimed[msg.sender]) revert AlreadyClaimed();

        uint256 contributed = contributions[msg.sender];
        if (contributed == 0) revert NothingToClaim();

        uint256 tokenAmount = tokensFor(contributed);
        hasClaimed[msg.sender] = true;
        tokensClaimed += tokenAmount;

        emit TokensClaimed(msg.sender, tokenAmount);
        token.safeTransfer(msg.sender, tokenAmount);
    }

    /**
     * @notice Claim an ETH refund after a failed finalization (soft cap missed).
     * @dev Requires the deadline to have passed, matching the public sale rule that refunds
     *      open only once the raise window is over and the soft cap was not reached.
     */
    function claimRefund() external nonReentrant {
        if (block.timestamp <= endTime) revert SaleStillActive();
        if (!finalized) revert SaleNotFinalized();
        if (saleSucceeded) revert SoftCapMet();
        if (hasRefunded[msg.sender]) revert AlreadyRefunded();

        uint256 contributed = contributions[msg.sender];
        if (contributed == 0) revert NothingToRefund();

        hasRefunded[msg.sender] = true;
        contributions[msg.sender] = 0;

        emit RefundClaimed(msg.sender, contributed);

        (bool ok,) = msg.sender.call{value: contributed}("");
        if (!ok) revert EthTransferFailed();
    }

    /**
     * @notice Withdraw raised ETH after a successful finalization.
     */
    function withdrawProceeds() external nonReentrant onlyOwner {
        if (!finalized) revert SaleNotFinalized();
        if (!saleSucceeded) revert SoftCapNotMet();
        if (proceedsWithdrawn) revert ProceedsAlreadyWithdrawn();

        uint256 amount = address(this).balance;
        if (amount == 0) revert ZeroAmount();

        proceedsWithdrawn = true;

        emit ProceedsWithdrawn(owner(), amount);

        (bool ok,) = owner().call{value: amount}("");
        if (!ok) revert EthTransferFailed();
    }

    /**
     * @notice Recover unsold (or, on failure, all) sale tokens after finalization.
     * @dev On success, tokens still owed to unclaimed buyers stay in the contract.
     *      On failure, every remaining sale token is recoverable because buyers receive ETH refunds.
     */
    function recoverUnsoldTokens() external nonReentrant onlyOwner {
        if (!finalized) revert SaleNotFinalized();

        uint256 inventory = token.balanceOf(address(this));
        uint256 reserved = saleSucceeded ? tokensSold - tokensClaimed : 0;
        if (inventory <= reserved) revert ZeroAmount();

        uint256 recoverable = inventory - reserved;
        emit UnsoldTokensRecovered(owner(), recoverable);
        token.safeTransfer(owner(), recoverable);
    }

    /// @notice Pause contributions. Claims and refunds remain available.
    function pause() external onlyOwner {
        _pause();
        emit PausedByOwner(msg.sender);
    }

    /// @notice Resume contributions.
    function unpause() external onlyOwner {
        _unpause();
        emit UnpausedByOwner(msg.sender);
    }

    /// @notice Convert an ETH amount (wei) into sale tokens using the immutable rate.
    function tokensFor(uint256 weiAmount) public view returns (uint256) {
        return (weiAmount * rate) / 1 ether;
    }

    /// @notice Tokens the presale still needs to cover the hard cap.
    function tokensRequiredForHardCap() public view returns (uint256) {
        return tokensFor(hardCap);
    }

    /// @notice Current sale phase for front ends and indexers.
    function salePhase() public view returns (SalePhase) {
        if (finalized) {
            return saleSucceeded ? SalePhase.Succeeded : SalePhase.Failed;
        }
        if (block.timestamp < startTime) return SalePhase.Pending;
        if (block.timestamp > endTime || totalRaised >= hardCap) return SalePhase.Ended;
        return SalePhase.Active;
    }

    /// @notice Tokens `buyer` can claim after a successful finalize.
    function claimableTokens(address buyer) external view returns (uint256) {
        if (!finalized || !saleSucceeded || hasClaimed[buyer]) return 0;
        return tokensFor(contributions[buyer]);
    }

    /// @notice ETH `buyer` can reclaim after a failed finalize.
    function refundableAmount(address buyer) external view returns (uint256) {
        if (!finalized || saleSucceeded || hasRefunded[buyer]) return 0;
        if (block.timestamp <= endTime) return 0;
        return contributions[buyer];
    }

    /// @dev Reject accidental ETH transfers. Contributions must go through {contribute}.
    receive() external payable {
        revert DirectEthNotAccepted();
    }

    fallback() external payable {
        revert DirectEthNotAccepted();
    }
}
