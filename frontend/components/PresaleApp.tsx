"use client";

import { useCallback, useEffect, useMemo, useState } from "react";
import { parseEther } from "viem";
import {
  useConnect,
  useConnection,
  useConnectors,
  useDisconnect,
  useReadContracts,
  useSwitchChain,
  useWaitForTransactionReceipt,
  useWriteContract,
} from "wagmi";
import { baseSepolia, sepolia } from "wagmi/chains";
import { tokenPresaleAbi, PRESALE_ABI_SUMMARY } from "@/lib/abi";
import {
  CONFIGURED_CHAIN_ID,
  DEMO_WALLET,
  HARD_CAP,
  MAX_CONTRIBUTION,
  MIN_CONTRIBUTION,
  PRESALE_ADDRESS,
  SALE_RATE,
  SOFT_CAP,
  TOKEN_SYMBOL,
  contractsConfigured,
  derivePhase,
  formatEth,
  formatTokens,
  phaseLabel,
  shortenAddress,
  tokensFor,
  type SalePhase,
} from "@/lib/sale";

type DemoScenario = "active" | "succeeded" | "failed";

type DemoState = {
  scenario: DemoScenario;
  startTime: number;
  endTime: number;
  totalRaised: bigint;
  contribution: bigint;
  ethBalance: bigint;
  tokenBalance: bigint;
  claimed: boolean;
  refunded: boolean;
  paused: boolean;
};

const DEMO_START_RAISED = parseEther("6.4");

function createDemoState(scenario: DemoScenario, now: number): DemoState {
  if (scenario === "succeeded") {
    return {
      scenario,
      startTime: now - 3 * 24 * 3600,
      endTime: now - 3600,
      totalRaised: parseEther("18.75"),
      contribution: parseEther("1.25"),
      ethBalance: parseEther("11.25"),
      tokenBalance: 0n,
      claimed: false,
      refunded: false,
      paused: false,
    };
  }

  if (scenario === "failed") {
    return {
      scenario,
      startTime: now - 3 * 24 * 3600,
      endTime: now - 3600,
      totalRaised: parseEther("7.15"),
      contribution: parseEther("1.25"),
      ethBalance: parseEther("11.25"),
      tokenBalance: 0n,
      claimed: false,
      refunded: false,
      paused: false,
    };
  }

  return {
    scenario: "active",
    startTime: now - 3600,
    endTime: now + 2 * 24 * 3600 + 5 * 3600,
    totalRaised: DEMO_START_RAISED,
    contribution: 0n,
    ethBalance: parseEther("12.5"),
    tokenBalance: 0n,
    claimed: false,
    refunded: false,
    paused: false,
  };
}

function formatCountdown(totalSeconds: number): { label: string; parts: [string, string, string, string] } {
  if (totalSeconds <= 0) {
    return { label: "Closed", parts: ["00", "00", "00", "00"] };
  }
  const days = Math.floor(totalSeconds / 86400);
  const hours = Math.floor((totalSeconds % 86400) / 3600);
  const minutes = Math.floor((totalSeconds % 3600) / 60);
  const seconds = totalSeconds % 60;
  const pad = (n: number) => n.toString().padStart(2, "0");
  return { label: "Live", parts: [pad(days), pad(hours), pad(minutes), pad(seconds)] };
}

