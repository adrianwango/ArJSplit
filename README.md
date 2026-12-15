# ArcSplit

ArcSplit splits incoming USDC between a team automatically on Arc. Create a vault, share one payment link with customers, and every member claims their share whenever they want. Optionally recoup fixed costs to a treasury first (a "waterfall"), and choose whether the split is locked forever or can be changed by a vote of the members.

Built with [Arc Studio](https://studio.arc.io)

## What you can do

- Create a vault with up to 20 members and shares that add up to exactly 100%.
- Receive USDC through a hosted payment page or by sending USDC straight to the vault address.
- See each member's claimable balance update live and claim it to their own wallet (0.5% protocol fee on claims).
- Turn on a waterfall so the first N USDC goes to a treasury before the rest is split.
- Lock the split permanently, or require a majority or all members to approve any change.
- Recover a wrong token that was sent to a vault (never USDC) with majority approval.

## Tech stack

- Arc Testnet (USDC is the native gas token), Circle USDC
- Solidity 0.8.28, OpenZeppelin 5.1, Foundry (EIP-1167 minimal-proxy factory, pull-based accounting)
- React 19, Vite, TypeScript, Tailwind CSS 4, wagmi 2, viem, ConnectKit, React Router

## Contracts

| Contract | Role |
| --- | --- |
| `ArcSplitFactory` | Deploys cheap vault clones, keeps a registry, indexes members, stores the protocol fee settings |
| `SplitVault` | Holds USDC and calculates what each member can claim from cumulative totals |

Key behaviours:

- Shares are basis points and must total 10,000.
- Accounting uses `totalReceived` (balance plus everything ever paid out), so rounding never compounds.
- Changing the split first settles all unclaimed revenue at the old ratios.
- A failing protocol-fee transfer (for example a blocklisted receiver) is parked and can never freeze member claims.
- Claims follow checks-effects-interactions and use a reentrancy guard.

Deployed addresses on Arc Testnet are listed in `AGENTS.md`.

## Development

Prerequisites: [Bun](https://bun.sh), [Foundry](https://book.getfoundry.sh).

```bash
bun install
forge install            # fetches forge-std into lib/
bun run dev              # http://localhost:5173
```

Other commands:

```bash
bun run check            # lint + typecheck
bun run build            # production build
bun run contracts:build  # forge build
bun run contracts:test   # forge test (unit, fuzz, invariant)
bun run abi              # rebuild contracts and refresh src/abi/*
```

### Environment variables

| Name | Purpose |
| --- | --- |
| `VITE_ARCSPLIT_FACTORY` | Address of the deployed `ArcSplitFactory` on Arc Testnet. Required to create vaults. |
| `RPC_PROXY_BASE_URL`, `RPC_PROXY_TOKEN`, `RPC_PROXY_CHAINS` | Optional outside Arc Studio. Provisioned by Arc Studio for backend RPC access; the app itself uses the public Arc Testnet RPC. |

Copy `.env.example` to `.env` and fill in the values. Never commit `.env`.

### Getting test USDC

Use the [Circle faucet](https://faucet.circle.com) and choose Arc Testnet. USDC is also the gas token.

## Roadmap

- Email-based recipients with unclaimed shares until sign-in
- Circle wallet sign-in (passkey / PIN)
- Recurring monthly waterfall caps
- Indexer and off-chain metadata (invoice notes, notifications)
