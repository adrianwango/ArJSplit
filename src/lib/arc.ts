import { arcTestnet } from 'viem/chains'
import { isAddress, type Address } from 'viem'

/** Arc Testnet is the only network ArcSplit v1 targets. */
export const CHAIN = arcTestnet
export const CHAIN_ID = arcTestnet.id

/** Native-gas USDC predeploy; same address on every Arc network. ERC-20 view has 6 decimals. */
export const USDC_ADDRESS: Address = '0x3600000000000000000000000000000000000000'
export const USDC_DECIMALS = 6

export const RPC_URL = arcTestnet.rpcUrls.default.http[0]
export const EXPLORER_URL = arcTestnet.blockExplorers.default.url
export const FAUCET_URL = 'https://faucet.circle.com'

const rawFactory = import.meta.env.VITE_ARCSPLIT_FACTORY as string | undefined
/** Deployed ArcSplitFactory address, injected through VITE_ARCSPLIT_FACTORY. */
export const FACTORY_ADDRESS: Address | undefined =
  rawFactory && isAddress(rawFactory) ? rawFactory : undefined

export const explorerAddress = (addr: string) => `${EXPLORER_URL}/address/${addr}`
export const explorerTx = (hash: string) => `${EXPLORER_URL}/tx/${hash}`

export const LOCK_MODES = [
  {
    value: 0,
    label: 'Immutable',
    hint: 'Ratios are locked forever. Nobody can change them.',
  },
  {
    value: 1,
    label: 'Multi-sig (majority)',
    hint: 'More than 50% of members must approve a ratio change.',
  },
  {
    value: 2,
    label: 'Multi-sig (unanimous)',
    hint: 'All members must approve a ratio change.',
  },
] as const
