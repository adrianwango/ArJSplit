import { Plus, Trash2 } from 'lucide-react'
import type { Address } from 'viem'
import { Button, Input } from './ui'
import { evenSplit, isAddress, percentToBps } from '@/lib/format'

export type Row = { id: number; address: string; percent: string }

let nextId = 1
export const newRow = (address = '', percent = ''): Row => ({ id: nextId++, address, percent })

export const MAX_RECIPIENTS = 20

export type ParsedSplit = { accounts: Address[]; bps: number[]; total: number; error: string | null }

/** Validates rows exactly like the contract does, so the user sees the problem before signing. */
export function parseRows(rows: Row[]): ParsedSplit {
  const accounts: Address[] = []
  const bps: number[] = []
  let total = 0
  let error: string | null = null
  const seen = new Set<string>()
  for (const [i, row] of rows.entries()) {
    const value = percentToBps(row.percent)
    if (!isAddress(row.address)) error ??= `Recipient ${i + 1} needs a valid wallet address.`
    else if (seen.has(row.address.toLowerCase())) error ??= `Recipient ${i + 1} is a duplicate.`
    else seen.add(row.address.toLowerCase())
    if (value === undefined || value === 0) error ??= `Recipient ${i + 1} needs a share above 0%.`
    if (isAddress(row.address)) accounts.push(row.address)
    bps.push(value ?? 0)
    total += value ?? 0
  }
  if (rows.length === 0) error ??= 'Add at least one recipient.'
  if (!error && total !== 10_000) error = `Shares add up to ${(total / 100).toFixed(2)}%. They must total exactly 100%.`
  return { accounts, bps, total, error }
}

export function RecipientEditor({
  rows,
  onChange,
  selfAddress,
}: {
  rows: Row[]
  onChange: (rows: Row[]) => void
  selfAddress?: string
}) {
  const parsed = parseRows(rows)
  const update = (id: number, patch: Partial<Row>) => onChange(rows.map((r) => (r.id === id ? { ...r, ...patch } : r)))
  const splitEvenly = () => {
    const shares = evenSplit(rows.length)
    onChange(rows.map((r, i) => ({ ...r, percent: (shares[i] / 100).toFixed(2).replace(/\.00$/, '') })))
  }
  const totalPercent = parsed.total / 100
  const complete = parsed.total === 10_000

  return (
    <div>
      <ul className="space-y-2">
        {rows.map((row, i) => (
          <li key={row.id} className="grid grid-cols-[1fr_92px_44px] items-center gap-2">
            <Input
              aria-label={`Recipient ${i + 1} wallet address`}
              placeholder="0x... wallet address"
              value={row.address}
              invalid={row.address !== '' && !isAddress(row.address)}
              onChange={(e) => update(row.id, { address: e.target.value.trim() })}
              className="font-mono text-xs"
            />
            <div className="relative">
              <Input
                aria-label={`Recipient ${i + 1} share in percent`}
                inputMode="decimal"
                placeholder="0"
                value={row.percent}
                invalid={row.percent !== '' && percentToBps(row.percent) === undefined}
                onChange={(e) => update(row.id, { percent: e.target.value })}
                className="num pr-7 text-right"
              />
              <span className="pointer-events-none absolute right-3 top-1/2 -translate-y-1/2 text-xs text-muted">%</span>
            </div>
            <button
              type="button"
              aria-label={`Remove recipient ${i + 1}`}
              disabled={rows.length <= 1}
              onClick={() => onChange(rows.filter((r) => r.id !== row.id))}
              className="grid size-11 place-items-center rounded-full text-muted hover:bg-bad-soft hover:text-bad disabled:opacity-30"
            >
              <Trash2 className="size-4" aria-hidden />
            </button>
          </li>
        ))}
      </ul>

      <div className="mt-3 flex flex-wrap items-center gap-2">
        <Button
          type="button"
          variant="ghost"
          disabled={rows.length >= MAX_RECIPIENTS}
          onClick={() => onChange([...rows, newRow()])}
        >
          <Plus className="size-4" aria-hidden /> Add recipient
        </Button>
        {selfAddress && !rows.some((r) => r.address.toLowerCase() === selfAddress.toLowerCase()) && (
          <Button type="button" variant="ghost" onClick={() => onChange([...rows, newRow(selfAddress)])}>
            Add my wallet
          </Button>
        )}
        <Button type="button" variant="ghost" onClick={splitEvenly}>
          Split evenly
        </Button>
        <span
          className={`num ml-auto rounded-full px-3 py-1 text-xs font-semibold ${complete ? 'bg-good-soft text-good' : 'bg-warn-soft text-warn'}`}
          aria-live="polite"
        >
          {totalPercent.toFixed(2)}% / 100%
        </span>
      </div>
      {parsed.error && rows.some((r) => r.address || r.percent) && <p className="mt-2 text-xs text-bad">{parsed.error}</p>}
    </div>
  )
}
