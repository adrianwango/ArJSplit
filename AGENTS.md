# ArcSplit: project notes

- Vite + React + TypeScript frontend in `src/`; Foundry contracts in `contracts/` (`src = "contracts"`, artifacts in `contracts/out`).
- ABIs are generated: `bun run abi` rewrites `src/abi/*.ts` from the Foundry artifacts. Never edit them by hand.
- The factory address is read from `VITE_ARCSPLIT_FACTORY` (public value, set in `.env`, restart Vite after changing).
- Arc: USDC is the native gas token. Always show the 6-decimal ERC-20 balance; never add the native balance on top.
- USDC address (all Arc networks): `0x3600000000000000000000000000000000000000`.

## Deployed contracts (Arc Testnet, chain id 5042002)

| Contract | Address | Notes |
| --- | --- | --- |
| SplitVault (implementation) | `0x72970c0babc52c5cb2e0147ed86945ba9eabcd58` | Constructor arg: USDC. Clone target for every vault. |
| ArcSplitFactory | not deployed yet | Needs `(owner, implementation, protocolFeeReceiver, 50)`. The fee receiver must be a wallet the project owner controls. |

Implementation deploy tx: `0x0037b6d2f89643749271b5676bd19104293d84b7cd2f03a8051628e6b79fbc70`.
