import { formatUnits, parseUnits, isAddress } from 'viem'
import { USDC_DECIMALS } from './arc'

export const shortAddress = (addr: string) => `${addr.slice(0, 6)}...${addr.slice(-4)}`

/** Formats a 6-decimal USDC base-unit amount, e.g. 1234500000n -> "1,234.50". */
export function formatUsdc(raw: bigint | undefined, maxFraction = 2): string {
  if (raw === undefined) return '0.00'
  const value = Number(formatUnits(raw, USDC_DECIMALS))
  return value.toLocaleString('en-US', {
    minimumFractionDigits: 2,
    maximumFractionDigits: maxFraction,
  })
}

/** Exact decimal string (no rounding), for tooltips and precise displays. */
export const formatUsdcExact = (raw: bigint) => formatUnits(raw, USDC_DECIMALS)

/** Parses user input into USDC base units; returns undefined when invalid. */
export function parseUsdc(input: string): bigint | undefined {
  const trimmed = input.trim()
  if (!/^\d*\.?\d{0,6}$/.test(trimmed) || trimmed === '' || trimmed === '.') return undefined
  try {
    return parseUnits(trimmed, USDC_DECIMALS)
  } catch {
    return undefined
  }
}

/** Basis points -> percent string ("33.34"). */
export const bpsToPercent = (bps: number) => (bps / 100).toFixed(2).replace(/\.00$/, '')

/** Percent string -> integer basis points; undefined when not a valid 0-100 value with <=2 decimals. */
export function percentToBps(input: string): number | undefined {
  const t = input.trim()
  if (!/^\d{1,3}(\.\d{1,2})?$/.test(t)) return undefined
  const bps = Math.round(parseFloat(t) * 100)
  return bps >= 0 && bps <= 10_000 ? bps : undefined
}

/** Splits 10,000 bps across n recipients; the remainder goes to the last one (3333/3333/3334). */
export function evenSplit(n: number): number[] {
  if (n <= 0) return []
  const base = Math.floor(10_000 / n)
  const out = Array<number>(n).fill(base)
  out[n - 1] += 10_000 - base * n
  return out
}

export { isAddress }

/** Maps a thrown wallet/RPC error to a short, human message. Returns null when the user simply cancelled. */
export function parseTxError(error: unknown): string | null {
  const err = error as { shortMessage?: string; message?: string; code?: number; cause?: { code?: number } }
  const message = (err?.shortMessage ?? err?.message ?? '').toLowerCase()
  if (err?.code === 4001 || err?.cause?.code === 4001 || message.includes('user rejected') || message.includes('user denied')) {
    return null
  }
  const known: Array<[string, string]> = [
    ['nothingtoclaim', 'Nothing to claim yet.'],
    ['notrecipient', 'Only vault members can do this.'],
    ['splitlocked', 'This vault is immutable. Ratios cannot change.'],
    ['alreadyapproved', 'You already approved this proposal.'],
    ['insufficientapprovals', 'Not enough approvals yet.'],
    ['staleproposal', 'This proposal is out of date after a ratio change.'],
    ['invalidsharetotal', 'Shares must add up to exactly 100%.'],
    ['duplicaterecipient', 'Each recipient can only appear once.'],
    ['insufficient funds', 'Not enough USDC to pay for this transaction.'],
    ['exceeds balance', 'Not enough USDC balance.'],
  ]
  for (const [needle, text] of known) if (message.includes(needle)) return text
  if (message.includes('reverted')) return 'The transaction was rejected by the contract.'
  if (message.includes('network') || message.includes('timeout')) return 'Network issue. Please try again.'
  return 'Something went wrong. Please try again.'
}
