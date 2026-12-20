// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {FHE, ebool, euint32, externalEuint32} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaMultiChainConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

/// @title BlindBid — sealed-bid procurement on Zama FHE
/// @notice Bids stay encrypted. The contract picks the lowest bid at or under
/// the budget cap using only FHE comparisons; losing bids are never revealed.
/// Only the winning amount and winner index become publicly decryptable.
/// @dev Prototype for BNB Chain Privacy Hackathon (Zama track). Amounts are
/// uint32 units (e.g. whole USDT). Tie-break: earliest bid wins (strict lt).
contract BlindBid is ZamaMultiChainConfig {
    address public immutable owner;
    uint32 public immutable budgetCap;
    uint256 public immutable deadline;

    address[] public bidders;
    mapping(address => euint32) private _bids;
    mapping(address => bool) public hasBid;

    bool public finalized;
    euint32 private _winningBid;
    euint32 private _winnerIndex;
    ebool private _hasWinner;

    event BidSubmitted(address indexed bidder, uint256 index);
    event Finalized(uint256 bidCount);

    error NotOwner();
    error BiddingClosed();
    error AlreadyBid();
    error TooEarly();
    error AlreadyFinalized();
    error NoBids();

    constructor(uint32 budgetCap_, uint256 durationSeconds) {
        owner = msg.sender;
        budgetCap = budgetCap_;
        deadline = block.timestamp + durationSeconds;
    }

    function bidCount() external view returns (uint256) {
        return bidders.length;
    }

    /// @notice Submit one sealed bid. Only the bidder can decrypt their own bid.
    function submitBid(externalEuint32 inputBid, bytes calldata inputProof) external {
        if (block.timestamp >= deadline || finalized) revert BiddingClosed();
        if (hasBid[msg.sender]) revert AlreadyBid();

        euint32 bid = FHE.fromExternal(inputBid, inputProof);
        _bids[msg.sender] = bid;
        hasBid[msg.sender] = true;
        bidders.push(msg.sender);

        FHE.allowThis(bid);
        FHE.allow(bid, msg.sender);
        emit BidSubmitted(msg.sender, bidders.length - 1);
    }

    /// @notice Owner finalizes after the deadline. Winner selection happens
    /// entirely on ciphertexts: over-cap bids are masked to uint32 max, then
    /// a running encrypted minimum + encrypted winner index are maintained.
    function finalize() external {
        if (msg.sender != owner) revert NotOwner();
        if (finalized) revert AlreadyFinalized();
        if (block.timestamp < deadline) revert TooEarly();
        if (bidders.length == 0) revert NoBids();

        euint32 cap = FHE.asEuint32(budgetCap);
        euint32 disqualified = FHE.asEuint32(type(uint32).max);
        euint32 best = disqualified;
        euint32 bestIndex = FHE.asEuint32(0);

        for (uint256 i = 0; i < bidders.length; i++) {
            euint32 bid = _bids[bidders[i]];
            ebool withinCap = FHE.le(bid, cap);
            euint32 effective = FHE.select(withinCap, bid, disqualified);
            ebool isBetter = FHE.lt(effective, best);
            best = FHE.select(isBetter, effective, best);
            bestIndex = FHE.select(isBetter, FHE.asEuint32(uint32(i)), bestIndex);
        }

        _hasWinner = FHE.makePubliclyDecryptable(FHE.lt(best, disqualified));
        FHE.allowThis(_hasWinner);
        FHE.allow(_hasWinner, owner);
        _winningBid = FHE.makePubliclyDecryptable(best);
        _winnerIndex = FHE.makePubliclyDecryptable(bestIndex);
        FHE.allowThis(_winningBid);
        FHE.allowThis(_winnerIndex);
        FHE.allow(_winningBid, owner);
        FHE.allow(_winnerIndex, owner);
        finalized = true;
        emit Finalized(bidders.length);
    }

    function winningBid() external view returns (euint32) {
        return _winningBid;
    }

    function winnerIndex() external view returns (euint32) {
        return _winnerIndex;
    }

    /// @notice Encrypted flag: false when every bid exceeded the budget cap.
    function hasWinner() external view returns (ebool) {
        return _hasWinner;
    }

    /// @notice A bidder's own sealed bid handle (decryptable only by them).
    function myBid(address bidder) external view returns (euint32) {
        return _bids[bidder];
    }
}
