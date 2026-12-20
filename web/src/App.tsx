import { useCallback, useEffect, useMemo, useState } from "react";
import {
  createPublicClient,
  createWalletClient,
  custom,
  http,
  isAddress,
  type Address,
  type Hex,
} from "viem";
import { bscTestnet as viemBscTestnet } from "viem/chains";
import { ZamaSDK } from "@zama-fhe/sdk";
import { bscTestnet as zamaBscTestnet } from "@zama-fhe/sdk/chains";
import { createConfig } from "@zama-fhe/sdk/viem";
import { web } from "@zama-fhe/sdk/web";
import "./App.css";

const RPC = "https://data-seed-prebsc-1-s1.bnbchain.org:8545";
const ENV_ADDRESS = (import.meta.env.VITE_BLINDBID_ADDRESS as string | undefined) ?? "";

const ABI = [
  { type: "function", name: "owner", stateMutability: "view", inputs: [], outputs: [{ type: "address" }] },
  { type: "function", name: "budgetCap", stateMutability: "view", inputs: [], outputs: [{ type: "uint32" }] },
  { type: "function", name: "deadline", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "bidCount", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "finalized", stateMutability: "view", inputs: [], outputs: [{ type: "bool" }] },
  { type: "function", name: "bidders", stateMutability: "view", inputs: [{ type: "uint256" }], outputs: [{ type: "address" }] },
  { type: "function", name: "winningBid", stateMutability: "view", inputs: [], outputs: [{ type: "bytes32" }] },
  { type: "function", name: "winnerIndex", stateMutability: "view", inputs: [], outputs: [{ type: "bytes32" }] },
  { type: "function", name: "hasWinner", stateMutability: "view", inputs: [], outputs: [{ type: "bytes32" }] },
  { type: "function", name: "myBid", stateMutability: "view", inputs: [{ type: "address" }], outputs: [{ type: "bytes32" }] },
  {
    type: "function",
    name: "submitBid",
    stateMutability: "nonpayable",
    inputs: [{ type: "bytes32" }, { type: "bytes" }],
    outputs: [],
  },
  { type: "function", name: "finalize", stateMutability: "nonpayable", inputs: [], outputs: [] },
] as const;

type Tender = {
  owner: Address;
  budgetCap: number;
  deadline: bigint;
  bidCount: bigint;
  finalized: boolean;
};

declare global {
  interface Window {
    ethereum?: {
      request: (args: { method: string; params?: unknown }) => Promise<unknown>;
    };
  }
}

const short = (a: string) => `${a.slice(0, 6)}…${a.slice(-4)}`;

