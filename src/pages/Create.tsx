import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useAccount } from 'wagmi'
import { parseEventLogs } from 'viem'
import { ConnectKitButton } from 'connectkit'
import { toast } from 'sonner'
import { arcSplitFactoryAbi } from '@/abi/ArcSplitFactory'
import { Button, Card, Input, Label, SectionTitle } from '@/components/ui'
import { RecipientEditor, newRow, parseRows, type Row } from '@/components/RecipientEditor'
import { useTx } from '@/hooks/useTx'
import { FACTORY_ADDRESS, LOCK_MODES } from '@/lib/arc'
import { isAddress, parseUsdc } from '@/lib/format'

export default function Create() {
  const { address, isConnected } = useAccount()
  const navigate = useNavigate()
  const { run, busy } = useTx()

  const [name, setName] = useState('')
  const [rows, setRows] = useState<Row[]>(() => [newRow(), newRow()])
  const [waterfallOn, setWaterfallOn] = useState(false)
  const [cap, setCap] = useState('')
  const [treasury, setTreasury] = useState('')
  const [lockMode, setLockMode] = useState(1)

  const split = parseRows(rows)
  const capRaw = waterfallOn ? parseUsdc(cap) : 0n
  const treasuryValue = treasury || address || ''
  const problem =
    !name.trim()
      ? 'Give the vault a name.'
      : name.length > 64
        ? 'Keep the name under 64 characters.'
        : split.error ??
          (waterfallOn && (capRaw === undefined || capRaw === 0n)
            ? 'Enter a recovery amount above 0.'
            : waterfallOn && !isAddress(treasuryValue)
              ? 'Enter a valid treasury address.'
              : null)

  const submit = async () => {
    if (!FACTORY_ADDRESS || problem || capRaw === undefined) return
    const receipt = await run(
      'create',
      {
        address: FACTORY_ADDRESS,
        abi: arcSplitFactoryAbi,
        functionName: 'createVault',
        args: [
          name.trim(),
          split.accounts,
          split.bps,
          waterfallOn && isAddress(treasuryValue) ? treasuryValue : '0x0000000000000000000000000000000000000000',
          capRaw,
          lockMode,
        ],
      },
      'Vault created',
    )
    if (!receipt) return
    const created = parseEventLogs({ abi: arcSplitFactoryAbi, logs: receipt.logs, eventName: 'VaultCreated' })[0]
    if (created) navigate(`/vault/${created.args.vault}`)
    else toast.error('Vault created, but its address could not be read. Check your dashboard.')
  }

  return (
    <div className="mx-auto max-w-2xl space-y-4">
      <div className="px-1">
        <h1 className="font-display text-3xl font-bold tracking-tight">Create a split vault</h1>
        <p className="mt-1 text-ink-soft">
          Anyone can send USDC to the vault. Each member claims their share whenever they like.
        </p>
      </div>

      {!FACTORY_ADDRESS && (
        <Card className="border-warn/30 bg-warn-soft/60">
          <p className="text-sm text-warn">
            ArcSplit is not configured yet. Set <code className="font-mono">VITE_ARCSPLIT_FACTORY</code> to the deployed factory address and restart the dev server.
          </p>
        </Card>
      )}

      <Card>
        <SectionTitle>Vault</SectionTitle>
        <label className="block">
          <Label hint={`${name.length}/64`}>Name</Label>
          <Input placeholder="Studio revenue" value={name} maxLength={64} onChange={(e) => setName(e.target.value)} />
        </label>
      </Card>

      <Card>
        <SectionTitle>Recipients and shares</SectionTitle>
        <RecipientEditor rows={rows} onChange={setRows} selfAddress={address} />
        <p className="mt-3 text-xs text-muted">
          Shares are stored in basis points (1% = 100) and must total 10,000. Rounding is calculated on cumulative totals, so it never compounds.
        </p>
      </Card>

      <Card>
        <SectionTitle
          aside={
            <label className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-sm font-semibold">
              <input type="checkbox" className="size-4 accent-[#0b1b3a]" checked={waterfallOn} onChange={(e) => setWaterfallOn(e.target.checked)} />
              Recoup costs first
            </label>
          }
        >
          Waterfall
        </SectionTitle>
        {waterfallOn ? (
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="block">
              <Label hint="USDC">One-time recovery</Label>
              <Input inputMode="decimal" placeholder="2000" value={cap} onChange={(e) => setCap(e.target.value)} className="num" />
            </label>
            <label className="block">
              <Label>Treasury address</Label>
              <Input
                placeholder={address ?? '0x...'}
                value={treasury}
                invalid={treasury !== '' && !isAddress(treasury)}
                onChange={(e) => setTreasury(e.target.value.trim())}
                className="font-mono text-xs"
              />
            </label>
            <p className="text-xs text-muted sm:col-span-2">
              The first {cap || '0'} USDC the vault receives goes to the treasury with no protocol fee. Everything after that is split by the shares above.
            </p>
          </div>
        ) : (
          <p className="text-sm text-ink-soft">Every dollar is split by the shares above from the first payment.</p>
        )}
      </Card>

      <Card>
        <SectionTitle>Who can change the split</SectionTitle>
        <div role="radiogroup" aria-label="Lock mode" className="grid gap-2">
          {LOCK_MODES.map((mode) => (
            <label
              key={mode.value}
              className={`flex min-h-11 cursor-pointer items-start gap-3 rounded-2xl border p-3 transition-colors ${lockMode === mode.value ? 'border-ink bg-white' : 'border-line bg-white/50 hover:bg-white'}`}
            >
              <input
                type="radio"
                name="lock"
                className="mt-1 size-4 accent-[#0b1b3a]"
                checked={lockMode === mode.value}
                onChange={() => setLockMode(mode.value)}
              />
              <span>
                <span className="block text-sm font-semibold">{mode.label}</span>
                <span className="block text-xs text-muted">{mode.hint}</span>
              </span>
            </label>
          ))}
        </div>
        {lockMode === 0 && (
          <p className="mt-3 rounded-2xl bg-warn-soft p-3 text-xs text-warn">
            Immutable vaults can never be edited. Double check every address before you create it.
          </p>
        )}
      </Card>

      <Card>
        <dl className="mb-4 grid grid-cols-2 gap-3 text-sm">
          <div>
            <dt className="text-xs text-muted">Protocol fee</dt>
            <dd className="font-semibold">0.5% on member claims</dd>
          </div>
          <div>
            <dt className="text-xs text-muted">Network</dt>
            <dd className="font-semibold">Arc Testnet, gas paid in USDC</dd>
          </div>
        </dl>
        {!isConnected ? (
          <ConnectKitButton.Custom>
            {({ show }) => (
              <Button className="w-full" onClick={show}>
                Connect wallet to continue
              </Button>
            )}
          </ConnectKitButton.Custom>
        ) : (
          <Button className="w-full" loading={busy === 'create'} disabled={Boolean(problem) || !FACTORY_ADDRESS} onClick={submit}>
            {busy === 'create' ? 'Creating vault...' : 'Create vault'}
          </Button>
        )}
        {problem && isConnected && name.trim() !== '' && <p className="mt-2 text-center text-xs text-muted">{problem}</p>}
      </Card>
    </div>
  )
}
