import { useState } from 'react'
import { useReadContracts } from 'wagmi'
import { zeroAddress, type Address } from 'viem'
import { splitVaultAbi } from '@/abi/SplitVault'
import { AddressLink, Badge, Button, Card, Input, Label, SectionTitle } from '@/components/ui'
import { RecipientEditor, newRow, parseRows, type Row } from '@/components/RecipientEditor'
import { useTx } from '@/hooks/useTx'
import type { VaultData } from '@/hooks/useVault'
import { CHAIN_ID } from '@/lib/arc'
import { bpsToPercent, isAddress } from '@/lib/format'

const MAX_SHOWN = 8

function useProposals(vault: VaultData, me: Address | undefined) {
  const first = Math.max(1, vault.proposalCount - MAX_SHOWN + 1)
  const ids = vault.proposalCount === 0 ? [] : Array.from({ length: vault.proposalCount - first + 1 }, (_, i) => vault.proposalCount - i)
  const base = { address: vault.address, abi: splitVaultAbi, chainId: CHAIN_ID } as const
  const query = useReadContracts({
    contracts: ids.flatMap((id) => [
      { ...base, functionName: 'getProposal' as const, args: [BigInt(id)] as const },
      { ...base, functionName: 'hasApproved' as const, args: [BigInt(id), me ?? zeroAddress] as const },
    ]),
    query: { enabled: ids.length > 0, refetchInterval: 6_000 },
  })
  return ids.flatMap((id, i) => {
    const proposal = query.data?.[i * 2]?.result as
      | {
          kind: number
          proposer: Address
          version: number
          executed: boolean
          cancelled: boolean
          approvals: number
          newRecipients: readonly Address[]
          newShares: readonly number[]
          token: Address
          to: Address
        }
      | undefined
    return proposal ? [{ id, proposal, approvedByMe: Boolean(query.data?.[i * 2 + 1]?.result) }] : []
  })
}

function ProposalRow({ vault, me, item }: { vault: VaultData; me?: Address; item: ReturnType<typeof useProposals>[number] }) {
  const { run, busy } = useTx()
  const { id, proposal: p, approvedByMe } = item
  const isRescue = Number(p.kind) === 1
  const needed = !isRescue && vault.lockMode === 2 ? vault.recipientCount : Math.floor(vault.recipientCount / 2) + 1
  const stale = Number(p.version) !== vault.splitVersion
  const pending = !p.executed && !p.cancelled && !stale
  const approvals = Number(p.approvals)
  const call = (functionName: 'approve' | 'execute' | 'cancel', message: string) =>
    run(`${functionName}-${id}`, { address: vault.address, abi: splitVaultAbi, functionName, args: [BigInt(id)] }, message)

  return (
    <li className="rounded-2xl bg-white/70 p-4">
      <div className="flex items-center justify-between gap-2">
        <p className="text-sm font-semibold">
          #{id} {isRescue ? 'Rescue tokens' : 'Change split'}
        </p>
        <Badge tone={p.executed ? 'good' : pending ? 'warn' : 'neutral'}>
          {p.executed ? 'Executed' : p.cancelled ? 'Cancelled' : stale ? 'Out of date' : 'Pending'}
        </Badge>
      </div>
      {isRescue ? (
        <p className="mt-2 text-xs text-ink-soft">
          Send all <AddressLink address={p.token} /> held by the vault to <AddressLink address={p.to} />.
        </p>
      ) : (
        <ul className="mt-2 space-y-1">
          {p.newRecipients.map((who, i) => (
            <li key={who} className="flex items-center justify-between text-xs">
              <AddressLink address={who} you={me?.toLowerCase() === who.toLowerCase()} />
              <span className="num font-semibold">{bpsToPercent(Number(p.newShares[i]))}%</span>
            </li>
          ))}
        </ul>
      )}
      <p className="num mt-2 text-xs text-muted">
        {approvals} of {needed} approvals
      </p>
      {pending && vault.isMember && (
        <div className="mt-3 flex flex-wrap gap-2">
          {!approvedByMe && (
            <Button variant="secondary" className="min-h-9 px-4" loading={busy === `approve-${id}`} onClick={() => call('approve', 'Approved')}>
              Approve
            </Button>
          )}
          <Button className="min-h-9 px-4" disabled={approvals < needed} loading={busy === `execute-${id}`} onClick={() => call('execute', 'Proposal executed')}>
            Execute
          </Button>
          {me?.toLowerCase() === p.proposer.toLowerCase() && (
            <Button variant="danger" className="min-h-9 px-4" loading={busy === `cancel-${id}`} onClick={() => call('cancel', 'Proposal cancelled')}>
              Cancel
            </Button>
          )}
        </div>
      )}
    </li>
  )
}

