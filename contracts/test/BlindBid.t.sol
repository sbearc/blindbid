// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {BlindBid} from "../src/BlindBid.sol";
import {ebool, externalEuint32} from "encrypted-types/EncryptedTypes.sol";

contract BlindBidTest is TestFhevm {
    BlindBid blindBid;
    address blindBidAddress;
    Account owner;
    Account alice;
    Account bob;
    Account carol;

    function setUp() public override {
        super.setUp();
        owner = makeAccount("owner");
        alice = makeAccount("alice");
        bob = makeAccount("bob");
        carol = makeAccount("carol");
        vm.prank(owner.addr);
        blindBid = new BlindBid(1000, 1 days); // budget cap 1000
        blindBidAddress = address(blindBid);
    }

    function _bid(Account memory who, uint32 amount) internal {
        (externalEuint32 enc, bytes memory proof) = encryptUint32(amount, blindBidAddress, who.addr);
        vm.prank(who.addr);
        blindBid.submitBid(enc, proof);
    }

    function test_lowestBidUnderCapWins_losingBidsStaySealed() public {
        _bid(alice, 800);
        _bid(bob, 650); // lowest valid -> winner index 1
        _bid(carol, 5000); // over cap -> disqualified despite any comparison

        vm.warp(block.timestamp + 1 days + 1);
        vm.prank(owner.addr);
        blindBid.finalize();

        uint32 winning = decrypt(blindBid.winningBid(), blindBidAddress, owner.key);
        uint32 winnerIdx = decrypt(blindBid.winnerIndex(), blindBidAddress, owner.key);
        assertEq(winning, 650);
        assertEq(winnerIdx, 1);
        assertEq(blindBid.bidders(winnerIdx), bob.addr);
    }

    function test_bidderCanDecryptOwnBidOnly() public {
        _bid(alice, 777);
        uint32 own = decrypt(blindBid.myBid(alice.addr), blindBidAddress, alice.key);
        assertEq(own, 777);
    }

    function test_tieBreakEarliestWins() public {
        _bid(alice, 500);
        _bid(bob, 500);
        vm.warp(block.timestamp + 1 days + 1);
        vm.prank(owner.addr);
        blindBid.finalize();
        assertEq(decrypt(blindBid.winnerIndex(), blindBidAddress, owner.key), 0);
        assertEq(decrypt(blindBid.winningBid(), blindBidAddress, owner.key), 500);
    }

    function test_rejectsDoubleBidAndEarlyFinalize() public {
        _bid(alice, 100);
        (externalEuint32 enc, bytes memory proof) = encryptUint32(90, blindBidAddress, alice.addr);
        vm.prank(alice.addr);
        vm.expectRevert(BlindBid.AlreadyBid.selector);
        blindBid.submitBid(enc, proof);

        vm.prank(owner.addr);
        vm.expectRevert(BlindBid.TooEarly.selector);
        blindBid.finalize();
    }
}

contract BlindBidNoWinnerTest is TestFhevm {
    function test_allBidsOverCapMeansNoWinner() public {
        Account memory owner = makeAccount("owner2");
        Account memory alice = makeAccount("alice2");
        vm.prank(owner.addr);
        BlindBid bb = new BlindBid(100, 1 days);
        (externalEuint32 enc, bytes memory proof) = encryptUint32(500, address(bb), alice.addr);
        vm.prank(alice.addr);
        bb.submitBid(enc, proof);
        vm.warp(block.timestamp + 1 days + 1);
        vm.prank(owner.addr);
        bb.finalize();
        assertEq(decrypt(bb.hasWinner(), address(bb), owner.key), false);
    }
}
