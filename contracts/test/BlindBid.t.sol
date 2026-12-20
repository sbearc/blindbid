// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {BlindBid, BlindBidFactory} from "../src/BlindBid.sol";
import {ebool, euint32, externalEuint32} from "encrypted-types/EncryptedTypes.sol";
import {Plaintexts} from "@fhevm/forge/LibPlaintexts.sol";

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
        vm.deal(owner.addr, 10 ether);
        vm.prank(owner.addr);
        blindBid = new BlindBid{value: 1 ether}(owner.addr, 1000, 1 days); // cap 1000, escrow 1 ether
        blindBidAddress = address(blindBid);
    }

    function _bid(Account memory who, uint32 amount) internal {
        (externalEuint32 enc, bytes memory proof) = encryptUint32(amount, blindBidAddress, who.addr);
        vm.prank(who.addr);
        blindBid.submitBid(enc, proof);
    }

    function _settle(BlindBid bb) internal {
        bytes32[] memory handles = new bytes32[](3);
        handles[0] = euint32.unwrap(bb.winningBid());
        handles[1] = euint32.unwrap(bb.winnerIndex());
        handles[2] = ebool.unwrap(bb.hasWinner());
        (Plaintexts memory clear, bytes memory proof) = decryptPublicWithSignatures(handles);
        bb.settle(clear.abiEncoded(), proof);
    }

    function test_lowestBidUnderCapWins_losingBidsStaySealed() public {
        _bid(alice, 800);
        _bid(bob, 650);
        _bid(carol, 5000); // over cap -> disqualified

        vm.warp(block.timestamp + 1 days + 1);
        blindBid.finalize(); // permissionless

        assertEq(decryptPublic(blindBid.winningBid()), 650);
        assertEq(decryptPublic(blindBid.winnerIndex()), 1);
        assertEq(decryptPublic(blindBid.hasWinner()), true);
        assertEq(blindBid.bidders(1), bob.addr);
    }

    function test_escrowSettlesWinnerProRataAndRefundsOwner() public {
        _bid(alice, 800);
        _bid(bob, 650);
        _bid(carol, 5000);
        vm.warp(block.timestamp + 1 days + 1);
        blindBid.finalize();

        uint256 bobBefore = bob.addr.balance;
        uint256 ownerBefore = owner.addr.balance;
        _settle(blindBid);

        assertEq(bob.addr.balance - bobBefore, 0.65 ether); // 650/1000 of escrow
        assertEq(owner.addr.balance - ownerBefore, 0.35 ether);
        assertEq(blindBidAddress.balance, 0);
        assertTrue(blindBid.settled());

        vm.expectRevert(BlindBid.AlreadySettled.selector);
        blindBid.settle("", "");
    }

    function test_bidderCanDecryptOwnBidOnly() public {
        _bid(alice, 777);
        uint32 own = decrypt(blindBid.myBid(alice.addr), blindBidAddress, alice.key);
        assertEq(own, 777);
    }

    function test_tieBreakEarliestWins_zeroBidDisqualified() public {
        _bid(alice, 0); // zero bid must not win
        _bid(bob, 500);
        _bid(carol, 500);
        vm.warp(block.timestamp + 1 days + 1);
        blindBid.finalize();
        assertEq(decryptPublic(blindBid.winnerIndex()), 1);
        assertEq(decryptPublic(blindBid.winningBid()), 500);
    }

    function test_rejectsDoubleBidAndEarlyFinalize() public {
        _bid(alice, 100);
        (externalEuint32 enc, bytes memory proof) = encryptUint32(90, blindBidAddress, alice.addr);
        vm.prank(alice.addr);
        vm.expectRevert(BlindBid.AlreadyBid.selector);
        blindBid.submitBid(enc, proof);

        vm.expectRevert(BlindBid.TooEarly.selector);
        blindBid.finalize();
    }

    function test_constructorBounds() public {
        vm.expectRevert(BlindBid.InvalidCap.selector);
        new BlindBid(owner.addr, 0, 1 days);
        vm.expectRevert(BlindBid.InvalidCap.selector);
        new BlindBid(owner.addr, type(uint32).max, 1 days);
        vm.expectRevert(BlindBid.InvalidDuration.selector);
        new BlindBid(owner.addr, 100, 0);
    }

    function test_factoryCreatesEscrowedTender() public {
        BlindBidFactory factory = new BlindBidFactory();
        vm.prank(owner.addr);
        address tender = factory.createTender{value: 0.5 ether}(2000, 2 days);
        assertEq(factory.tenderCount(), 1);
        assertEq(factory.tenders(0), tender);
        BlindBid bb = BlindBid(tender);
        assertEq(bb.owner(), owner.addr);
        assertEq(bb.budgetCap(), 2000);
        assertEq(bb.escrowAmount(), 0.5 ether);
        assertEq(tender.balance, 0.5 ether);
    }
}

contract BlindBidNoWinnerTest is TestFhevm {
    function test_allBidsOverCapMeansNoWinner_fullRefund() public {
        Account memory owner = makeAccount("owner2");
        Account memory alice = makeAccount("alice2");
        vm.deal(owner.addr, 10 ether);
        vm.prank(owner.addr);
        BlindBid bb = new BlindBid{value: 1 ether}(owner.addr, 100, 1 days);
        (externalEuint32 enc, bytes memory proof) = encryptUint32(500, address(bb), alice.addr);
        vm.prank(alice.addr);
        bb.submitBid(enc, proof);
        vm.warp(block.timestamp + 1 days + 1);
        bb.finalize();
        assertEq(decryptPublic(bb.hasWinner()), false);

        bytes32[] memory handles = new bytes32[](3);
        handles[0] = euint32.unwrap(bb.winningBid());
        handles[1] = euint32.unwrap(bb.winnerIndex());
        handles[2] = ebool.unwrap(bb.hasWinner());
        (Plaintexts memory clear, bytes memory proof2) = decryptPublicWithSignatures(handles);
        uint256 ownerBefore = owner.addr.balance;
        bb.settle(clear.abiEncoded(), proof2);
        assertEq(owner.addr.balance - ownerBefore, 1 ether);
        assertEq(address(bb).balance, 0);
    }
}
