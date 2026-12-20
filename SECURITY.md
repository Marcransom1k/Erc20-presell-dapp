# Security

This repository is a portfolio / client-demo dApp. It is **unaudited**. Do not deploy it to mainnet or use it with real funds.

## Threat model

| Asset | Risk | Mitigation in this design |
| --- | --- | --- |
| Buyer ETH | Owner withdraws before the sale outcome is known, or a failed sale keeps funds | `withdrawProceeds` only after a successful `finalize`. Failed sales only pay `claimRefund`. |
| Buyer ETH | Reentrancy during refunds | Checks-Effects-Interactions plus OpenZeppelin `ReentrancyGuard`. Refund state is cleared before the ETH call. |
| Sale tokens | Claims drain tokens owed to other buyers | Inventory checks on `contribute`. `recoverUnsoldTokens` reserves `tokensSold - tokensClaimed` after a successful sale. |
| Sale tokens | Uncapped minting | `LaunchToken` uses `ERC20Capped` with an immutable cap. |
| Admin keys | Ownership transferred to a wrong address | `Ownable2Step` on both contracts. |
| Sale window | Contributions outside the intended period | Inclusive `[startTime, endTime]` checks; `finalize` only after the deadline or hard cap. |
| Emergency | Runaway contributions | `Pausable` stops `contribute` only. Claims and refunds stay available. |
| Accidental ETH | ETH sent outside `contribute` | `receive` / `fallback` revert with `DirectEthNotAccepted`. |

Privileged roles: a single owner can pause contributions, withdraw successful proceeds, recover unsold tokens after finalization, and mint `LaunchToken` up to the cap. Anyone can call `finalize` so a missing owner cannot trap funds.

Out of scope: private-key compromise, malicious RPC / front-end spoofing, ERC-20 tokens other than `LaunchToken`, and economic attacks that rely on validator timestamp drift of a few seconds.

## Invariants checked by tests

Foundry unit and fuzz tests (`forge test -vvv`) cover:

1. `totalRaised` never exceeds `hardCap`.
2. Each wallet's contribution stays within `[minContribution, maxContribution]`, except a sub-minimum ticket that exactly fills remaining hard-cap room.
3. `tokensFor(weiAmount) == weiAmount * rate / 1 ether`.
4. After a successful finalize, `claimTokens` pays exactly `tokensFor(contribution)` and cannot be repeated.
5. After a failed finalize, `claimRefund` returns the exact contributed ETH and cannot be repeated.
6. Contributions revert before `startTime` and after `endTime`.
7. Pause blocks `contribute` and does not block claims or refunds.
8. Non-owners cannot pause, withdraw, or recover tokens.
9. Reentrant refund and claim attempts revert.
10. Unsold-token recovery leaves enough inventory for unclaimed successful buyers.
11. `LaunchToken` minting cannot exceed the immutable cap.

Latest local coverage (`forge coverage --report summary`):

| Contract | Lines | Statements | Branches | Functions |
| --- | --- | --- | --- | --- |
| `LaunchToken.sol` | 100% | 100% | 100% | 100% |
| `TokenPresale.sol` | 98.25% | 93.18% | 75.56% | 93.75% |

## Audit / mainnet disclaimer

These contracts have not been professionally audited. The Foundry suite is a development safety net, not a substitute for an independent review, formal verification, or a bug bounty. Treat Base Sepolia and Ethereum Sepolia deployments as demos. A production launch needs an audit, frozen compiler settings, verified source, multisig ownership, and a monitored pause process.
