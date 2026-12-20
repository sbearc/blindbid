# BlindBid — Sealed-Bid Procurement on Encrypted Bids

**BNB Chain Privacy Hackathon · Zama track**

DAOs and companies run procurement tenders on-chain, but public bids destroy the auction: every competitor sees every price, so bidders anchor to the current lowest bid instead of bidding their true cost, and losing bids leak pricing strategy forever. BlindBid fixes this with Fully Homomorphic Encryption (Zama FHE on BSC testnet): bids are encrypted in the bidder's browser, the contract enforces the budget cap and selects the lowest bid **entirely on ciphertext**, and only the winning amount and winner are ever opened. Losing bids stay secret — permanently.

## How it works

1. **Tender** — The owner deploys `BlindBid` with a public budget cap and deadline.
2. **Sealed bid** — Each bidder encrypts their amount as an FHE `euint32` with `@zama-fhe/sdk` in the browser; only ciphertext + input proof go on-chain. One bid per address.
3. **Cap masking** — A bid above the budget cap is masked to `uint32` max via `FHE.select` + `FHE.le`, so an over-cap bid is disqualified without ever revealing it.
4. **Encrypted winner selection** — After the deadline, `finalize()` computes the running minimum and winner index on ciphertext (`FHE.lt` / `FHE.select`). Ties go to the earliest bid. An encrypted `hasWinner` flag covers the all-over-cap case.
5. **Reveal** — Only `winningBid`, `winnerIndex`, and `hasWinner` are made publicly decryptable. Losing bidders can decrypt only their own bid, via permit.

### What stays secret vs. what is public

| Secret forever | Public by design |
|---|---|
| Every losing bid amount | Budget cap, deadline, bidder addresses, bid count |
| Whether a losing bid was over-cap | Winning amount + winner (after finalize) |
| Bidder pricing strategy | Participation and timing |

## Proven on BSC testnet (chain 97)

Full cycle executed 2026-12-20 with three sealed bids — 800, 650, and 5000 against a cap of 1000:

- Contract: [`0x7dfd0ae77536522567475a465a95112c78C04f4F`](https://testnet.bscscan.com/address/0x7dfd0ae77536522567475a465a95112c78C04f4F)
- Deploy tx: `0x6d1b5507666e34b2829ec105bd82799bfebe10fc289272a1daf3c890f4721729`
- Sealed bids: `0x871def17…` (800), `0x6095d64d…` (650), `0xa0b65efb…` (5000, over-cap) — ~360–376k gas each
- Finalize tx: `0x31de122fe644695de671395e4e41aa4ec95d632b930d2bc65b476cbd9d3000ab` — 783,207 gas
- Public decryption via Zama relayer (4.1s): **winningBid = 650, winnerIndex = 1, hasWinner = true**. The 800 and 5000 bids were never opened.

Live demo tender (cap 1000, open for sealed bids): [`0xd91878A03fc885c5Bf4851a9088e663f6824fd2F`](https://testnet.bscscan.com/address/0xd91878A03fc885c5Bf4851a9088e663f6824fd2F)

## Repository layout

```
contracts/   Foundry project — BlindBid.sol, tests (8/8 PASS), deploy script
web/         Vite + React + TypeScript + viem + @zama-fhe/sdk frontend
             scripts/ — Node cycle scripts used for the on-chain proof
```

## Run it

Contracts (Foundry + soldeer, based on the official `zama-ai/fhevm-foundry-template`):

```bash
cd contracts
forge soldeer install
forge test
BUDGET_CAP=1000 DURATION_SECONDS=604800 forge script script/Deploy.s.sol \
  --rpc-url https://data-seed-prebsc-1-s1.bnbchain.org:8545 \
  --broadcast --gas-price 100000000 --account <your-keystore>
```

> BSC testnet note: forge's default gas-price estimate falls below the chain minimum (0.1 gwei tip); pass `--gas-price` explicitly.

Frontend:

```bash
cd web
npm install
cp .env.example .env   # set VITE_BLINDBID_ADDRESS to your deployed contract
npm run dev
```

Connect a wallet, switch to BSC testnet (the app prompts), submit a sealed bid, and — as owner after the deadline — finalize and reveal the winner. Any bidder can decrypt their own bid via permit.

## Design notes & limitations

- `finalize()` loops over bidders (O(n)); measured 783k gas for 3 bidders on BSC testnet. Production would cap participants per tender or batch finalization.
- Amounts are `euint32` units (e.g. whole USDT); sub-unit pricing needs a scaling convention.
- Participation and timing are public, as with any on-chain auction; only amounts are confidential.
- Mainnet path: same contract against Zama's BSC mainnet FHE config, plus escrow/settlement in cUSDT so the winning bid settles confidentially too.

## Built with

Zama FHE (`@zama-fhe/sdk` 3.9.2, `bscTestnet` preset) · Solidity 0.8.27 · Foundry · viem · React