export default function App() {
  const [contractInput, setContractInput] = useState(ENV_ADDRESS);
  const [account, setAccount] = useState<Address | null>(null);
  const [tender, setTender] = useState<Tender | null>(null);
  const [bidAmount, setBidAmount] = useState("");
  const [status, setStatus] = useState<string>("");
  const [busy, setBusy] = useState(false);
  const [result, setResult] = useState<string>("");
  const [myBidClear, setMyBidClear] = useState<string>("");

  const contract = useMemo<Address | null>(
    () => (isAddress(contractInput) ? (contractInput as Address) : null),
    [contractInput],
  );

  const publicClient = useMemo(
    () => createPublicClient({ chain: viemBscTestnet, transport: http(RPC) }),
    [],
  );

  const refresh = useCallback(async () => {
    if (!contract) return;
    try {
      const [owner, budgetCap, deadline, bidCount, finalized] = await Promise.all([
        publicClient.readContract({ address: contract, abi: ABI, functionName: "owner" }),
        publicClient.readContract({ address: contract, abi: ABI, functionName: "budgetCap" }),
        publicClient.readContract({ address: contract, abi: ABI, functionName: "deadline" }),
        publicClient.readContract({ address: contract, abi: ABI, functionName: "bidCount" }),
        publicClient.readContract({ address: contract, abi: ABI, functionName: "finalized" }),
      ]);
      setTender({ owner, budgetCap, deadline, bidCount, finalized });
      setStatus("");
    } catch {
      setTender(null);
      setStatus("Contract not readable on BSC testnet. Check the address, or deploy first.");
    }
  }, [contract, publicClient]);

  useEffect(() => {
    void refresh();
  }, [refresh]);

  async function connect() {
    if (!window.ethereum) {
      setStatus("No wallet found. Install MetaMask / Rabby, then refresh.");
      return;
    }
    try {
      const accounts = (await window.ethereum.request({
        method: "eth_requestAccounts",
      })) as string[];
      try {
        await window.ethereum.request({
          method: "wallet_switchEthereumChain",
          params: [{ chainId: "0x61" }],
        });
      } catch {
        await window.ethereum.request({
          method: "wallet_addEthereumChain",
          params: [
            {
              chainId: "0x61",
              chainName: "BNB Smart Chain Testnet",
              nativeCurrency: { name: "tBNB", symbol: "tBNB", decimals: 18 },
              rpcUrls: [RPC],
              blockExplorerUrls: ["https://testnet.bscscan.com"],
            },
          ],
        });
      }
      setAccount(accounts[0] as Address);
      setStatus("");
    } catch (e) {
      setStatus(`Connect failed: ${e instanceof Error ? e.message : String(e)}`);
    }
  }

  function walletAndSdk() {
    if (!window.ethereum || !account) throw new Error("Connect wallet dulu.");
    const walletClient = createWalletClient({
      account,
      chain: viemBscTestnet,
      transport: custom(window.ethereum as never),
    });
    const sdk = new ZamaSDK(
      createConfig({
        chains: [zamaBscTestnet],
        publicClient,
        walletClient,
        relayers: { [zamaBscTestnet.id]: web() },
      }),
    );
    return { walletClient, sdk };
  }

  async function submitBid() {
    if (!contract || !account) return;
    const amount = Number(bidAmount);
    if (!Number.isInteger(amount) || amount <= 0) {
      setStatus("Bid must be a positive whole number (USDT units).");
      return;
    }
    setBusy(true);
    try {
      const { walletClient, sdk } = walletAndSdk();
      setStatus("Encrypting your bid with Zama FHE in your browser…");
      const { encryptedValues, inputProof } = await sdk.encrypt({
        values: [{ value: BigInt(amount), type: "euint32" }],
        contractAddress: contract,
        userAddress: account,
      });
      setStatus("Submitting sealed bid to BSC testnet…");
      const hash = await walletClient.writeContract({
        address: contract,
        abi: ABI,
        functionName: "submitBid",
        args: [encryptedValues[0] as Hex, inputProof],
      });
      await publicClient.waitForTransactionReceipt({ hash });
      setStatus(`Sealed bid submitted. Tx ${short(hash)} — your amount is visible to no one.`);
      setBidAmount("");
      await refresh();
    } catch (e) {
      setStatus(`Failed: ${e instanceof Error ? e.message : String(e)}`);
    } finally {
      setBusy(false);
    }
  }

  async function finalize() {
    if (!contract || !account) return;
    setBusy(true);
    try {
      const { walletClient } = walletAndSdk();
      setStatus("Finalizing: the contract selects the winner over ciphertext…");
      const hash = await walletClient.writeContract({
        address: contract,
        abi: ABI,
        functionName: "finalize",
      });
      await publicClient.waitForTransactionReceipt({ hash });
      setStatus("Finalized. Click Reveal Winner to open the result publicly.");
      await refresh();
    } catch (e) {
      setStatus(`Failed: ${e instanceof Error ? e.message : String(e)}`);
    } finally {
      setBusy(false);
    }
  }

  async function reveal() {
    if (!contract || !account) return;
    setBusy(true);
    try {
      const { sdk } = walletAndSdk();
      const [winningBid, winnerIndex, hasWinner] = await Promise.all([
        publicClient.readContract({ address: contract, abi: ABI, functionName: "winningBid" }),
        publicClient.readContract({ address: contract, abi: ABI, functionName: "winnerIndex" }),
        publicClient.readContract({ address: contract, abi: ABI, functionName: "hasWinner" }),
      ]);
      setStatus("Public decryption via Zama relayer…");
      const { clearValues } = await sdk.decryption.decryptPublicValues([
        winningBid as Hex,
        winnerIndex as Hex,
        hasWinner as Hex,
      ]);
      const has = clearValues[hasWinner as Hex];
      if (!has) {
        setResult("No winner — every bid was over the budget cap. Losing bids stay secret.");
      } else {
        const idx = clearValues[winnerIndex as Hex] as bigint;
        const amount = clearValues[winningBid as Hex] as bigint;
        const winner = await publicClient.readContract({
          address: contract,
          abi: ABI,
          functionName: "bidders",
          args: [idx],
        });
        setResult(`Winner: ${winner} with a bid of ${amount.toString()} USDT. No other bid was ever opened.`);
      }
      setStatus("");
    } catch (e) {
      setStatus(`Reveal failed: ${e instanceof Error ? e.message : String(e)}`);
    } finally {
      setBusy(false);
    }
  }

  async function decryptMine() {
    if (!contract || !account) return;
    setBusy(true);
    try {
      const { sdk } = walletAndSdk();
      const handle = await publicClient.readContract({
        address: contract,
        abi: ABI,
        functionName: "myBid",
        args: [account],
      });
      await sdk.permits.grantPermit([contract]);
      const values = await sdk.decryption.decryptValues([
        { encryptedValue: handle as Hex, contractAddress: contract },
      ]);
      setMyBidClear(`Your bid: ${String(values[handle as Hex])} USDT (only you can see this)`);
    } catch (e) {
      setStatus(`Decrypt failed: ${e instanceof Error ? e.message : String(e)}`);
    } finally {
      setBusy(false);
    }
  }

  const deadlineText = tender
    ? new Date(Number(tender.deadline) * 1000).toLocaleString("en-US")
    : "—";
  const isOwner = account && tender && account.toLowerCase() === tender.owner.toLowerCase();

  return (
    <main className="wrap">
      <header>
        <svg className="seal-mark" viewBox="0 0 120 120" role="img" aria-label="BlindBid seal — seen by no one">
          <circle cx="60" cy="60" r="54" fill="#e8a33d" />
          <circle cx="60" cy="60" r="44" fill="none" stroke="#101014" strokeWidth="2" strokeDasharray="3 5" />
          <path d="M32 60c8-13 18-19 28-19s20 6 28 19c-8 13-18 19-28 19s-20-6-28-19Z" fill="none" stroke="#101014" strokeWidth="4" />
          <circle cx="60" cy="60" r="8" fill="#101014" />
          <line x1="34" y1="86" x2="86" y2="34" stroke="#101014" strokeWidth="6" strokeLinecap="round" />
        </svg>
        <div className="badge">BNB Chain Privacy Hackathon · Zama Track · BSC Testnet</div>
        <h1><span className="blind">Blind</span>Bid</h1>
        <p className="tagline">
          Sealed-bid procurement for DAOs and teams. Bids are FHE-encrypted and the winner is
          selected on ciphertext — <strong>losing bids are never opened, by anyone.</strong>
        </p>
        <button className="primary" onClick={connect} disabled={busy}>
          {account ? `Connected ${short(account)}` : "Connect Wallet"}
        </button>
      </header>

      <div className="proof" aria-label="On-chain proof">
        <span>proof contract <b>0x7dfd…f4F</b></span>
        <span>bids <span className="redacted">800</span> <b className="amber">650 winner</b> <span className="redacted">5000</span></span>
        <span>finalize tx <b>0x31de…0ab</b></span>
        <span>losing bids <b>never opened</b></span>
      </div>

      <section className="card">
        <h2><span className="step">01</span>Tender</h2>
        <label>
          BlindBid contract address (BSC testnet)
          <input
            value={contractInput}
            onChange={(e) => setContractInput(e.target.value.trim())}
            placeholder="0x… (after deploy)"
            spellCheck={false}
          />
        </label>
        {tender ? (
          <div className="grid">
            <div><span>Budget cap</span><strong>{tender.budgetCap} USDT</strong></div>
            <div><span>Deadline</span><strong>{deadlineText}</strong></div>
            <div><span>Sealed bids</span><strong>{tender.bidCount.toString()}</strong></div>
            <div><span>Status</span><strong>{tender.finalized ? "Finalized" : "Open"}</strong></div>
            <div><span>Owner</span><strong>{short(tender.owner)}</strong></div>
          </div>
        ) : (
          <p className="muted">
            No contract connected yet. Deploy BlindBid to BSC testnet and paste its address
            above — or set <code>VITE_BLINDBID_ADDRESS</code>.
          </p>
        )}
        <button onClick={refresh} disabled={busy || !contract}>Refresh</button>
      </section>

      <section className="card">
        <h2><span className="step">02</span>Submit Sealed Bid</h2>
        <p className="muted">
          Your amount is encrypted in your browser with Zama FHE. Only ciphertext + proof
          go on-chain. One bid per address; bids over the budget cap are disqualified
          without ever being revealed.
        </p>
        <div className="row">
          <input
            type="number"
            min="1"
            value={bidAmount}
            onChange={(e) => setBidAmount(e.target.value)}
            placeholder="Bid (USDT)"
          />
          <button className="primary" onClick={submitBid} disabled={busy || !contract || !account}>
            Encrypt &amp; Submit
          </button>
        </div>
        <button onClick={decryptMine} disabled={busy || !contract || !account}>
          Decrypt my bid
        </button>
        {myBidClear && <p className="ok">{myBidClear}</p>}
      </section>

      <section className="card">
        <h2><span className="step">03</span>Finalize &amp; Reveal</h2>
        <p className="muted">
          After the deadline, the owner finalizes. The contract computes the lowest valid
          bid entirely over encrypted data. Only the winning amount and the winner are
          opened publicly.
        </p>
        <div className="row">
          <button onClick={finalize} disabled={busy || !contract || !account || !isOwner}>
            Finalize (owner)
          </button>
          <button className="primary" onClick={reveal} disabled={busy || !contract || !account}>
            Reveal Winner
          </button>
        </div>
        {result && <p className="result">{result}</p>}
      </section>

      {status && <p className="status">{status}</p>}

      <footer>
        <h3>What stays secret, what is public</h3>
        <ul>
          <li><strong>Secret:</strong> every bid amount; losing bids forever.</li>
          <li><strong>Public:</strong> bidder addresses, bid count, budget cap, deadline, final result.</li>
          <li><strong>Leaks by design:</strong> transaction timing and participation — never amounts.</li>
        </ul>
      </footer>
    </main>
  );
}
