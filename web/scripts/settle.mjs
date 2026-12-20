import { createPublicClient, createWalletClient, http, formatEther } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { bscTestnet as viemChain } from "viem/chains";
import { ZamaSDK } from "@zama-fhe/sdk";
import { bscTestnet as zamaChain } from "@zama-fhe/sdk/chains";
import { createConfig } from "@zama-fhe/sdk/viem";
import { node } from "@zama-fhe/sdk/node";
import { readFileSync } from "node:fs";
const RPC = "https://data-seed-prebsc-1-s1.bnbchain.org:8545", CONTRACT = process.env.CONTRACT;
const ABI = [
  ...["winningBid", "winnerIndex", "hasWinner"].map(n => ({ type: "function", name: n, stateMutability: "view", inputs: [], outputs: [{ type: "bytes32" }] })),
  { type: "function", name: "bidders", stateMutability: "view", inputs: [{ type: "uint256" }], outputs: [{ type: "address" }] },
  { type: "function", name: "owner", stateMutability: "view", inputs: [], outputs: [{ type: "address" }] },
  { type: "function", name: "settled", stateMutability: "view", inputs: [], outputs: [{ type: "bool" }] },
  { type: "function", name: "settle", stateMutability: "nonpayable", inputs: [{ type: "bytes" }, { type: "bytes" }], outputs: [] },
];
const bidders = JSON.parse(readFileSync(new URL("../../.wallet/bidders.json", import.meta.url).pathname, "utf8"));
const account = privateKeyToAccount(bidders[0].privateKey); // settler: anyone
const publicClient = createPublicClient({ chain: viemChain, transport: http(RPC) });
const walletClient = createWalletClient({ account, chain: viemChain, transport: http(RPC) });
const sdk = new ZamaSDK(createConfig({ chains: [zamaChain], publicClient, walletClient, relayers: { [zamaChain.id]: node() } }));
const [wb, wi, hw, owner] = await Promise.all(["winningBid", "winnerIndex", "hasWinner", "owner"].map(f =>
  publicClient.readContract({ address: CONTRACT, abi: ABI, functionName: f })));
const { clearValues, abiEncodedClearValues, decryptionProof } =
  await sdk.decryption.decryptPublicValues([wb, wi, hw]);
console.log("clearValues", JSON.stringify(clearValues, (k, v) => typeof v === "bigint" ? v.toString() : v));
const winner = clearValues[hw]
  ? await publicClient.readContract({ address: CONTRACT, abi: ABI, functionName: "bidders", args: [clearValues[wi]] })
  : null;
const bal = async a => formatEther(await publicClient.getBalance({ address: a }));
console.log("before winner", winner, winner && await bal(winner), "owner", owner, await bal(owner), "contract", await bal(CONTRACT));
const hash = await walletClient.writeContract({
  address: CONTRACT, abi: ABI, functionName: "settle",
  args: [abiEncodedClearValues, decryptionProof], gasPrice: 100000000n, gas: 600000n,
});
const receipt = await publicClient.waitForTransactionReceipt({ hash });
console.log(`settle tx=${hash} status=${receipt.status} gasUsed=${receipt.gasUsed}`);
console.log("after winner", winner && await bal(winner), "owner", await bal(owner), "contract", await bal(CONTRACT),
  "settled", await publicClient.readContract({ address: CONTRACT, abi: ABI, functionName: "settled" }));
process.exit(0);
