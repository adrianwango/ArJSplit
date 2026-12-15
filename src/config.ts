import { createConfig, http } from 'wagmi'
import { injected, coinbaseWallet } from 'wagmi/connectors'
import { CHAIN, RPC_URL } from '@/lib/arc'

export const wagmiConfig = createConfig({
  chains: [CHAIN],
  connectors: [injected(), coinbaseWallet({ appName: 'ArcSplit' })],
  transports: { [CHAIN.id]: http(RPC_URL) },
})

declare module 'wagmi' {
  interface Register {
    config: typeof wagmiConfig
  }
}
