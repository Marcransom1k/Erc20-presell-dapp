import { parseEther } from "viem";

export const TOKEN_NAME = "Aperture";
export const TOKEN_SYMBOL = "APTR";
export const TOKEN_CAP = parseEther("1000000");
export const SALE_RATE = parseEther("10000"); // 10,000 APTR per 1 ETH
export const SOFT_CAP = parseEther("10");
export const HARD_CAP = parseEther("50");
export const MIN_CONTRIBUTION = parseEther("0.05");
export const MAX_CONTRIBUTION = parseEther("5");

export const DEMO_WALLET = "0xA11CE00000000000000000000000000000000B0B" as const;

export type SalePhase = "pending" | "active" | "ended" | "succeeded" | "failed";

export function tokensFor(weiAmount: bigint, rate: bigint = SALE_RATE): bigint {
  return (weiAmount * rate) / parseEther("1");
}

export function formatEth(value: bigint, digits = 4): string {
  const negative = value < 0n;
  const abs = negative ? -value : value;
  const whole = abs / 10n ** 18n;
  const frac = abs % 10n ** 18n;
  const fracStr = frac.toString().padStart(18, "0").slice(0, digits).replace(/0+$/, "");
  const rendered = fracStr.length > 0 ? `${whole.toString()}.${fracStr}` : whole.toString();
  return negative ? `-${rendered}` : rendered;
}

export function formatTokens(value: bigint, digits = 2): string {
  return formatEth(value, digits);
}

export function shortenAddress(address: string): string {
  return `${address.slice(0, 6)}…${address.slice(-4)}`;
}

export function phaseLabel(phase: SalePhase): string {
  switch (phase) {
    case "pending":
      return "Pending";
    case "active":
      return "Active";
    case "ended":
      return "Ended";
    case "succeeded":
      return "Succeeded";
    case "failed":
      return "Soft cap missed";
  }
}

export function derivePhase(args: {
  now: number;
  startTime: number;
  endTime: number;
  totalRaised: bigint;
  hardCap: bigint;
  finalized: boolean;
  saleSucceeded: boolean;
}): SalePhase {
  if (args.finalized) return args.saleSucceeded ? "succeeded" : "failed";
  if (args.now < args.startTime) return "pending";
  if (args.now > args.endTime || args.totalRaised >= args.hardCap) return "ended";
  return "active";
}

export const PRESALE_ADDRESS = (process.env.NEXT_PUBLIC_PRESALE_ADDRESS ?? "") as `0x${string}` | "";
export const TOKEN_ADDRESS = (process.env.NEXT_PUBLIC_TOKEN_ADDRESS ?? "") as `0x${string}` | "";
export const CONFIGURED_CHAIN_ID = Number(process.env.NEXT_PUBLIC_CHAIN_ID ?? "84532");

export function contractsConfigured(): boolean {
  return PRESALE_ADDRESS.startsWith("0x") && PRESALE_ADDRESS.length === 42;
}
