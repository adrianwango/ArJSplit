import { useEffect, useState } from 'react'
import { Link, useParams } from 'react-router-dom'
import { useAccount } from 'wagmi'
import { isAddress, type Address } from 'viem'
import { ArrowUpRight, Link2 } from 'lucide-react'
import { splitVaultAbi } from '@/abi/SplitVault'
import { AddressLink, Badge, Button, Card, CopyButton, SectionTitle, Stat } from '@/components/ui'
import { Governance } from '@/components/Governance'
import { useVault, type VaultData } from '@/hooks/useVault'
import { useTx } from '@/hooks/useTx'
import { LOCK_MODES } from '@/lib/arc'
import { bpsToPercent, formatUsdc, formatUsdcExact } from '@/lib/format'
import { buildShareLink } from '@/lib/share'

function ClaimCard({ vault }: { vault: VaultData }) {
  const { run, busy } = useTx()
  const fee = vault.myClaimable - vault.myClaimableNet
  const canClaim = vault.myClaimable > 0n
  return (
    <Card className="bg-ink text-white">
      <p className="text-xs font-semibold uppercase tracking-[0.1em] text-white/60">Your claimable USDC</p>
      <p className="num mt-2 font-display text-5xl font-bold tracking-[-0.03em]" title={formatUsdcExact(vault.myClaimableNet)}>
        {formatUsdc(vault.myClaimableNet, 6)}
      </p>
      <p className="mt-1 text-sm text-white/70">
        {canClaim
          ? `After a ${formatUsdc(fee, 6)} USDC protocol fee (${vault.feeBps / 100}%).`
          : vault.isMember
            ? 'Nothing to claim yet. It updates as payments arrive.'
            : 'You are not a member of this vault.'}
      </p>
      <Button
        className="mt-5 w-full bg-white !text-ink hover:bg-white/90 disabled:!bg-white/30 disabled:!text-white/60 sm:w-auto"
        disabled={!canClaim}
        loading={busy === 'claim'}
        onClick={() => run('claim', { address: vault.address, abi: splitVaultAbi, functionName: 'claim' }, 'USDC sent to your wallet')}
      >
        {busy === 'claim' ? 'Claiming...' : 'Claim to my wallet'}
      </Button>
    </Card>
  )
}

function WaterfallCard({ vault }: { vault: VaultData }) {
  const { run, busy } = useTx()
  const cap = vault.waterfallCap
  const filled = vault.totalReceived < cap ? vault.totalReceived : cap
  const pct = cap === 0n ? 0 : Number((filled * 10_000n) / cap) / 100
  return (
    <Card>
      <SectionTitle aside={<Badge tone={filled >= cap ? 'good' : 'warn'}>{filled >= cap ? 'Recovered' : 'Recovering'}</Badge>}>
        Waterfall
      </SectionTitle>
      <div className="h-2.5 overflow-hidden rounded-full bg-ink/10" role="progressbar" aria-valuenow={Math.round(pct)} aria-valuemin={0} aria-valuemax={100}>
        <div className="h-full rounded-full bg-accent transition-[width] duration-500" style={{ width: `${pct}%` }} />
      </div>
      <p className="num mt-2 text-sm text-ink-soft">
        {formatUsdc(filled)} of {formatUsdc(cap)} USDC goes to the treasury before profits are shared.
      </p>
      <dl className="mt-3 grid grid-cols-2 gap-3 text-sm">
        <div>
          <dt className="text-xs text-muted">Treasury</dt>
          <dd>
            <AddressLink address={vault.treasury} />
          </dd>
        </div>
        <div>
          <dt className="text-xs text-muted">Waiting to release</dt>
          <dd className="num font-semibold">{formatUsdc(vault.waterfallDue)} USDC</dd>
        </div>
      </dl>
      <Button
        variant="secondary"
        className="mt-4"
        disabled={vault.waterfallDue === 0n}
        loading={busy === 'waterfall'}
        onClick={() => run('waterfall', { address: vault.address, abi: splitVaultAbi, functionName: 'releaseWaterfall' }, 'Sent to the treasury')}
      >
        Release to treasury
      </Button>
    </Card>
  )
}

