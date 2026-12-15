import { Link } from 'react-router-dom'
import { useAccount, useReadContracts } from 'wagmi'
import { ConnectKitButton } from 'connectkit'
import { ArrowRight, Layers, ShieldCheck, Zap } from 'lucide-react'
import { TokenUSDC } from '@web3icons/react'
import type { Address } from 'viem'
import { splitVaultAbi } from '@/abi/SplitVault'
import { Badge, Button, Card } from '@/components/ui'
import { useMyVaults } from '@/hooks/useVault'
import { CHAIN_ID, FACTORY_ADDRESS } from '@/lib/arc'
import { formatUsdc } from '@/lib/format'

function VaultRow({ vault, account, created }: { vault: Address; account: Address; created: boolean }) {
  const base = { address: vault, abi: splitVaultAbi, chainId: CHAIN_ID } as const
  const { data } = useReadContracts({
    contracts: [
      { ...base, functionName: 'summary' },
      { ...base, functionName: 'claimable', args: [account] },
    ],
    query: { refetchInterval: 6_000 },
  })
  const summary = data?.[0]?.result
  const claimable = data?.[1]?.result ?? 0n
  return (
    <Link
      to={`/vault/${vault}`}
      className="glass flex min-h-16 items-center justify-between gap-3 rounded-2xl border border-line p-4 transition-colors hover:bg-white"
    >
      <div className="min-w-0">
        <p className="truncate font-semibold">{summary?.[0] ?? 'Loading...'}</p>
        <p className="mt-0.5 flex items-center gap-2 text-xs text-muted">
          <span className="num">{summary ? `${formatUsdc(summary[7])} USDC received` : ''}</span>
          {created && <Badge tone="neutral">Owner</Badge>}
        </p>
      </div>
      <div className="flex items-center gap-3 text-right">
        <div>
          <p className="text-xs text-muted">Claimable</p>
          <p className={`num font-display font-semibold ${claimable > 0n ? 'text-good' : ''}`}>{formatUsdc(claimable)}</p>
        </div>
        <ArrowRight className="size-4 text-muted" aria-hidden />
      </div>
    </Link>
  )
}

function Dashboard({ account }: { account: Address }) {
  const { vaults, createdSet, isLoading } = useMyVaults(account)
  return (
    <section aria-label="Your vaults" className="space-y-3">
      <div className="flex items-end justify-between px-1">
        <h2 className="font-display text-2xl font-bold tracking-tight">Your vaults</h2>
        <Link to="/create">
          <Button>New vault</Button>
        </Link>
      </div>
      {isLoading ? (
        <p className="px-1 text-sm text-muted">Loading your vaults...</p>
      ) : vaults.length === 0 ? (
        <Card className="text-center">
          <p className="font-semibold">No vaults yet</p>
          <p className="mx-auto mt-1 max-w-sm text-sm text-ink-soft">
            Create a vault, or ask a teammate to add your wallet to theirs. It will show up here.
          </p>
        </Card>
      ) : (
        <div className="space-y-2">
          {vaults.map((v) => (
            <VaultRow key={v} vault={v} account={account} created={createdSet.has(v)} />
          ))}
        </div>
      )}
    </section>
  )
}

const FEATURES = [
  { icon: Zap, title: 'Paid in seconds', text: 'Clients send USDC to one address. Arc settles in under a second.' },
  { icon: Layers, title: 'Waterfall first', text: 'Recoup costs to a treasury before profits are split between members.' },
  { icon: ShieldCheck, title: 'Pull-based and safe', text: 'No loops, no stuck payouts. Every member claims on their own.' },
]

export default function Home() {
  const { address, isConnected } = useAccount()
  return (
    <div className="space-y-8">
      <section className="glass relative overflow-hidden rounded-[2rem] border border-line p-6 sm:p-10">
        <div className="absolute inset-x-0 top-0 h-1 bg-gradient-to-r from-[#2a5bd7] via-[#12a57a] to-[#e0a21a]" aria-hidden />
        <Badge tone="accent">Arc Testnet</Badge>
        <h1 className="mt-4 max-w-2xl font-display text-4xl font-bold leading-[1.05] tracking-[-0.03em] sm:text-6xl">
          Split every USDC payment with your team.
        </h1>
        <p className="mt-4 max-w-xl text-lg text-ink-soft">
          Create a vault, share one payment link, and let each member claim their share. No spreadsheets, no manual transfers.
        </p>
        <div className="mt-6 flex flex-wrap items-center gap-3">
          <Link to="/create">
            <Button>
              <TokenUSDC variant="branded" size={18} /> Create a vault
            </Button>
          </Link>
          {!isConnected && (
            <ConnectKitButton.Custom>
              {({ show }) => (
                <Button variant="ghost" onClick={show}>
                  Connect wallet
                </Button>
              )}
            </ConnectKitButton.Custom>
          )}
        </div>
      </section>

      {!FACTORY_ADDRESS && (
        <Card className="border-warn/30 bg-warn-soft/60">
          <p className="text-sm text-warn">
            Set <code className="font-mono">VITE_ARCSPLIT_FACTORY</code> to the deployed factory address to enable vaults.
          </p>
        </Card>
      )}

      {isConnected && address && FACTORY_ADDRESS ? (
        <Dashboard account={address} />
      ) : (
        <ul className="grid gap-3 sm:grid-cols-3">
          {FEATURES.map(({ icon: Icon, title, text }) => (
            <li key={title} className="glass rounded-3xl border border-line p-5">
              <Icon className="size-5 text-accent" aria-hidden />
              <h3 className="mt-3 font-semibold">{title}</h3>
              <p className="mt-1 text-sm text-ink-soft">{text}</p>
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}

