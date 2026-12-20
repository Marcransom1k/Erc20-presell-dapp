// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {LaunchToken} from "../src/LaunchToken.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";

contract LaunchTokenTest is Test {
    LaunchToken internal token;

    address internal owner = makeAddr("owner");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    uint256 internal constant CAP = 1_000_000 ether;

    function setUp() public {
        token = new LaunchToken("Aperture", "APTR", CAP, owner);
    }

    function test_MetadataAndCap() public view {
        assertEq(token.name(), "Aperture");
        assertEq(token.symbol(), "APTR");
        assertEq(token.decimals(), 18);
        assertEq(token.cap(), CAP);
        assertEq(token.totalSupply(), 0);
        assertEq(token.owner(), owner);
    }

    function test_MintIncreasesSupply() public {
        vm.prank(owner);
        token.mint(alice, 100 ether);

        assertEq(token.balanceOf(alice), 100 ether);
        assertEq(token.totalSupply(), 100 ether);
    }

    function test_MintRevertsForNonOwner() public {
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        token.mint(alice, 1 ether);
    }

    function test_MintRevertsOnZeroAddress() public {
        vm.prank(owner);
        vm.expectRevert(LaunchToken.ZeroAddress.selector);
        token.mint(address(0), 1 ether);
    }

    function test_MintRevertsOnZeroAmount() public {
        vm.prank(owner);
        vm.expectRevert(LaunchToken.ZeroAmount.selector);
        token.mint(alice, 0);
    }

    function test_MintRevertsWhenCapExceeded() public {
        vm.startPrank(owner);
        token.mint(alice, CAP);
        vm.expectRevert();
        token.mint(alice, 1);
        vm.stopPrank();
    }

    function test_BurnReducesSupply() public {
        vm.prank(owner);
        token.mint(alice, 50 ether);

        vm.prank(alice);
        token.burn(20 ether);

        assertEq(token.balanceOf(alice), 30 ether);
        assertEq(token.totalSupply(), 30 ether);
    }

    function test_BurnFromRequiresAllowance() public {
        vm.prank(owner);
        token.mint(alice, 50 ether);

        vm.prank(alice);
        token.approve(bob, 10 ether);

        vm.prank(bob);
        token.burnFrom(alice, 10 ether);

        assertEq(token.balanceOf(alice), 40 ether);
        assertEq(token.allowance(alice, bob), 0);
    }

    function test_TransferMovesBalance() public {
        vm.prank(owner);
        token.mint(alice, 10 ether);

        vm.prank(alice);
        token.transfer(bob, 4 ether);

        assertEq(token.balanceOf(alice), 6 ether);
        assertEq(token.balanceOf(bob), 4 ether);
    }

    function test_Ownable2StepTransfer() public {
        vm.prank(owner);
        token.transferOwnership(alice);
        assertEq(token.owner(), owner);
        assertEq(token.pendingOwner(), alice);

        vm.prank(alice);
        token.acceptOwnership();
        assertEq(token.owner(), alice);
        assertEq(token.pendingOwner(), address(0));
    }

    function test_PendingOwnerMustAccept() public {
        vm.prank(owner);
        token.transferOwnership(alice);

        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, bob));
        token.acceptOwnership();
    }

    function test_ConstructorRejectsZeroOwner() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableInvalidOwner.selector, address(0)));
        new LaunchToken("Aperture", "APTR", CAP, address(0));
    }

    function test_ConstructorRejectsZeroCap() public {
        vm.expectRevert();
        new LaunchToken("Aperture", "APTR", 0, owner);
    }

    function testFuzz_MintWithinCap(uint256 amount) public {
        amount = bound(amount, 1, CAP);
        vm.prank(owner);
        token.mint(alice, amount);
        assertEq(token.totalSupply(), amount);
        assertLe(token.totalSupply(), token.cap());
    }

    function testFuzz_MintAboveCapReverts(uint256 extra) public {
        extra = bound(extra, 1, type(uint128).max);
        vm.startPrank(owner);
        token.mint(alice, CAP);
        vm.expectRevert();
        token.mint(bob, extra);
        vm.stopPrank();
    }
}
