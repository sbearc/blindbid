# BlindBid — Sealed-Bid Procurement on Encrypted Bids

**BNB Chain Privacy Hackathon · Zama track**

DAOs and companies run procurement tenders on-chain, but public bids destroy the auction: every competitor sees every price, so bidders anchor to the current lowest bid instead of bidding their true cost, and losing bids leak pricing strategy forever. BlindBid fixes this with Fully Homomorphic Encryption (Zama FHE on BSC testnet): bids are encrypted in the bidder's browser, the contract enforces the budget cap and selects the lowest bid **entirely on ciphertext**, and only the winning amount and winner are ever opened. Losing bids stay secret — permanently.

## How it works

1. **Tender** — Anyone creates a tender through `BlindBidFactory` (or the website) with a public budget cap, deadline, and the budget escrowed in native coin.
2. **Sealed bid** — Each bidder encrypts their amount as an FHE `euint32` with `@zama-fhe/sdk` in the browser; only ciphertext + input proof go on-chain. One bid per address.
3. **Cap masking** — A bid above the budget cap (or a zero bid) is masked to `uint32` max via `FHE.select`, so it is disqualified without ever being revealed.
4. **Encrypted winner selection** — After the deadline, anyone can call `finalize()`; it computes the running minimum and winner index on ciphertext (`FHE.lt` / `FHE.select`). Ties go to the earliest bid. An encrypted `hasWinner` flag covers the no-valid-bid case.
5. **Reveal** — Only `winningBid`, `winnerIndex`, and `hasWinner` are made publicly decryptable. Losing bidders can decrypt only their own bid, via permit.
6. **Escrow settlement** — `settle()` takes the KMS public-decryption proof, verifies it on-chain with `FHE.checkSignatures`, pays the winner pro-rata to their bid (winningBid / budgetCap of the escrow), and refunds the remainder to the owner. No valid bid means a full refund. Settlement never trusts the frontend.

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

### v2: factory + escrow settlement (proven 2026-12-20)

- Factory: [`0xb35300df89d0cc893b62187750b19d76888f8d18`](https://testnet.bscscan.com/address/0xb35300df89d0cc893b62187750b19d76888f8d18)
- Live demo tender (cap 1000, escrow 0.0005 tBNB, open for sealed bids): [`0xAEB8072dA146e059701028d5141948907066B936`](https://testnet.bscscan.com/address/0xAEB8072dA146e059701028d5141948907066B936)
- Escrow cycle proof tender `0x3bB7c01376cB10a61B0647733196BCCf072E7D03` (escrow 0.0003 tBNB): 3 sealed bids 800/650/5000 → finalize `0x7364e956…` (815,589 gas) → reveal 650, winner index 1 → settle `0x933294876e0d7761ae0f4ac70f88d487ea5d89d342eca443321c4593fcf89eef` (400,690 gas): winner paid 0.000195 tBNB (650/1000 of escrow), owner refunded 0.000105, contract balance 0.

## Repository layout

```
contracts/   Foundry project — BlindBid.sol, tests (11/11 PASS, incl. escrow settlement), deploy script
web/         Vite + React + TypeScript + viem + @zama-fhe/sdk frontend
             scripts/ — Node cycle scripts used for the on-chain proof
```

## Run it

Contracts (Foundry + soldeer, based on the official `zama-ai/fhevm-foundry-template`):

```bash
cd contracts
forge soldeer install
forge test
BUDGET_CAP=1000 DURATION_SECONDS=2160000 ESCROW_WEI=20000000000000 forge script script/Deploy.s.sol \
  --rpc-url https://data-seed-prebsc-1-s1.bnbchain.org:8545 \
  --broadcast --gas-price 100000000 --account <your-keystore>
```

> BSC testnet note: forge's default gas-price estimate falls below the chain minimum (0.1 gwei tip); pass `--gas-price` explicitly.

Frontend:

```bash
cd web
npm install
cp .env.example .env   # set VITE_BLINDBID_ADDRESS + VITE_FACTORY_ADDRESS
npm run dev
```

Connect a wallet, switch to BSC testnet (the app prompts), submit a sealed bid, or create your own escrowed tender. After the deadline anyone can finalize, reveal, and settle the escrow. Any bidder can decrypt their own bid via permit.

## Design notes & limitations

- `finalize()` loops over bidders (O(n)), capped at 64 bidders per tender; measured 783k gas for 3 bidders on BSC testnet.
- Amounts are `euint32` units (e.g. whole USDT); sub-unit pricing needs a scaling convention.
- Participation and timing are public, as with any on-chain auction; only amounts are confidential.
- Escrow settles in native coin, pro-rata to the winning bid. Mainnet path: same contracts against Zama's BSC mainnet FHE config, with settlement in cUSDT (ERC-7984) so the payout itself stays confidential.

## Built with

Zama FHE (`@zama-fhe/sdk` 3.9.2, `bscTestnet` preset) · Solidity 0.8.27 · Foundry · viem · React
