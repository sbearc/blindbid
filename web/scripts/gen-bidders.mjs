import { generatePrivateKey, privateKeyToAccount } from "viem/accounts";
import { writeFileSync, existsSync } from "node:fs";
const path = new URL("../../.wallet/bidders.json", import.meta.url).pathname;
if (!existsSync(path)) {
  const bidders = [800, 650, 5000].map((amount) => {
    const pk = generatePrivateKey();
    return { amount, privateKey: pk, address: privateKeyToAccount(pk).address };
  });
  writeFileSync(path, JSON.stringify(bidders, null, 2), { mode: 0o600 });
}
const bidders = JSON.parse((await import("node:fs")).readFileSync(path, "utf8"));
console.log(bidders.map((b) => `${b.address} bid=${b.amount}`).join("\n"));
