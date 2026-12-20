// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {LaunchToken} from "../src/LaunchToken.sol";
import {TokenPresale} from "../src/TokenPresale.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {RefundReenterer, ReentrantToken, ClaimReenterer, RejectEther} from "./helpers/Attackers.sol";

contract TokenPresaleTest is Test {
    LaunchToken internal token;
    TokenPresale internal presale;

    address internal owner = makeAddr("owner");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal carol = makeAddr("carol");

    uint256 internal constant RATE = 10_000 ether;
    uint256 internal constant SOFT_CAP = 10 ether;
    uint256 internal constant HARD_CAP = 50 ether;
    uint256 internal constant MIN_CONTRIBUTION = 0.1 ether;
    uint256 internal constant MAX_CONTRIBUTION = 5 ether;
    uint256 internal constant TOKEN_CAP = 1_000_000 ether;

    uint256 internal startTime;
    uint256 internal endTime;

    function setUp() public {
        vm.warp(1_700_000_000);
        startTime = block.timestamp + 1 hours;
        endTime = startTime + 7 days;

        token = new LaunchToken("Aperture", "APTR", TOKEN_CAP, owner);
        presale = _deployPresale(IERC20(address(token)), owner);

        uint256 inventory = presale.tokensRequiredForHardCap();
        vm.prank(owner);
        token.mint(address(presale), inventory);

        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
        vm.deal(carol, 100 ether);
        vm.deal(owner, 1 ether);
    }

    function _deployPresale(IERC20 saleToken, address initialOwner) internal returns (TokenPresale) {
        return new TokenPresale(
            saleToken,
            RATE,
            startTime,
            endTime,
            SOFT_CAP,
            HARD_CAP,
            MIN_CONTRIBUTION,
            MAX_CONTRIBUTION,
            initialOwner
        );
    }

    function _openSale() internal {
        vm.warp(startTime);
    }

    function _closeSale() internal {
        vm.warp(endTime + 1);
    }

    function _contribute(address buyer, uint256 amount) internal {
        vm.prank(buyer);
        presale.contribute{value: amount}();
    }

    /*//////////////////////////////////////////////////////////////
                                CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    function test_ConstructorSetsImmutables() public view {
        assertEq(address(presale.token()), address(token));
        assertEq(presale.rate(), RATE);
        assertEq(presale.startTime(), startTime);
        assertEq(presale.endTime(), endTime);
        assertEq(presale.softCap(), SOFT_CAP);
        assertEq(presale.hardCap(), HARD_CAP);
        assertEq(presale.minContribution(), MIN_CONTRIBUTION);
        assertEq(presale.maxContribution(), MAX_CONTRIBUTION);
        assertEq(presale.owner(), owner);
        assertEq(uint256(presale.salePhase()), uint256(TokenPresale.SalePhase.Pending));
        assertEq(presale.tokensRequiredForHardCap(), 500_000 ether);
    }

    function test_ConstructorRejectsZeroToken() public {
        vm.expectRevert(TokenPresale.ZeroAddress.selector);
        new TokenPresale(
            IERC20(address(0)),
            RATE,
            startTime,
            endTime,
            SOFT_CAP,
            HARD_CAP,
            MIN_CONTRIBUTION,
            MAX_CONTRIBUTION,
            owner
        );
    }

    function test_ConstructorRejectsInvalidWindow() public {
        vm.expectRevert(TokenPresale.InvalidTimeWindow.selector);
        new TokenPresale(
            IERC20(address(token)),
            RATE,
            block.timestamp - 1,
            endTime,
            SOFT_CAP,
            HARD_CAP,
            MIN_CONTRIBUTION,
            MAX_CONTRIBUTION,
            owner
        );

        vm.expectRevert(TokenPresale.InvalidTimeWindow.selector);
        new TokenPresale(
            IERC20(address(token)),
            RATE,
            startTime,
            startTime,
            SOFT_CAP,
            HARD_CAP,
            MIN_CONTRIBUTION,
            MAX_CONTRIBUTION,
            owner
        );
    }

    function test_ConstructorRejectsInvalidCaps() public {
        vm.expectRevert(TokenPresale.InvalidCaps.selector);
        new TokenPresale(
            IERC20(address(token)),
            RATE,
            startTime,
            endTime,
            0,
            HARD_CAP,
            MIN_CONTRIBUTION,
            MAX_CONTRIBUTION,
            owner
        );

        vm.expectRevert(TokenPresale.InvalidCaps.selector);
        new TokenPresale(
            IERC20(address(token)),
            RATE,
            startTime,
            endTime,
            HARD_CAP + 1,
            HARD_CAP,
            MIN_CONTRIBUTION,
            MAX_CONTRIBUTION,
            owner
        );
    }

    function test_ConstructorRejectsInvalidBounds() public {
        vm.expectRevert(TokenPresale.InvalidContributionBounds.selector);
        new TokenPresale(
            IERC20(address(token)),
            RATE,
            startTime,
            endTime,
            SOFT_CAP,
            HARD_CAP,
            0,
            MAX_CONTRIBUTION,
            owner
        );

        vm.expectRevert(TokenPresale.InvalidContributionBounds.selector);
        new TokenPresale(
            IERC20(address(token)),
            RATE,
            startTime,
            endTime,
            SOFT_CAP,
            HARD_CAP,
            MAX_CONTRIBUTION,
            MIN_CONTRIBUTION,
            owner
        );
    }

    function test_ConstructorRejectsZeroRate() public {
        vm.expectRevert(TokenPresale.InvalidRate.selector);
        new TokenPresale(
            IERC20(address(token)),
            0,
            startTime,
            endTime,
            SOFT_CAP,
            HARD_CAP,
            MIN_CONTRIBUTION,
            MAX_CONTRIBUTION,
            owner
        );
    }

    /*//////////////////////////////////////////////////////////////
                              CONTRIBUTIONS
    //////////////////////////////////////////////////////////////*/

    function test_ContributeHappyPath() public {
        _openSale();
        uint256 amount = 1 ether;
        uint256 expectedTokens = presale.tokensFor(amount);

        vm.expectEmit(true, false, false, true);
        emit TokenPresale.Contributed(alice, amount, expectedTokens, amount);

        _contribute(alice, amount);

        assertEq(presale.contributions(alice), amount);
        assertEq(presale.totalRaised(), amount);
        assertEq(presale.tokensSold(), expectedTokens);
        assertEq(address(presale).balance, amount);
        assertEq(uint256(presale.salePhase()), uint256(TokenPresale.SalePhase.Active));
    }

    function test_ContributeRevertsBeforeStart() public {
        vm.prank(alice);
        vm.expectRevert(TokenPresale.SaleNotStarted.selector);
        presale.contribute{value: 1 ether}();
    }

    function test_ContributeSucceedsAtStartAndEndBoundaries() public {
        vm.warp(startTime);
        _contribute(alice, 1 ether);

        vm.warp(endTime);
        _contribute(bob, 1 ether);

        assertEq(presale.totalRaised(), 2 ether);
    }

    function test_ContributeRevertsAfterEnd() public {
        vm.warp(endTime + 1);
        vm.prank(alice);
        vm.expectRevert(TokenPresale.SaleClosed.selector);
        presale.contribute{value: 1 ether}();
    }

    function test_ContributeRevertsBelowMin() public {
        _openSale();
        vm.prank(alice);
        vm.expectRevert(TokenPresale.BelowMinContribution.selector);
        presale.contribute{value: MIN_CONTRIBUTION - 1}();
    }

    function test_ContributeRevertsAboveMax() public {
        _openSale();
        vm.prank(alice);
        vm.expectRevert(TokenPresale.AboveMaxContribution.selector);
        presale.contribute{value: MAX_CONTRIBUTION + 1}();
    }

    function test_WalletCanTopUpToMax() public {
        _openSale();
        _contribute(alice, 2 ether);
        _contribute(alice, 3 ether);
        assertEq(presale.contributions(alice), MAX_CONTRIBUTION);

        vm.prank(alice);
        vm.expectRevert(TokenPresale.AboveMaxContribution.selector);
        presale.contribute{value: 1}();
    }

    function test_ContributeRevertsWhenHardCapExceeded() public {
        _openSale();
        _contribute(alice, 5 ether);
        _contribute(bob, 5 ether);
        _contribute(carol, 5 ether);

        address dave = makeAddr("dave");
        address erin = makeAddr("erin");
        address frank = makeAddr("frank");
        address gina = makeAddr("gina");
        address hank = makeAddr("hank");
        address ivy = makeAddr("ivy");
        address jules = makeAddr("jules");
        vm.deal(dave, 10 ether);
        vm.deal(erin, 10 ether);
        vm.deal(frank, 10 ether);
        vm.deal(gina, 10 ether);
        vm.deal(hank, 10 ether);
        vm.deal(ivy, 10 ether);
        vm.deal(jules, 10 ether);

        _contribute(dave, 5 ether);
        _contribute(erin, 5 ether);
        _contribute(frank, 5 ether);
        _contribute(gina, 5 ether);
        _contribute(hank, 5 ether);
        _contribute(ivy, 5 ether);
        _contribute(jules, 5 ether);

        assertEq(presale.totalRaised(), HARD_CAP);

        address late = makeAddr("late");
        vm.deal(late, 1 ether);
        vm.prank(late);
        vm.expectRevert(TokenPresale.SaleClosed.selector);
        presale.contribute{value: 0.1 ether}();
    }

    function test_ContributeRevertsIfWouldExceedHardCap() public {
        _openSale();
        // Raise to 49.95 ETH, leaving 0.05 ETH of room (below min).
        for (uint256 i = 0; i < 9; i++) {
            address buyer = address(uint160(0xA11CE + i));
            vm.deal(buyer, 10 ether);
            _contribute(buyer, 5 ether);
        }
        address filler = makeAddr("filler");
        vm.deal(filler, 10 ether);
        _contribute(filler, 4.95 ether);
        assertEq(presale.totalRaised(), 49.95 ether);

        vm.prank(alice);
        vm.expectRevert(TokenPresale.HardCapExceeded.selector);
        presale.contribute{value: 0.1 ether}();
    }

    function test_SubMinFillAllowedWhenItExactlyHitsHardCap() public {
        _openSale();
        for (uint256 i = 0; i < 9; i++) {
            address buyer = address(uint160(0xB0B + i));
            vm.deal(buyer, 10 ether);
            _contribute(buyer, 5 ether);
        }
        address filler = makeAddr("filler2");
        vm.deal(filler, 10 ether);
        _contribute(filler, 4.95 ether);

        _contribute(alice, 0.05 ether);
        assertEq(presale.totalRaised(), HARD_CAP);
        assertEq(uint256(presale.salePhase()), uint256(TokenPresale.SalePhase.Ended));
    }

    function test_ContributeRevertsOnZeroValue() public {
        _openSale();
        vm.prank(alice);
        vm.expectRevert(TokenPresale.ZeroAmount.selector);
        presale.contribute{value: 0}();
    }

    function test_ContributeRevertsWithoutInventory() public {
        LaunchToken emptyToken = new LaunchToken("Aperture", "APTR", TOKEN_CAP, owner);
        TokenPresale emptySale = _deployPresale(IERC20(address(emptyToken)), owner);

        _openSale();
        vm.prank(alice);
        vm.expectRevert(TokenPresale.InsufficientTokenInventory.selector);
        emptySale.contribute{value: 1 ether}();
    }

    function test_DirectEthTransferRejected() public {
        _openSale();
        vm.prank(alice);
        (bool ok, bytes memory data) = address(presale).call{value: 1 ether}("");
        assertFalse(ok);
        assertEq(bytes4(data), TokenPresale.DirectEthNotAccepted.selector);
        assertEq(address(presale).balance, 0);
    }

    /*//////////////////////////////////////////////////////////////
                           SOFT CAP SUCCESS
    //////////////////////////////////////////////////////////////*/

    function test_SoftCapSuccessClaimAndWithdraw() public {
        _openSale();
        _contribute(alice, 5 ether);
        _contribute(bob, 5 ether);
        assertEq(presale.totalRaised(), SOFT_CAP);

        _closeSale();
        presale.finalize();

        assertTrue(presale.finalized());
        assertTrue(presale.saleSucceeded());
        assertEq(uint256(presale.salePhase()), uint256(TokenPresale.SalePhase.Succeeded));

        uint256 aliceTokens = presale.tokensFor(5 ether);
        assertEq(presale.claimableTokens(alice), aliceTokens);

        vm.prank(alice);
        presale.claimTokens();
        assertEq(token.balanceOf(alice), aliceTokens);
        assertTrue(presale.hasClaimed(alice));
        assertEq(presale.claimableTokens(alice), 0);

        uint256 ownerBefore = owner.balance;
        vm.prank(owner);
        presale.withdrawProceeds();
        assertEq(owner.balance, ownerBefore + 10 ether);
        assertTrue(presale.proceedsWithdrawn());
        assertEq(address(presale).balance, 0);

        uint256 unsold = token.balanceOf(address(presale)) - presale.tokensFor(5 ether);
        vm.prank(owner);
        presale.recoverUnsoldTokens();
        assertEq(token.balanceOf(owner), unsold);
        assertEq(token.balanceOf(address(presale)), presale.tokensFor(5 ether));

        vm.prank(bob);
        presale.claimTokens();
        assertEq(token.balanceOf(bob), presale.tokensFor(5 ether));
        assertEq(token.balanceOf(address(presale)), 0);
    }

    function test_FinalizeEarlyWhenHardCapReached() public {
        _openSale();
        for (uint256 i = 0; i < 10; i++) {
            address buyer = address(uint160(0xC0FFEE + i));
            vm.deal(buyer, 10 ether);
            _contribute(buyer, 5 ether);
        }
        assertEq(presale.totalRaised(), HARD_CAP);

        presale.finalize();
        assertTrue(presale.saleSucceeded());
        assertEq(uint256(presale.salePhase()), uint256(TokenPresale.SalePhase.Succeeded));
    }

    function test_ClaimRevertsIfAlreadyClaimed() public {
        _openSale();
        _contribute(alice, 5 ether);
        _contribute(bob, 5 ether);
        _closeSale();
        presale.finalize();

        vm.startPrank(alice);
        presale.claimTokens();
        vm.expectRevert(TokenPresale.AlreadyClaimed.selector);
        presale.claimTokens();
        vm.stopPrank();
    }

    function test_ClaimRevertsForNonParticipant() public {
        _openSale();
        _contribute(alice, 5 ether);
        _contribute(bob, 5 ether);
        _closeSale();
        presale.finalize();

        vm.prank(carol);
        vm.expectRevert(TokenPresale.NothingToClaim.selector);
        presale.claimTokens();
    }

    function test_ClaimRevertsBeforeFinalize() public {
        _openSale();
        _contribute(alice, 5 ether);
        vm.prank(alice);
        vm.expectRevert(TokenPresale.SaleNotFinalized.selector);
        presale.claimTokens();
    }

    function test_WithdrawRevertsOnSecondCall() public {
        _openSale();
        _contribute(alice, 5 ether);
        _contribute(bob, 5 ether);
        _closeSale();
        presale.finalize();

        vm.startPrank(owner);
        presale.withdrawProceeds();
        vm.expectRevert(TokenPresale.ProceedsAlreadyWithdrawn.selector);
        presale.withdrawProceeds();
        vm.stopPrank();
    }

    /*//////////////////////////////////////////////////////////////
                           SOFT CAP FAILURE
    //////////////////////////////////////////////////////////////*/

    function test_SoftCapMissRefundsAndTokenRecovery() public {
        _openSale();
        _contribute(alice, 2 ether);
        _contribute(bob, 3 ether);
        assertLt(presale.totalRaised(), SOFT_CAP);

        vm.prank(alice);
        vm.expectRevert(TokenPresale.SaleStillActive.selector);
        presale.claimRefund();

        _closeSale();
        presale.finalize();

        assertTrue(presale.finalized());
        assertFalse(presale.saleSucceeded());
        assertEq(uint256(presale.salePhase()), uint256(TokenPresale.SalePhase.Failed));
        assertEq(presale.refundableAmount(alice), 2 ether);

        uint256 aliceBefore = alice.balance;
        vm.prank(alice);
        presale.claimRefund();
        assertEq(alice.balance, aliceBefore + 2 ether);
        assertTrue(presale.hasRefunded(alice));
        assertEq(presale.contributions(alice), 0);

        vm.prank(alice);
        vm.expectRevert(TokenPresale.AlreadyRefunded.selector);
        presale.claimRefund();

        vm.prank(alice);
        vm.expectRevert(TokenPresale.SoftCapNotMet.selector);
        presale.claimTokens();

        vm.prank(owner);
        vm.expectRevert(TokenPresale.SoftCapNotMet.selector);
        presale.withdrawProceeds();

        uint256 inventory = token.balanceOf(address(presale));
        vm.prank(owner);
        presale.recoverUnsoldTokens();
        assertEq(token.balanceOf(owner), inventory);
        assertEq(token.balanceOf(address(presale)), 0);

        uint256 bobBefore = bob.balance;
        vm.prank(bob);
        presale.claimRefund();
        assertEq(bob.balance, bobBefore + 3 ether);
        assertEq(address(presale).balance, 0);
    }

    function test_RefundRevertsBeforeDeadlineEvenIfSoftCapMissed() public {
        _openSale();
        _contribute(alice, 1 ether);
        vm.warp(endTime);
        // Deadline is inclusive for contributions; refunds open only after endTime.
        vm.prank(alice);
        vm.expectRevert(TokenPresale.SaleStillActive.selector);
        presale.claimRefund();
    }

    function test_RefundRevertsWhenSoftCapMet() public {
        _openSale();
        _contribute(alice, 5 ether);
        _contribute(bob, 5 ether);
        _closeSale();
        presale.finalize();

        vm.prank(alice);
        vm.expectRevert(TokenPresale.SoftCapMet.selector);
        presale.claimRefund();
    }

    function test_FinalizeRevertsWhileSaleActive() public {
        _openSale();
        _contribute(alice, 1 ether);
        vm.expectRevert(TokenPresale.SaleStillActive.selector);
        presale.finalize();
    }

    function test_FinalizeRevertsAtExactEndTimeIfHardCapNotReached() public {
        _openSale();
        _contribute(alice, 1 ether);
        vm.warp(endTime);
        vm.expectRevert(TokenPresale.SaleStillActive.selector);
        presale.finalize();
    }

    function test_FinalizeRevertsIfAlreadyFinalized() public {
        _openSale();
        _contribute(alice, 1 ether);
        _closeSale();
        presale.finalize();
        vm.expectRevert(TokenPresale.SaleAlreadyFinalized.selector);
        presale.finalize();
    }

    /*//////////////////////////////////////////////////////////////
                             PAUSE / AUTH
    //////////////////////////////////////////////////////////////*/

    function test_PauseBlocksContributeAndUnpauseRestores() public {
        _openSale();

        vm.prank(owner);
        presale.pause();
        assertTrue(presale.paused());

        vm.prank(alice);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        presale.contribute{value: 1 ether}();

        vm.prank(owner);
        presale.unpause();
        assertFalse(presale.paused());

        _contribute(alice, 1 ether);
        assertEq(presale.contributions(alice), 1 ether);
    }

    function test_PauseDoesNotBlockRefunds() public {
        _openSale();
        _contribute(alice, 1 ether);
        _closeSale();
        presale.finalize();

        vm.prank(owner);
        presale.pause();

        uint256 beforeBal = alice.balance;
        vm.prank(alice);
        presale.claimRefund();
        assertEq(alice.balance, beforeBal + 1 ether);
    }

    function test_PauseDoesNotBlockClaims() public {
        _openSale();
        _contribute(alice, 5 ether);
        _contribute(bob, 5 ether);
        _closeSale();
        presale.finalize();

        vm.prank(owner);
        presale.pause();

        vm.prank(alice);
        presale.claimTokens();
        assertEq(token.balanceOf(alice), presale.tokensFor(5 ether));
    }

    function test_UnauthorizedCallersCannotAdmin() public {
        vm.startPrank(alice);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        presale.pause();

        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        presale.unpause();

        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        presale.withdrawProceeds();

        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        presale.recoverUnsoldTokens();
        vm.stopPrank();
    }

    function test_RecoverRevertsBeforeFinalize() public {
        vm.prank(owner);
        vm.expectRevert(TokenPresale.SaleNotFinalized.selector);
        presale.recoverUnsoldTokens();
    }

    function test_AnyoneCanFinalizeAfterDeadline() public {
        _openSale();
        _contribute(alice, 1 ether);
        _closeSale();

        vm.prank(carol);
        presale.finalize();
        assertTrue(presale.finalized());
    }

    function test_Ownable2StepOnPresale() public {
        vm.prank(owner);
        presale.transferOwnership(alice);
        assertEq(presale.owner(), owner);

        vm.prank(alice);
        presale.acceptOwnership();
        assertEq(presale.owner(), alice);
    }

    /*//////////////////////////////////////////////////////////////
                              REENTRANCY
    //////////////////////////////////////////////////////////////*/

    function test_RefundReentrancyIsBlocked() public {
        RefundReenterer attacker = new RefundReenterer(presale);
        vm.deal(address(attacker), 5 ether);

        _openSale();
        attacker.contribute{value: 1 ether}();
        _closeSale();
        presale.finalize();

        vm.expectRevert();
        attacker.attack();

        // A well-behaved refund still works for a normal buyer in a separate sale path:
        // the attacker remains unpaid because the reentrant call reverted the whole tx.
        assertEq(presale.contributions(address(attacker)), 1 ether);
        assertFalse(presale.hasRefunded(address(attacker)));
        assertEq(address(presale).balance, 1 ether);
    }

    function test_ClaimReentrancyIsBlocked() public {
        ReentrantToken evil = new ReentrantToken();
        TokenPresale evilSale = _deployPresale(IERC20(address(evil)), owner);
        ClaimReenterer attacker = new ClaimReenterer(evilSale);

        evil.mint(address(evilSale), evilSale.tokensRequiredForHardCap());
        evil.arm(evilSale);

        vm.deal(address(attacker), 20 ether);
        vm.deal(bob, 20 ether);

        _openSale();
        attacker.contribute{value: 5 ether}();
        vm.prank(bob);
        evilSale.contribute{value: 5 ether}();

        _closeSale();
        evilSale.finalize();

        vm.expectRevert();
        attacker.attack();

        assertFalse(evilSale.hasClaimed(address(attacker)));
        assertEq(evil.balanceOf(address(attacker)), 0);
    }

    function test_TokensForRoundsDown() public view {
        // 1 wei * 10_000e18 / 1e18 = 10_000 token wei
        assertEq(presale.tokensFor(1), 10_000);
        assertEq(presale.tokensFor(1 ether), 10_000 ether);
        assertEq(presale.tokensFor(0.5 ether), 5_000 ether);
    }
}
