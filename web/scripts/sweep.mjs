import { createPublicClient, createWalletClient, http } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { bscTestnet } from "viem/chains";
import { readFileSync } from "node:fs";
const RPC="https://data-seed-prebsc-1-s1.bnbchain.org:8545", TO="0x8B55cA104aA7AD8A33ab9A7E9ce5377c6e26F104";
const pc=createPublicClient({chain:bscTestnet,transport:http(RPC)});
const bidders=JSON.parse(readFileSync(new URL("../../.wallet/bidders.json",import.meta.url).pathname,"utf8"));
for(const b of bidders){
  const account=privateKeyToAccount(b.privateKey);
  const bal=await pc.getBalance({address:account.address});
  const value=bal-21000n*100000000n;
  if(value<=0n){console.log(account.address,"skip",bal.toString());continue;}
  const wc=createWalletClient({account,chain:bscTestnet,transport:http(RPC)});
  const hash=await wc.sendTransaction({to:TO,value,gasPrice:100000000n});
  await pc.waitForTransactionReceipt({hash});
  console.log(account.address,"swept",value.toString(),hash);
}
console.log("deployer", (await pc.getBalance({address:TO})).toString());
