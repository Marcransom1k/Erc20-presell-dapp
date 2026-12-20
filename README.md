# Aperture — ERC-20 Token + Presale dApp

Portfolio-grade token launch kit for freelance Web3 work: a capped ERC-20, a production-style ETH presale, Foundry tests, and a Next.js + wagmi/viem front end with an interactive demo mode.

This is Project 1 from a Dapp University-style blockchain portfolio: ship a real use case (token + crowdsale), test the revert paths, and give clients a page they can click through.

**[Live Demo](https://vowful-huckle-c44n.here.now/)** — runs in Interactive Demo Mode by default, and supports injected wallet connect on Base Sepolia / Ethereum Sepolia.

## Verified Testnet Deployment (Ethereum Sepolia)

**Ethereum Sepolia testnet, chain ID 11155111** — not mainnet.

- **Network:** Ethereum Sepolia testnet (Chain ID `11155111`) — source-verified (exact match on Sourcify & Blockscout); nothing is deployed to mainnet.
- **LaunchToken (Aperture / APTR):** `0x266CC363dA6E3ca6f594Aad9E4830450B48b7dCc` — [View verified contract on Blockscout](https://eth-sepolia.blockscout.com/address/0x266CC363dA6E3ca6f594Aad9E4830450B48b7dCc?tab=contract)
- **TokenPresale:** `0x8852a0f83BA1d4824D30f50Ce77c294EcC56aCA4` — [View verified contract on Blockscout](https://eth-sepolia.blockscout.com/address/0x8852a0f83BA1d4824D30f50Ce77c294EcC56aCA4?tab=contract)

## What this repo shows

- Solidity `^0.8.24` with OpenZeppelin Contracts v5.7
- Foundry unit + fuzz tests (`65` tests, all passing)
- Checks-Effects-Interactions, custom errors, `ReentrancyGuard`, `Pausable`, `Ownable2Step`, `SafeERC20`
- Next.js App Router front end with live wallet connect (injected / MetaMask) on **Base Sepolia** and **Ethereum Sepolia**
- Demo mode that works without a wallet so reviewers can exercise contribute / claim / refund on desktop or mobile

## Architecture

```
contracts/
  src/LaunchToken.sol      Capped, burnable ERC-20 (APTR)
  src/TokenPresale.sol     Soft cap, hard cap, refunds, claims
  script/Deploy.s.sol      Env-driven deploy + inventory mint
  test/                    Unit, fuzz, reentrancy, time-window tests
frontend/                  Next.js App Router + Tailwind + wagmi/viem
```

Sale flow:

1. Deploy `LaunchToken` and `TokenPresale`.
2. Mint `tokensFor(hardCap)` APTR to the presale.
3. Buyers call `contribute()` with ETH during the sale window.
4. Anyone calls `finalize()` after the deadline or once the hard cap is hit.
5. Soft cap met → buyers `claimTokens()`, owner `withdrawProceeds()`.
6. Soft cap missed → buyers `claimRefund()`. Owner recovers unsold tokens only after finalization.

Default sale parameters:

| Parameter | Value |
| --- | --- |
| Token | Aperture (`APTR`), 1,000,000 cap |
| Rate | 10,000 APTR / ETH |
| Soft cap | 10 ETH |
| Hard cap | 50 ETH |
| Per-wallet | 0.05 – 5 ETH |
| Window | starts ~2 minutes after deploy, lasts 7 days |

## Foundry test summary

```
forge test -vvv
```

Latest local run: **65 passed, 0 failed**.

| Suite | Tests | Focus |
| --- | --- | --- |
| `LaunchToken.t.sol` | 15 | Cap, mint, burn, Ownable2Step, fuzzed mint bounds |
| `TokenPresale.t.sol` | 41 | Happy path, soft-cap success/claims, soft-cap miss/refunds, min/max/hard cap, pause, auth, reentrancy, time boundaries |
| `TokenPresale.fuzz.t.sol` | 9 | Purchase math, wallet bounds, refunds, claims, hard-cap invariant, time windows, unsold-token recovery |

Coverage (`forge coverage --report summary`):

| File | Lines | Statements | Branches | Functions |
| --- | --- | --- | --- | --- |
| `src/LaunchToken.sol` | 100.00% | 100.00% | 100.00% | 100.00% |
| `src/TokenPresale.sol` | 98.25% | 93.18% | 75.56% | 93.75% |

See [SECURITY.md](./SECURITY.md) for the threat model and audit disclaimer.

## Local development

### Prerequisites

- [Foundry](https://book.getfoundry.sh/getting-started/installation)
- Node.js 22+
- A browser wallet for live mode (optional — demo mode needs neither)

### Contracts

```bash
cd contracts
forge test -vvv
forge coverage --report summary
```

### Front end

```bash
cd frontend
cp .env.example .env.local
npm install
npm run dev
```

Open [http://localhost:3000](http://localhost:3000). Demo mode is on by default. Use the Active / Succeeded-Claim / Missed-Refund toggles, simulate ETH contributions, and watch the soft/hard cap bars update.

Production build:

```bash
cd frontend
npm run build
```

## Deploy to Base Sepolia or Ethereum Sepolia

1. Copy env files and add a **testnet-only** key:

```bash
cp contracts/.env.example contracts/.env
cp frontend/.env.example frontend/.env.local
```

2. Fund the deployer from a faucet:
   - Base Sepolia: [https://www.alchemy.com/faucets/base-sepolia](https://www.alchemy.com/faucets/base-sepolia) or Coinbase Developer Platform faucet
   - Ethereum Sepolia: [https://sepoliafaucet.com](https://sepoliafaucet.com) or [https://www.alchemy.com/faucets/ethereum-sepolia](https://www.alchemy.com/faucets/ethereum-sepolia)

3. Deploy and verify.

Base Sepolia (chain id `84532`):

```bash
cd contracts
source .env
forge script script/Deploy.s.sol:Deploy \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" \
  --broadcast \
  --verify \
  --etherscan-api-key "$BASESCAN_API_KEY"
```

Ethereum Sepolia (chain id `11155111`):

```bash
cd contracts
source .env
forge script script/Deploy.s.sol:Deploy \
  --rpc-url "$SEPOLIA_RPC_URL" \
  --broadcast \
  --verify \
  --etherscan-api-key "$ETHERSCAN_API_KEY"
```

If `--verify` is skipped, verify later:

```bash
# Token
forge verify-contract <TOKEN_ADDRESS> src/LaunchToken.sol:LaunchToken \
  --chain base-sepolia \
  --constructor-args $(cast abi-encode "constructor(string,string,uint256,address)" "Aperture" "APTR" 1000000000000000000000000 <OWNER>)

# Presale — pass the same constructor arguments used at deploy
forge verify-contract <PRESALE_ADDRESS> src/TokenPresale.sol:TokenPresale \
  --chain base-sepolia \
  --constructor-args <ABI_ENCODED_ARGS>
```

Explorer links after verification:

- Base Sepolia: `https://sepolia.basescan.org/address/<ADDRESS>`
- Ethereum Sepolia: `https://sepolia.etherscan.io/address/<ADDRESS>`

4. Point the front end at the deployment:

```bash
# frontend/.env.local
NEXT_PUBLIC_CHAIN_ID=84532
NEXT_PUBLIC_TOKEN_ADDRESS=0x...
NEXT_PUBLIC_PRESALE_ADDRESS=0x...
```

Restart `npm run dev`, connect MetaMask on the matching testnet, and switch the UI out of demo mode.

## CI

`.github/workflows/ci.yml` runs `forge test -vvv` and `npm run build` on every push and pull request.

## License

MIT. Portfolio / educational use. Not audited — see [SECURITY.md](./SECURITY.md).