export function PresaleApp() {
  const connection = useConnection();
  const connectors = useConnectors();
  const { mutate: connect, isPending: isConnecting } = useConnect();
  const { mutate: disconnect } = useDisconnect();
  const { mutate: switchChain } = useSwitchChain();
  const { mutateAsync: writeContract, data: txHash, isPending: isWriting, error: writeError } = useWriteContract();
  const { isLoading: isConfirming, isSuccess: isConfirmed } = useWaitForTransactionReceipt({ hash: txHash });

  const liveReady = contractsConfigured();
  const [demoMode, setDemoMode] = useState(true);
  const [now, setNow] = useState(0);
  const [demo, setDemo] = useState<DemoState>(() => createDemoState("active", 0));
  const [amount, setAmount] = useState("0.25");
  const [status, setStatus] = useState<string | null>(null);
  const [showAbi, setShowAbi] = useState(false);
  const [ready, setReady] = useState(false);

  useEffect(() => {
    const stamp = Math.floor(Date.now() / 1000);
    setNow(stamp);
    setDemo(createDemoState("active", stamp));
    setReady(true);
    const id = window.setInterval(() => setNow(Math.floor(Date.now() / 1000)), 1000);
    return () => window.clearInterval(id);
  }, []);

  useEffect(() => {
    if (liveReady && connection.isConnected) {
      setDemoMode(false);
    }
  }, [liveReady, connection.isConnected]);

  const presaleAddress = (PRESALE_ADDRESS || "0x0000000000000000000000000000000000000000") as `0x${string}`;
  const liveEnabled = liveReady && !demoMode;

  const liveReads = useReadContracts({
    contracts: [
      { address: presaleAddress, abi: tokenPresaleAbi, functionName: "totalRaised" },
      { address: presaleAddress, abi: tokenPresaleAbi, functionName: "startTime" },
      { address: presaleAddress, abi: tokenPresaleAbi, functionName: "endTime" },
      { address: presaleAddress, abi: tokenPresaleAbi, functionName: "softCap" },
      { address: presaleAddress, abi: tokenPresaleAbi, functionName: "hardCap" },
      { address: presaleAddress, abi: tokenPresaleAbi, functionName: "minContribution" },
      { address: presaleAddress, abi: tokenPresaleAbi, functionName: "maxContribution" },
      { address: presaleAddress, abi: tokenPresaleAbi, functionName: "rate" },
      { address: presaleAddress, abi: tokenPresaleAbi, functionName: "finalized" },
      { address: presaleAddress, abi: tokenPresaleAbi, functionName: "saleSucceeded" },
      { address: presaleAddress, abi: tokenPresaleAbi, functionName: "paused" },
      {
        address: presaleAddress,
        abi: tokenPresaleAbi,
        functionName: "contributions",
        args: [connection.address ?? DEMO_WALLET],
      },
      {
        address: presaleAddress,
        abi: tokenPresaleAbi,
        functionName: "hasClaimed",
        args: [connection.address ?? DEMO_WALLET],
      },
      {
        address: presaleAddress,
        abi: tokenPresaleAbi,
        functionName: "hasRefunded",
        args: [connection.address ?? DEMO_WALLET],
      },
    ],
    query: { enabled: liveEnabled, refetchInterval: 8_000 },
  });

  useEffect(() => {
    if (isConfirmed) {
      setStatus("Transaction confirmed.");
      void liveReads.refetch();
    }
  }, [isConfirmed, liveReads]);

  const live = useMemo(() => {
    const data = liveReads.data;
    const read = <T,>(index: number, fallback: T): T => {
      const item = data?.[index];
      return item && item.status === "success" ? (item.result as T) : fallback;
    };
    return {
      totalRaised: read(0, 0n),
      startTime: Number(read(1, 0n)),
      endTime: Number(read(2, 0n)),
      softCap: read(3, SOFT_CAP),
      hardCap: read(4, HARD_CAP),
      minContribution: read(5, MIN_CONTRIBUTION),
      maxContribution: read(6, MAX_CONTRIBUTION),
      rate: read(7, SALE_RATE),
      finalized: read(8, false),
      saleSucceeded: read(9, false),
      paused: read(10, false),
      contribution: read(11, 0n),
      claimed: read(12, false),
      refunded: read(13, false),
    };
  }, [liveReads.data]);

  const view = demoMode
    ? {
        totalRaised: demo.totalRaised,
        startTime: demo.startTime,
        endTime: demo.endTime,
        softCap: SOFT_CAP,
        hardCap: HARD_CAP,
        minContribution: MIN_CONTRIBUTION,
        maxContribution: MAX_CONTRIBUTION,
        rate: SALE_RATE,
        finalized: demo.scenario !== "active",
        saleSucceeded: demo.scenario === "succeeded",
        paused: demo.paused,
        contribution: demo.contribution,
        claimed: demo.claimed,
        refunded: demo.refunded,
        ethBalance: demo.ethBalance,
        tokenBalance: demo.tokenBalance,
      }
    : {
        ...live,
        ethBalance: 0n,
        tokenBalance: 0n,
      };

  const phase: SalePhase = derivePhase({
    now,
    startTime: view.startTime,
    endTime: view.endTime,
    totalRaised: view.totalRaised,
    hardCap: view.hardCap,
    finalized: view.finalized,
    saleSucceeded: view.saleSucceeded,
  });

  const countdownTarget = now < view.startTime ? view.startTime : view.endTime;
  const countdown = formatCountdown(Math.max(0, countdownTarget - now));
  const softPct = Math.min(100, Number((view.totalRaised * 10000n) / view.softCap) / 100);
  const hardPct = Math.min(100, Number((view.totalRaised * 10000n) / view.hardCap) / 100);

  let parsedAmount = 0n;
  try {
    parsedAmount = amount.trim() === "" ? 0n : parseEther(amount);
  } catch {
    parsedAmount = 0n;
  }
  const quotedTokens = tokensFor(parsedAmount, view.rate);

  const walletLabel = demoMode
    ? `Demo wallet ${shortenAddress(DEMO_WALLET)}`
    : connection.address
      ? shortenAddress(connection.address)
      : "Not connected";

  const supportedChain =
    connection.chainId === baseSepolia.id || connection.chainId === sepolia.id || !connection.isConnected;

  const resetDemo = (scenario: DemoScenario) => {
    const stamp = Math.floor(Date.now() / 1000);
    setDemo(createDemoState(scenario, stamp));
    setStatus(
      scenario === "active"
        ? "Demo reset to an active sale."
        : scenario === "succeeded"
          ? "Demo switched to a successful raise. Claim APTR below."
          : "Demo switched to a missed soft cap. Refunds are open.",
    );
  };

  const contributeDemo = () => {
    if (demo.paused) {
      setStatus("Sale is paused.");
      return;
    }
    if (phase !== "active") {
      setStatus("Contributions are closed in this demo state.");
      return;
    }
    if (parsedAmount <= 0n) {
      setStatus("Enter a valid ETH amount.");
      return;
    }
    if (demo.contribution === 0n && parsedAmount < MIN_CONTRIBUTION) {
      setStatus(`First contribution must be at least ${formatEth(MIN_CONTRIBUTION)} ETH.`);
      return;
    }
    if (demo.contribution + parsedAmount > MAX_CONTRIBUTION) {
      setStatus(`Per-wallet max is ${formatEth(MAX_CONTRIBUTION)} ETH.`);
      return;
    }
    if (demo.totalRaised + parsedAmount > HARD_CAP) {
      setStatus("That ticket would exceed the hard cap.");
      return;
    }
    if (parsedAmount > demo.ethBalance) {
      setStatus("Demo wallet balance is too low.");
      return;
    }

    setDemo((prev) => ({
      ...prev,
      totalRaised: prev.totalRaised + parsedAmount,
      contribution: prev.contribution + parsedAmount,
      ethBalance: prev.ethBalance - parsedAmount,
    }));
    setStatus(`Simulated contribution of ${formatEth(parsedAmount)} ETH for ${formatTokens(quotedTokens)} ${TOKEN_SYMBOL}.`);
  };

  const claimDemo = () => {
    if (demo.scenario !== "succeeded" || demo.claimed || demo.contribution === 0n) {
      setStatus("Nothing to claim in the current demo state.");
      return;
    }
    const payout = tokensFor(demo.contribution);
    setDemo((prev) => ({ ...prev, claimed: true, tokenBalance: prev.tokenBalance + payout }));
    setStatus(`Claimed ${formatTokens(payout)} ${TOKEN_SYMBOL}.`);
  };

  const refundDemo = () => {
    if (demo.scenario !== "failed" || demo.refunded || demo.contribution === 0n) {
      setStatus("Nothing to refund in the current demo state.");
      return;
    }
    const refund = demo.contribution;
    setDemo((prev) => ({
      ...prev,
      refunded: true,
      contribution: 0n,
      ethBalance: prev.ethBalance + refund,
    }));
    setStatus(`Refunded ${formatEth(refund)} ETH.`);
  };

  const sendLive = useCallback(
    async (functionName: "contribute" | "claimTokens" | "claimRefund" | "finalize", value?: bigint) => {
      if (!liveReady) {
        setStatus("Set NEXT_PUBLIC_PRESALE_ADDRESS to use live testnet mode.");
        return;
      }
      if (!connection.isConnected) {
        setStatus("Connect an injected wallet first.");
        return;
      }
      try {
        setStatus("Confirm the transaction in your wallet.");
        if (functionName === "contribute") {
          await writeContract({
            address: presaleAddress,
            abi: tokenPresaleAbi,
            functionName: "contribute",
            value: value ?? 0n,
          });
        } else {
          await writeContract({
            address: presaleAddress,
            abi: tokenPresaleAbi,
            functionName,
          });
        }
        setStatus("Transaction submitted. Waiting for confirmation…");
      } catch (error) {
        setStatus(error instanceof Error ? error.message : "Transaction rejected.");
      }
    },
    [connection.isConnected, liveReady, presaleAddress, writeContract],
  );

  const injected = connectors[0];

  if (!ready) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-[#07090d] text-sm text-[#8ea0b8]">
        Loading Aperture presale…
      </div>
    );
  }

  return (
    <div className="relative min-h-screen overflow-x-hidden bg-[#07090d] text-[#e8eef7]">
      <div className="pointer-events-none absolute inset-0 bg-[radial-gradient(circle_at_top_left,rgba(62,224,178,0.12),transparent_32%),radial-gradient(circle_at_80%_0%,rgba(232,200,114,0.08),transparent_28%)]" />
      <div className="relative mx-auto flex w-full max-w-6xl flex-col gap-6 px-4 py-5 sm:px-6 lg:px-8">
        <header className="flex flex-col gap-4 rounded-2xl border border-white/8 bg-[#10141c]/90 p-4 shadow-[0_20px_60px_rgba(0,0,0,0.35)] sm:flex-row sm:items-center sm:justify-between">
          <div className="flex items-center gap-3">
            <div className="flex h-11 w-11 items-center justify-center rounded-xl bg-[#3ee0b2] font-semibold text-[#06231b]">
              AP
            </div>
            <div>
              <p className="text-xs uppercase tracking-[0.22em] text-[#8ea0b8]">Aperture Launch</p>
              <h1 className="text-lg font-semibold tracking-tight sm:text-xl">ERC-20 Presale</h1>
            </div>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <span className="rounded-full border border-[#3ee0b2]/30 bg-[#3ee0b2]/10 px-3 py-1 text-xs font-medium text-[#3ee0b2]">
              Testnet · Base Sepolia / Sepolia
            </span>
            <span className="rounded-full border border-white/10 bg-white/5 px-3 py-1 text-xs text-[#c5d0de]">
              {demoMode ? "Demo mode" : "Live mode"}
            </span>
            <button
              type="button"
              onClick={() => setDemoMode((value) => !value)}
              className="rounded-full border border-white/10 px-3 py-1.5 text-xs font-medium text-[#e8eef7] transition hover:border-[#3ee0b2]/50"
            >
              {demoMode ? "Switch to live" : "Switch to demo"}
            </button>
            {connection.isConnected ? (
              <button
                type="button"
                onClick={() => disconnect()}
                className="rounded-full bg-white px-3 py-1.5 text-xs font-semibold text-[#07090d]"
              >
                {shortenAddress(connection.address ?? "")}
              </button>
            ) : (
              <button
                type="button"
                disabled={!injected || isConnecting}
                onClick={() => injected && connect({ connector: injected })}
                className="rounded-full bg-[#3ee0b2] px-3 py-1.5 text-xs font-semibold text-[#06231b] disabled:opacity-50"
              >
                {isConnecting ? "Connecting…" : "Connect wallet"}
              </button>
            )}
          </div>
        </header>

        {status ? (
          <div className="rounded-xl border border-[#e8c872]/30 bg-[#e8c872]/10 px-4 py-3 text-sm text-[#e8c872]">
            {status}
          </div>
        ) : null}

        {!supportedChain && connection.isConnected ? (
          <div className="rounded-xl border border-[#e8c872]/30 bg-[#e8c872]/10 px-4 py-3 text-sm text-[#e8c872]">
            Switch to Base Sepolia or Ethereum Sepolia.{" "}
            <button
              type="button"
              className="underline"
              onClick={() =>
                switchChain({
                  chainId: CONFIGURED_CHAIN_ID === sepolia.id ? sepolia.id : baseSepolia.id,
                })
              }
            >
              Switch network
            </button>
          </div>
        ) : null}

        <section className="grid gap-6 lg:grid-cols-[1.15fr_0.85fr]">
          <div className="space-y-6">
            <div className="rounded-2xl border border-white/8 bg-[#10141c] p-5 sm:p-6">
              <div className="flex flex-col gap-4 sm:flex-row sm:items-start sm:justify-between">
                <div>
                  <p className="text-sm text-[#8ea0b8]">Public sale · {TOKEN_SYMBOL}</p>
                  <h2 className="mt-1 text-3xl font-semibold tracking-tight">10,000 APTR / ETH</h2>
                  <p className="mt-2 max-w-xl text-sm leading-6 text-[#b7c3d4]">
                    Capped ERC-20 launch with a 10 ETH soft cap, 50 ETH hard cap, per-wallet bounds, and automatic
                    refunds if the raise misses the soft cap.
                  </p>
                </div>
                <div className="rounded-xl border border-white/8 bg-[#0b0f16] px-4 py-3">
                  <p className="text-xs uppercase tracking-[0.18em] text-[#8ea0b8]">
                    {now < view.startTime ? "Starts in" : "Ends in"}
                  </p>
                  <div className="mt-2 flex gap-2 font-mono text-lg">
                    {countdown.parts.map((part, index) => (
                      <span key={index} className="rounded-md bg-white/5 px-2 py-1">
                        {part}
                      </span>
                    ))}
                  </div>
                  <p className="mt-2 text-xs text-[#8ea0b8]">{phaseLabel(phase)}</p>
                </div>
              </div>

              <div className="mt-6 space-y-4">
                <ProgressRow
                  label="Soft cap"
                  value={
                    view.totalRaised >= view.softCap
                      ? `${formatEth(view.totalRaised)} ETH · met`
                      : `${formatEth(view.totalRaised)} / ${formatEth(view.softCap)} ETH`
                  }
                  pct={softPct}
                  tone="mint"
                />
                <ProgressRow label="Hard cap" value={`${formatEth(view.totalRaised)} / ${formatEth(view.hardCap)} ETH`} pct={hardPct} tone="gold" />
              </div>

              <dl className="mt-6 grid grid-cols-2 gap-3 sm:grid-cols-4">
                <Stat label="Raised" value={`${formatEth(view.totalRaised)} ETH`} />
                <Stat label="Your ETH" value={`${formatEth(view.contribution)} ETH`} />
                <Stat label="Wallet" value={walletLabel} />
                <Stat
                  label="Demo ETH"
                  value={demoMode ? `${formatEth(view.ethBalance)} ETH` : connection.isConnected ? "Live" : "—"}
                />
              </dl>
            </div>

            {demoMode ? (
              <div className="rounded-2xl border border-white/8 bg-[#10141c] p-5">
                <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
                  <div>
                    <h3 className="text-base font-semibold">Interactive demo controls</h3>
                    <p className="text-sm text-[#8ea0b8]">
                      Recruiter-safe simulation of contribute, claim, and refund flows. No wallet required.
                    </p>
                  </div>
                  <div className="flex flex-wrap gap-2">
                    {(["active", "succeeded", "failed"] as DemoScenario[]).map((scenario) => (
                      <button
                        key={scenario}
                        type="button"
                        onClick={() => resetDemo(scenario)}
                        className={`rounded-full px-3 py-1.5 text-xs font-medium ${
                          demo.scenario === scenario
                            ? "bg-[#3ee0b2] text-[#06231b]"
                            : "border border-white/10 text-[#d5deea]"
                        }`}
                      >
                        {scenario === "active" ? "Active" : scenario === "succeeded" ? "Succeeded / Claim" : "Missed / Refund"}
                      </button>
                    ))}
                  </div>
                </div>
              </div>
            ) : null}

            <div className="grid gap-6 md:grid-cols-2">
              <div className="rounded-2xl border border-white/8 bg-[#10141c] p-5">
                <h3 className="text-base font-semibold">Claim or refund</h3>
                <p className="mt-1 text-sm text-[#8ea0b8]">
                  Tokens unlock after a successful finalize. ETH refunds open only if the soft cap is missed.
                </p>
                <div className="mt-4 space-y-3">
                  <button
                    type="button"
                    onClick={() => (demoMode ? claimDemo() : void sendLive("claimTokens"))}
                    disabled={isWriting || isConfirming}
                    className="w-full rounded-xl bg-[#3ee0b2] px-4 py-3 text-sm font-semibold text-[#06231b] disabled:opacity-50"
                  >
                    Claim {TOKEN_SYMBOL}
                  </button>
                  <button
                    type="button"
                    onClick={() => (demoMode ? refundDemo() : void sendLive("claimRefund"))}
                    disabled={isWriting || isConfirming}
                    className="w-full rounded-xl border border-white/10 px-4 py-3 text-sm font-semibold text-[#e8eef7] disabled:opacity-50"
                  >
                    Claim refund
                  </button>
                  {!demoMode ? (
                    <button
                      type="button"
                      onClick={() => void sendLive("finalize")}
                      className="w-full rounded-xl border border-white/10 px-4 py-3 text-sm text-[#c5d0de]"
                    >
                      Finalize sale
                    </button>
                  ) : null}
                  {demoMode && demo.tokenBalance > 0n ? (
                    <p className="text-sm text-[#3ee0b2]">Demo token balance: {formatTokens(demo.tokenBalance)} APTR</p>
                  ) : null}
                </div>
              </div>

              <div className="rounded-2xl border border-white/8 bg-[#10141c] p-5">
                <h3 className="text-base font-semibold">Contract security</h3>
                <ul className="mt-3 space-y-2 text-sm leading-6 text-[#b7c3d4]">
                  <li>OpenZeppelin v5 ERC20Capped + Ownable2Step on the token.</li>
                  <li>Presale uses ReentrancyGuard, Pausable, SafeERC20, and custom errors.</li>
                  <li>Checks-Effects-Interactions on contribute, claim, refund, and withdraw.</li>
                  <li>Soft-cap refunds, hard-cap enforcement, and per-wallet min/max tickets.</li>
                  <li>Unaudited portfolio code. Testnets only — never send mainnet funds.</li>
                </ul>
              </div>
            </div>

            <div className="rounded-2xl border border-white/8 bg-[#10141c] p-5">
              <div className="flex items-center justify-between gap-3">
                <div>
                  <h3 className="text-base font-semibold">ABI and sale invariants</h3>
                  <p className="text-sm text-[#8ea0b8]">Inspect the public surface a client integration would call.</p>
                </div>
                <button
                  type="button"
                  onClick={() => setShowAbi((value) => !value)}
                  className="rounded-full border border-white/10 px-3 py-1.5 text-xs"
                >
                  {showAbi ? "Hide ABI" : "Show ABI"}
                </button>
              </div>
              {showAbi ? (
                <div className="mt-4 overflow-x-auto">
                  <table className="w-full min-w-[36rem] text-left text-sm">
                    <thead className="text-xs uppercase tracking-[0.16em] text-[#8ea0b8]">
                      <tr>
                        <th className="pb-2 font-medium">Function</th>
                        <th className="pb-2 font-medium">Role</th>
                      </tr>
                    </thead>
                    <tbody>
                      {PRESALE_ABI_SUMMARY.map((row) => (
                        <tr key={row.name} className="border-t border-white/8">
                          <td className="py-2 font-mono text-xs text-[#3ee0b2]">{row.signature}</td>
                          <td className="py-2 text-[#c5d0de]">{row.note}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                  <ul className="mt-4 space-y-1 text-sm text-[#b7c3d4]">
                    <li>Invariant: `totalRaised ≤ hardCap` and each wallet `≤ maxContribution`.</li>
                    <li>Invariant: successful claims equal `tokensFor(contribution)`.</li>
                    <li>Invariant: failed-sale refunds return the exact contributed ETH.</li>
                    <li>Invariant: unsold tokens stay reserved for unclaimed buyers after recovery.</li>
                  </ul>
                </div>
              ) : null}
            </div>
          </div>

          <aside className="space-y-6">
            <div className="rounded-2xl border border-white/8 bg-[#10141c] p-5 sm:p-6">
              <h3 className="text-lg font-semibold">Contribute ETH</h3>
              <p className="mt-1 text-sm text-[#8ea0b8]">
                Min {formatEth(view.minContribution)} ETH · Max {formatEth(view.maxContribution)} ETH per wallet
              </p>
              <label className="mt-5 block text-xs uppercase tracking-[0.16em] text-[#8ea0b8]" htmlFor="eth-amount">
                Amount
              </label>
              <div className="mt-2 flex items-center rounded-xl border border-white/10 bg-[#0b0f16] px-3">
                <input
                  id="eth-amount"
                  inputMode="decimal"
                  value={amount}
                  onChange={(event) => setAmount(event.target.value)}
                  className="w-full bg-transparent py-3 font-mono text-lg outline-none"
                />
                <span className="text-sm text-[#8ea0b8]">ETH</span>
              </div>
              <div className="mt-3 flex flex-wrap gap-2">
                {["0.1", "0.25", "1", "5"].map((preset) => (
                  <button
                    key={preset}
                    type="button"
                    onClick={() => setAmount(preset)}
                    className="rounded-full border border-white/10 px-3 py-1 text-xs text-[#d5deea]"
                  >
                    {preset} ETH
                  </button>
                ))}
              </div>
              <div className="mt-4 rounded-xl bg-white/4 px-4 py-3">
                <p className="text-xs uppercase tracking-[0.16em] text-[#8ea0b8]">You receive</p>
                <p className="mt-1 font-mono text-2xl text-[#3ee0b2]">
                  {formatTokens(quotedTokens)} {TOKEN_SYMBOL}
                </p>
                <p className="mt-1 text-xs text-[#8ea0b8]">
                  Rate: {formatTokens(view.rate, 0)} {TOKEN_SYMBOL} per ETH
                </p>
              </div>
              <button
                type="button"
                disabled={isWriting || isConfirming || view.paused}
                onClick={() => (demoMode ? contributeDemo() : void sendLive("contribute", parsedAmount))}
                className="mt-4 w-full rounded-xl bg-[#3ee0b2] px-4 py-3 text-sm font-semibold text-[#06231b] disabled:opacity-50"
              >
                {view.paused ? "Sale paused" : demoMode ? "Simulate contribution" : "Contribute"}
              </button>
                {writeError ? <p className="mt-2 text-sm text-[#ff8d8d]">{writeError.message}</p> : null}
            </div>

            <div className="rounded-2xl border border-white/8 bg-[#10141c] p-5">
              <h3 className="text-base font-semibold">Sale parameters</h3>
              <dl className="mt-3 space-y-2 text-sm">
                <Param label="Token" value={`${TOKEN_SYMBOL} · 1,000,000 cap`} />
                <Param label="Window" value={phase === "pending" ? "Not started" : phaseLabel(phase)} />
                <Param label="Soft cap" value={`${formatEth(view.softCap)} ETH`} />
                <Param label="Hard cap" value={`${formatEth(view.hardCap)} ETH`} />
                <Param
                  label="Contracts"
                  value={liveReady ? shortenAddress(PRESALE_ADDRESS) : "Demo · not deployed"}
                />
                <Param
                  label="Network"
                  value={
                    connection.chainId === sepolia.id
                      ? "Ethereum Sepolia"
                      : connection.chainId === baseSepolia.id
                        ? "Base Sepolia"
                        : "Base Sepolia default"
                  }
                />
              </dl>
              <p className="mt-4 text-xs leading-5 text-[#8ea0b8]">
                Live mode reads the deployed TokenPresale through wagmi/viem. Demo mode mirrors the same min/max,
                soft-cap, and refund rules so the flow can be reviewed without testnet ETH.
              </p>
            </div>
          </aside>
        </section>
      </div>
    </div>
  );
}

function ProgressRow({
  label,
  value,
  pct,
  tone,
}: {
  label: string;
  value: string;
  pct: number;
  tone: "mint" | "gold";
}) {
  return (
    <div>
      <div className="mb-2 flex items-center justify-between text-sm">
        <span className="text-[#c5d0de]">{label}</span>
        <span className="font-mono text-[#e8eef7]">{value}</span>
      </div>
      <div className="h-2.5 overflow-hidden rounded-full bg-white/8">
        <div
          className={`h-full rounded-full ${tone === "mint" ? "bg-[#3ee0b2]" : "bg-[#e8c872]"}`}
          style={{ width: `${Math.max(0, Math.min(100, pct))}%` }}
        />
      </div>
    </div>
  );
}

function Stat({ label, value }: { label: string; value: string }) {
  return (
    <div className="rounded-xl border border-white/8 bg-[#0b0f16] px-3 py-3">
      <dt className="text-[11px] uppercase tracking-[0.16em] text-[#8ea0b8]">{label}</dt>
      <dd className="mt-1 truncate text-sm font-medium">{value}</dd>
    </div>
  );
}

function Param({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex items-center justify-between gap-3 border-b border-white/6 py-2 last:border-0">
      <dt className="text-[#8ea0b8]">{label}</dt>
      <dd className="text-right text-[#e8eef7]">{value}</dd>
    </div>
  );
}