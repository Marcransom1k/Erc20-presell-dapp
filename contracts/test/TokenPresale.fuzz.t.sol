// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {LaunchToken} from "../src/LaunchToken.sol";
import {TokenPresale} from "../src/TokenPresale.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract TokenPresaleFuzzTest is Test {
    LaunchToken internal token;
    TokenPresale internal presale;

    address internal owner = makeAddr("owner");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    uint256 internal constant RATE = 10_000 ether;
    uint256 internal constant SOFT_CAP = 10 ether;
    uint256 internal constant HARD_CAP = 50 ether;
    uint256 internal constant MIN_CONTRIBUTION = 0.1 ether;
    uint256 internal constant MAX_CONTRIBUTION = 5 ether;

    uint256 internal startTime;
    uint256 internal endTime;

    function setUp() public {
        vm.warp(1_700_000_000);
        startTime = block.timestamp + 1 hours;
        endTime = startTime + 7 days;

        token = new LaunchToken("Aperture", "APTR", 1_000_000 ether, owner);
        presale = new TokenPresale(
            IERC20(address(token)),
            RATE,
            startTime,
            endTime,
            SOFT_CAP,
            HARD_CAP,
            MIN_CONTRIBUTION,
            MAX_CONTRIBUTION,
            owner
        );

        uint256 inventory = presale.tokensRequiredForHardCap();
        vm.prank(owner);
        token.mint(address(presale), inventory);

        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
        vm.warp(startTime);
    }

    function testFuzz_TokensForMatchesRate(uint256 weiAmount) public view {
        weiAmount = bound(weiAmount, 0, HARD_CAP);
        uint256 expected = (weiAmount * RATE) / 1 ether;
        assertEq(presale.tokensFor(weiAmount), expected);
    }

    function testFuzz_ContributeWithinWalletBounds(uint256 amount) public {
        amount = bound(amount, MIN_CONTRIBUTION, MAX_CONTRIBUTION);

        vm.prank(alice);
        presale.contribute{value: amount}();

        assertEq(presale.contributions(alice), amount);
        assertEq(presale.totalRaised(), amount);
        assertEq(presale.tokensSold(), presale.tokensFor(amount));
        assertLe(presale.totalRaised(), HARD_CAP);
        assertLe(presale.contributions(alice), MAX_CONTRIBUTION);
        assertEq(address(presale).balance, presale.totalRaised());
    }

    function testFuzz_ContributeRejectsAboveMax(uint256 amount) public {
        amount = bound(amount, MAX_CONTRIBUTION + 1, 20 ether);
        vm.deal(alice, amount);
        vm.prank(alice);
        vm.expectRevert(TokenPresale.AboveMaxContribution.selector);
        presale.contribute{value: amount}();
    }

    function testFuzz_ContributeRejectsBelowMin(uint256 amount) public {
        amount = bound(amount, 1, MIN_CONTRIBUTION - 1);
        vm.prank(alice);
        vm.expectRevert(TokenPresale.BelowMinContribution.selector);
        presale.contribute{value: amount}();
    }

    function testFuzz_SuccessfulClaimEqualsPurchaseMath(uint256 aliceAmt, uint256 bobAmt) public {
        aliceAmt = bound(aliceAmt, MIN_CONTRIBUTION, MAX_CONTRIBUTION);
        bobAmt = bound(bobAmt, MIN_CONTRIBUTION, MAX_CONTRIBUTION);
        // Keep the raise at or above the soft cap and within the hard cap.
        if (aliceAmt + bobAmt < SOFT_CAP) {
            bobAmt = SOFT_CAP - aliceAmt;
            if (bobAmt > MAX_CONTRIBUTION) {
                aliceAmt = MAX_CONTRIBUTION;
                bobAmt = SOFT_CAP - aliceAmt;
            }
        }
        vm.assume(aliceAmt + bobAmt <= HARD_CAP);
        vm.assume(bobAmt >= MIN_CONTRIBUTION && bobAmt <= MAX_CONTRIBUTION);

        vm.prank(alice);
        presale.contribute{value: aliceAmt}();
        vm.prank(bob);
        presale.contribute{value: bobAmt}();

        vm.warp(endTime + 1);
        presale.finalize();
        assertTrue(presale.saleSucceeded());

        vm.prank(alice);
        presale.claimTokens();
        vm.prank(bob);
        presale.claimTokens();

        assertEq(token.balanceOf(alice), presale.tokensFor(aliceAmt));
        assertEq(token.balanceOf(bob), presale.tokensFor(bobAmt));
        assertEq(presale.tokensClaimed(), presale.tokensSold());
        assertEq(token.balanceOf(address(presale)), presale.tokensRequiredForHardCap() - presale.tokensSold());
    }

    function testFuzz_FailedSaleRefundsExactContribution(uint256 amount) public {
        amount = bound(amount, MIN_CONTRIBUTION, MAX_CONTRIBUTION);
        vm.assume(amount < SOFT_CAP);

        vm.prank(alice);
        presale.contribute{value: amount}();

        vm.warp(endTime + 1);
        presale.finalize();
        assertFalse(presale.saleSucceeded());

        uint256 beforeBal = alice.balance;
        vm.prank(alice);
        presale.claimRefund();

        assertEq(alice.balance, beforeBal + amount);
        assertEq(address(presale).balance, 0);
        assertEq(token.balanceOf(alice), 0);
    }

    function testFuzz_TimeWindowBoundaries(uint256 timestamp) public {
        timestamp = bound(timestamp, 1, startTime + 30 days);

        vm.warp(timestamp);

        bool beforeStart = timestamp < startTime;
        bool afterEnd = timestamp > endTime;

        vm.prank(alice);
        if (beforeStart) {
            vm.expectRevert(TokenPresale.SaleNotStarted.selector);
            presale.contribute{value: 1 ether}();
        } else if (afterEnd) {
            vm.expectRevert(TokenPresale.SaleClosed.selector);
            presale.contribute{value: 1 ether}();
        } else {
            presale.contribute{value: 1 ether}();
            assertEq(presale.contributions(alice), 1 ether);
        }
    }

    function testFuzz_HardCapNeverExceeded(uint256 a, uint256 b, uint256 c) public {
        a = bound(a, MIN_CONTRIBUTION, MAX_CONTRIBUTION);
        b = bound(b, MIN_CONTRIBUTION, MAX_CONTRIBUTION);
        c = bound(c, MIN_CONTRIBUTION, MAX_CONTRIBUTION);

        address carol = makeAddr("carol");
        vm.deal(carol, 100 ether);

        vm.prank(alice);
        presale.contribute{value: a}();
        vm.prank(bob);
        presale.contribute{value: b}();
        vm.prank(carol);
        presale.contribute{value: c}();

        assertLe(presale.totalRaised(), HARD_CAP);
        assertEq(presale.totalRaised(), a + b + c);
        assertEq(presale.tokensSold(), presale.tokensFor(a) + presale.tokensFor(b) + presale.tokensFor(c));
    }

    function testFuzz_UnsoldRecoveryPreservesBuyerClaims(uint256 aliceAmt) public {
        aliceAmt = bound(aliceAmt, MIN_CONTRIBUTION, MAX_CONTRIBUTION);
        uint256 bobAmt = SOFT_CAP - aliceAmt;
        if (bobAmt < MIN_CONTRIBUTION) bobAmt = MIN_CONTRIBUTION;
        if (bobAmt > MAX_CONTRIBUTION) bobAmt = MAX_CONTRIBUTION;
        vm.assume(aliceAmt + bobAmt >= SOFT_CAP);

        vm.prank(alice);
        presale.contribute{value: aliceAmt}();
        vm.prank(bob);
        presale.contribute{value: bobAmt}();

        vm.warp(endTime + 1);
        presale.finalize();
        assertTrue(presale.saleSucceeded());

        uint256 reserved = presale.tokensSold();
        vm.prank(owner);
        presale.recoverUnsoldTokens();

        assertEq(token.balanceOf(address(presale)), reserved);

        vm.prank(alice);
        presale.claimTokens();
        vm.prank(bob);
        presale.claimTokens();
        assertEq(token.balanceOf(address(presale)), 0);
    }
}
