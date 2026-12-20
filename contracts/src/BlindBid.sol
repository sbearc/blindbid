// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {FHE, ebool, euint32, externalEuint32} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaMultiChainConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

/// @title BlindBid — sealed-bid procurement with escrow settlement on Zama FHE
/// @notice Bids stay encrypted. The contract picks the lowest bid at or under
/// the budget cap using only FHE comparisons; losing bids are never revealed.
/// The tender budget is escrowed in native coin at creation. After finalize,
/// anyone can settle by presenting the KMS public-decryption proof: the
/// contract verifies it on-chain, pays the winner pro-rata to the winning
/// bid (winningBid / budgetCap of the escrow), and refunds the remainder to
/// the owner. If every bid was over cap, the full escrow returns to the owner.
/// @dev Amounts are uint32 units (e.g. whole USDT). Tie-break: earliest bid.
/// Zero bids and over-cap bids are masked out on ciphertext.
contract BlindBid is ZamaMultiChainConfig {
    uint256 public constant MAX_BIDDERS = 64;

    address public immutable owner;
    uint32 public immutable budgetCap;
    uint256 public immutable deadline;
    uint256 public immutable escrowAmount;

    address[] public bidders;
    mapping(address => euint32) private _bids;
    mapping(address => bool) public hasBid;

    bool public finalized;
    bool public settled;
    euint32 private _winningBid;
    euint32 private _winnerIndex;
    ebool private _hasWinner;

    event BidSubmitted(address indexed bidder, uint256 index);
    event Finalized(uint256 bidCount);
    event Settled(address indexed winner, uint256 payout, uint256 refund);

    error InvalidCap();
    error InvalidDuration();
    error BiddingClosed();
    error AlreadyBid();
    error TenderFull();
    error TooEarly();
    error AlreadyFinalized();
    error NoBids();
    error NotFinalized();
    error AlreadySettled();
    error TransferFailed();

    constructor(address owner_, uint32 budgetCap_, uint256 durationSeconds) payable {
        if (budgetCap_ == 0 || budgetCap_ == type(uint32).max) revert InvalidCap();
        if (durationSeconds == 0) revert InvalidDuration();
        owner = owner_;
        budgetCap = budgetCap_;
        deadline = block.timestamp + durationSeconds;
        escrowAmount = msg.value;
    }

    function bidCount() external view returns (uint256) {
        return bidders.length;
    }

    /// @notice Submit one sealed bid. Only the bidder can decrypt their own bid.
    function submitBid(externalEuint32 inputBid, bytes calldata inputProof) external {
        if (block.timestamp >= deadline || finalized) revert BiddingClosed();
        if (hasBid[msg.sender]) revert AlreadyBid();
        if (bidders.length >= MAX_BIDDERS) revert TenderFull();

        euint32 bid = FHE.fromExternal(inputBid, inputProof);
        _bids[msg.sender] = bid;
        hasBid[msg.sender] = true;
        bidders.push(msg.sender);

        FHE.allowThis(bid);
        FHE.allow(bid, msg.sender);
        emit BidSubmitted(msg.sender, bidders.length - 1);
    }

    /// @notice Permissionless finalize after the deadline. Winner selection
    /// happens entirely on ciphertexts: zero and over-cap bids are masked to
    /// uint32 max, then a running encrypted minimum + winner index are kept.
    function finalize() external {
        if (finalized) revert AlreadyFinalized();
        if (block.timestamp < deadline) revert TooEarly();
        if (bidders.length == 0) revert NoBids();

        euint32 cap = FHE.asEuint32(budgetCap);
        euint32 zero = FHE.asEuint32(0);
        euint32 disqualified = FHE.asEuint32(type(uint32).max);
        euint32 best = disqualified;
        euint32 bestIndex = FHE.asEuint32(0);

        for (uint256 i = 0; i < bidders.length; i++) {
            euint32 bid = _bids[bidders[i]];
            ebool valid = FHE.and(FHE.le(bid, cap), FHE.gt(bid, zero));
            euint32 effective = FHE.select(valid, bid, disqualified);
            ebool isBetter = FHE.lt(effective, best);
            best = FHE.select(isBetter, effective, best);
            bestIndex = FHE.select(isBetter, FHE.asEuint32(uint32(i)), bestIndex);
        }

        _hasWinner = FHE.makePubliclyDecryptable(FHE.lt(best, disqualified));
        _winningBid = FHE.makePubliclyDecryptable(best);
        _winnerIndex = FHE.makePubliclyDecryptable(bestIndex);
        FHE.allowThis(_hasWinner);
        FHE.allowThis(_winningBid);
        FHE.allowThis(_winnerIndex);
        finalized = true;
        emit Finalized(bidders.length);
    }

    /// @notice Settle the escrow with the KMS public-decryption proof.
    /// @param abiEncodedClearValues ABI-encoded (winningBid, winnerIndex,
    /// hasWinner) clear values, in handle order, from the Zama relayer.
    /// @param decryptionProof KMS signatures proving the decryption.
    function settle(bytes calldata abiEncodedClearValues, bytes calldata decryptionProof) external {
        if (!finalized) revert NotFinalized();
        if (settled) revert AlreadySettled();
        settled = true;

        bytes32[] memory handles = new bytes32[](3);
        handles[0] = euint32.unwrap(_winningBid);
        handles[1] = euint32.unwrap(_winnerIndex);
        handles[2] = ebool.unwrap(_hasWinner);
        FHE.checkSignatures(handles, abiEncodedClearValues, decryptionProof);

        (uint32 winningAmount, uint32 winnerIdx, bool hasWinner_) =
            abi.decode(abiEncodedClearValues, (uint32, uint32, bool));

        uint256 payout = 0;
        address winner = address(0);
        if (hasWinner_) {
            winner = bidders[winnerIdx];
            payout = (escrowAmount * winningAmount) / budgetCap;
        }
        uint256 refund = escrowAmount - payout;

        if (payout > 0) {
            (bool okWinner,) = winner.call{value: payout}("");
            if (!okWinner) revert TransferFailed();
        }
        if (refund > 0) {
            (bool okOwner,) = owner.call{value: refund}("");
            if (!okOwner) revert TransferFailed();
        }
        emit Settled(winner, payout, refund);
    }

    function winningBid() external view returns (euint32) {
        return _winningBid;
    }

    function winnerIndex() external view returns (euint32) {
        return _winnerIndex;
    }

    /// @notice Encrypted flag: false when no valid bid existed.
    function hasWinner() external view returns (ebool) {
        return _hasWinner;
    }

    /// @notice A bidder's own sealed bid handle (decryptable only by them).
    function myBid(address bidder) external view returns (euint32) {
        return _bids[bidder];
    }
}

/// @title BlindBidFactory — create escrowed sealed-bid tenders
contract BlindBidFactory {
    address[] public tenders;

    event TenderCreated(
        address indexed tender, address indexed owner, uint32 budgetCap, uint256 deadline, uint256 escrowAmount
    );

    /// @notice Create a tender, escrowing msg.value as its budget.
    function createTender(uint32 budgetCap, uint256 durationSeconds) external payable returns (address tender) {
        BlindBid created = new BlindBid{value: msg.value}(msg.sender, budgetCap, durationSeconds);
        tender = address(created);
        tenders.push(tender);
        emit TenderCreated(tender, msg.sender, budgetCap, created.deadline(), msg.value);
    }

    function tenderCount() external view returns (uint256) {
        return tenders.length;
    }
}
