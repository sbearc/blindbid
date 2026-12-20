import { createPublicClient, createWalletClient, http } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { bscTestnet as viemChain } from "viem/chains";
import { ZamaSDK } from "@zama-fhe/sdk";
import { bscTestnet as zamaChain } from "@zama-fhe/sdk/chains";
import { createConfig } from "@zama-fhe/sdk/viem";
import { node } from "@zama-fhe/sdk/node";
import { readFileSync } from "node:fs";

const RPC = "https://data-seed-prebsc-1-s1.bnbchain.org:8545";
const CONTRACT = process.env.CONTRACT;
const ABI = [{ type:"function", name:"submitBid", stateMutability:"nonpayable", inputs:[{type:"bytes32"},{type:"bytes"}], outputs:[] }];
const bidders = JSON.parse(readFileSync(new URL("../../.wallet/bidders.json", import.meta.url).pathname, "utf8"));
const publicClient = createPublicClient({ chain: viemChain, transport: http(RPC) });

for (const b of bidders) {
  const account = privateKeyToAccount(b.privateKey);
  const walletClient = createWalletClient({ account, chain: viemChain, transport: http(RPC) });
  const sdk = new ZamaSDK(createConfig({ chains:[zamaChain], publicClient, walletClient, relayers:{ [zamaChain.id]: node() } }));
  const t0 = Date.now();
  const { encryptedValues, inputProof } = await sdk.encrypt({ values:[{ value: BigInt(b.amount), type:"euint32" }], contractAddress: CONTRACT, userAddress: account.address });
  const hash = await walletClient.writeContract({ address: CONTRACT, abi: ABI, functionName:"submitBid", args:[encryptedValues[0], inputProof], gasPrice: 100000000n });
  const receipt = await publicClient.waitForTransactionReceipt({ hash });
  console.log(`bidder=${account.address} amount=${b.amount} tx=${hash} status=${receipt.status} gasUsed=${receipt.gasUsed} ms=${Date.now()-t0}`);
}