function MembersCard({ vault, me }: { vault: VaultData; me?: Address }) {
  const { run, busy } = useTx()
  return (
    <Card>
      <SectionTitle aside={<Badge>{vault.recipientCount} members</Badge>}>Members</SectionTitle>
      <ul className="divide-y divide-line">
        {vault.members.map((m) => {
          const isMe = me?.toLowerCase() === m.address.toLowerCase()
          return (
            <li key={m.address} className="flex flex-wrap items-center justify-between gap-2 py-3 first:pt-0 last:pb-0">
              <div className="min-w-0">
                <AddressLink address={m.address} you={isMe} />
                <p className="num mt-0.5 text-xs text-muted">Paid out {formatUsdc(m.claimedGross)} USDC</p>
              </div>
              <div className="flex items-center gap-3">
                <div className="text-right">
                  <p className="num font-display font-semibold">{bpsToPercent(m.bps)}%</p>
                  <p className="num text-xs text-muted">{formatUsdc(m.claimable)} unclaimed</p>
                </div>
                {!isMe && m.claimable > 0n && (
                  <Button
                    variant="ghost"
                    className="min-h-9 px-3 text-xs"
                    loading={busy === `pay-${m.address}`}
                    title="Anyone can trigger this payout. Funds always go to the member."
                    onClick={() =>
                      run(`pay-${m.address}`, { address: vault.address, abi: splitVaultAbi, functionName: 'claimFor', args: [m.address] }, 'Payout sent to member')
                    }
                  >
                    Send payout
                  </Button>
                )}
              </div>
            </li>
          )
        })}
      </ul>
    </Card>
  )
}

function PayLinkCard({ vault }: { vault: VaultData }) {
  const [link, setLink] = useState<string>()
  useEffect(() => {
    let live = true
    void buildShareLink(`/pay/${vault.address}`).then((url) => live && setLink(url))
    return () => {
      live = false
    }
  }, [vault.address])
  return (
    <Card>
      <SectionTitle>Get paid</SectionTitle>
      <p className="text-sm text-ink-soft">Send customers this link, or have them transfer USDC on Arc straight to the vault address.</p>
      <div className="mt-3 flex items-center gap-2 rounded-2xl bg-white/80 p-3">
        <Link2 className="size-4 shrink-0 text-muted" aria-hidden />
        <span className="min-w-0 flex-1 truncate font-mono text-xs">{link ?? 'Preparing link...'}</span>
        <CopyButton value={link ?? ''} disabled={!link} />
      </div>
      <div className="mt-2 flex items-center gap-2 rounded-2xl bg-white/80 p-3">
        <span className="min-w-0 flex-1 truncate font-mono text-xs">{vault.address}</span>
        <CopyButton value={vault.address} label="Copy address" />
      </div>
      <Link to={`/pay/${vault.address}`} className="mt-3 inline-flex items-center gap-1 text-sm font-semibold text-accent">
        Open payment page <ArrowUpRight className="size-4" aria-hidden />
      </Link>
    </Card>
  )
}

export default function VaultPage() {
  const params = useParams()
  const address = params.address && isAddress(params.address) ? params.address : undefined
  const { address: me } = useAccount()
  const { vault, isLoading, isError } = useVault(address)

  if (!address) return <Card>That is not a valid vault address.</Card>
  if (isLoading) return <p className="px-1 text-sm text-muted">Loading vault...</p>
  if (isError || !vault) return <Card>Could not read this vault on Arc Testnet. Check the address and your network.</Card>

  const lock = LOCK_MODES[vault.lockMode]

  return (
    <div className="space-y-4">
      <div className="px-1">
        <div className="flex flex-wrap items-center gap-2">
          <Badge tone="accent">{lock?.label ?? 'Vault'}</Badge>
          <Badge>Fee {vault.feeBps / 100}%</Badge>
        </div>
        <h1 className="mt-2 font-display text-3xl font-bold tracking-tight">{vault.name}</h1>
        <p className="mt-1 flex items-center gap-2 text-sm text-muted">
          <AddressLink address={vault.address} /> created by <AddressLink address={vault.creator} you={me?.toLowerCase() === vault.creator.toLowerCase()} />
        </p>
      </div>

      <div className="grid gap-4 lg:grid-cols-[1.1fr_1fr]">
        <div className="space-y-4">
          <ClaimCard vault={vault} />
          <div className="grid grid-cols-2 gap-3">
            <Stat label="Total received" value={`${formatUsdc(vault.totalReceived)} USDC`} />
            <Stat label="Paid out" value={`${formatUsdc(vault.totalPaidOut)} USDC`} />
          </div>
          {vault.waterfallCap > 0n && <WaterfallCard vault={vault} />}
          <MembersCard vault={vault} me={me} />
        </div>
        <div className="space-y-4">
          <PayLinkCard vault={vault} />
          <Governance vault={vault} me={me} />
        </div>
      </div>
    </div>
  )
}
