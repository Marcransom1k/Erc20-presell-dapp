import type { Metadata } from "next";
import { Geist, Geist_Mono } from "next/font/google";
import { Providers } from "./providers";
import "./globals.css";

const geistSans = Geist({
  variable: "--font-geist-sans",
  subsets: ["latin"],
});

const geistMono = Geist_Mono({
  variable: "--font-geist-mono",
  subsets: ["latin"],
});

export const metadata: Metadata = {
  title: "Aperture Presale | ERC-20 Token Launch",
  description:
    "Portfolio-grade ERC-20 presale dApp with Foundry-tested Solidity contracts and a Next.js + wagmi/viem front end.",
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html lang="en" className={`${geistSans.variable} ${geistMono.variable} h-full antialiased`}>
      <body className="min-h-full bg-[#07090d] font-sans text-[#e8eef7]">
        <Providers>{children}</Providers>
      </body>
    </html>
  );
}