function ProposeSplit({ vault }: { vault: VaultData }) {
  const { run, busy } = useTx()
  const [open, setOpen] = useState(false)
  const [rows, setRows] = useState<Row[]>([])
  const parsed = parseRows(rows)
  const start = () => {
    setRows(vault.members.map((m) => newRow(m.address, (m.bps / 100).toFixed(2).replace(/\.00$/, ''))))
    setOpen(true)
  }
  if (!open) {
    return (
      <Button variant="ghost" onClick={start}>
        Propose new split
      </Button>
    )
  }
  return (
    <div className="space-y-3 rounded-2xl border border-line bg-white/60 p-4">
      <RecipientEditor rows={rows} onChange={setRows} />
      <p className="text-xs text-muted">
        Unclaimed revenue is settled at the old ratios first. Only new revenue uses the new split.
      </p>
      <div className="flex gap-2">
        <Button
          loading={busy === 'propose-split'}
          disabled={Boolean(parsed.error)}
          onClick={async () => {
            const receipt = await run(
              'propose-split',
              { address: vault.address, abi: splitVaultAbi, functionName: 'proposeSplit', args: [parsed.accounts, parsed.bps] },
              'Proposal created',
            )
            if (receipt) setOpen(false)
          }}
        >
          Submit proposal
        </Button>
        <Button variant="ghost" onClick={() => setOpen(false)}>
          Close
        </Button>
      </div>
    </div>
  )
}

function ProposeRescue({ vault, me }: { vault: VaultData; me?: Address }) {
  const { run, busy } = useTx()
  const [open, setOpen] = useState(false)
  const [token, setToken] = useState('')
  const [to, setTo] = useState('')
  const dest = to || me || ''
  const valid = isAddress(token) && isAddress(dest)
  if (!open) {
    return (
      <Button variant="ghost" onClick={() => setOpen(true)}>
        Rescue a wrong token
      </Button>
    )
  }
  return (
    <div className="space-y-3 rounded-2xl border border-line bg-white/60 p-4">
      <p className="text-xs text-muted">Sent the wrong token to this vault? A majority of members can send it back. USDC itself can never be rescued.</p>
      <label className="block">
        <Label>Token contract</Label>
        <Input className="font-mono text-xs" placeholder="0x..." value={token} invalid={token !== '' && !isAddress(token)} onChange={(e) => setToken(e.target.value.trim())} />
      </label>
      <label className="block">
        <Label>Send to</Label>
        <Input className="font-mono text-xs" placeholder={me ?? '0x...'} value={to} invalid={to !== '' && !isAddress(to)} onChange={(e) => setTo(e.target.value.trim())} />
      </label>
      <div className="flex gap-2">
        <Button
          loading={busy === 'propose-rescue'}
          disabled={!valid}
          onClick={async () => {
            if (!isAddress(token) || !isAddress(dest)) return
            const receipt = await run(
              'propose-rescue',
              { address: vault.address, abi: splitVaultAbi, functionName: 'proposeRescue', args: [token, dest] },
              'Proposal created',
            )
            if (receipt) setOpen(false)
          }}
        >
          Submit proposal
        </Button>
        <Button variant="ghost" onClick={() => setOpen(false)}>
          Close
        </Button>
      </div>
    </div>
  )
}

export function Governance({ vault, me }: { vault: VaultData; me?: Address }) {
  const proposals = useProposals(vault, me)
  const immutable = vault.lockMode === 0
  return (
    <Card>
      <SectionTitle aside={<Badge tone={immutable ? 'warn' : 'accent'}>{immutable ? 'Locked' : 'Multi-sig'}</Badge>}>Governance</SectionTitle>
      <p className="text-sm text-ink-soft">
        {immutable
          ? 'Ratios are locked forever. Members can still approve a rescue for tokens sent by mistake.'
          : vault.lockMode === 2
            ? 'Every member must approve a ratio change.'
            : 'More than half of the members must approve a ratio change.'}
      </p>
      {vault.isMember ? (
        <div className="mt-3 flex flex-col items-start gap-2">
          {!immutable && <ProposeSplit vault={vault} />}
          <ProposeRescue vault={vault} me={me} />
        </div>
      ) : (
        <p className="mt-3 text-xs text-muted">Only members can create or approve proposals.</p>
      )}
      {proposals.length > 0 && (
        <ul className="mt-4 space-y-2" aria-label="Proposals">
          {proposals.map((item) => (
            <ProposalRow key={item.id} vault={vault} me={me} item={item} />
          ))}
        </ul>
      )}
    </Card>
  )
}
