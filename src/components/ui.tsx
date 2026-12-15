import { useState, type ButtonHTMLAttributes, type InputHTMLAttributes, type ReactNode } from 'react'
import { Check, Copy, ExternalLink, Loader2 } from 'lucide-react'
import clsx from 'clsx'
import { explorerAddress } from '@/lib/arc'
import { shortAddress } from '@/lib/format'

export function Card({ children, className }: { children: ReactNode; className?: string }) {
  return (
    <section className={clsx('glass rounded-3xl border border-line p-5 shadow-[0_1px_0_rgba(11,27,58,0.04)] sm:p-6', className)}>
      {children}
    </section>
  )
}

export function SectionTitle({ children, aside }: { children: ReactNode; aside?: ReactNode }) {
  return (
    <div className="mb-4 flex items-center justify-between gap-3">
      <h2 className="text-lg font-semibold tracking-tight">{children}</h2>
      {aside}
    </div>
  )
}

type Variant = 'primary' | 'secondary' | 'ghost' | 'danger'

export function Button({
  variant = 'primary',
  loading,
  className,
  children,
  disabled,
  ...rest
}: ButtonHTMLAttributes<HTMLButtonElement> & { variant?: Variant; loading?: boolean }) {
  const styles: Record<Variant, string> = {
    primary: 'bg-ink text-white hover:bg-[#16295a] disabled:bg-ink/40',
    secondary: 'bg-accent-soft text-accent hover:bg-[#d8e3fb] disabled:opacity-50',
    ghost: 'border border-line bg-transparent text-ink hover:bg-white disabled:opacity-50',
    danger: 'bg-bad-soft text-bad hover:bg-[#fbd9d5] disabled:opacity-50',
  }
  return (
    <button
      {...rest}
      disabled={disabled || loading}
      className={clsx(
        'inline-flex min-h-11 items-center justify-center gap-2 rounded-full px-5 text-sm font-semibold transition-colors focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent disabled:cursor-not-allowed',
        styles[variant],
        className,
      )}
    >
      {loading && <Loader2 className="size-4 animate-spin" aria-hidden />}
      {children}
    </button>
  )
}

export function Input({ className, invalid, ...rest }: InputHTMLAttributes<HTMLInputElement> & { invalid?: boolean }) {
  return (
    <input
      {...rest}
      className={clsx(
        'min-h-11 w-full rounded-2xl border bg-white/80 px-4 text-sm outline-none transition-colors placeholder:text-muted/70 focus:border-accent',
        invalid ? 'border-bad' : 'border-line',
        className,
      )}
    />
  )
}

export function Label({ children, hint }: { children: ReactNode; hint?: string }) {
  return (
    <span className="mb-1.5 flex items-baseline justify-between text-xs font-semibold uppercase tracking-[0.08em] text-muted">
      <span>{children}</span>
      {hint && <span className="font-normal normal-case tracking-normal">{hint}</span>}
    </span>
  )
}

export function Badge({ children, tone = 'neutral' }: { children: ReactNode; tone?: 'neutral' | 'good' | 'warn' | 'accent' }) {
  const tones = {
    neutral: 'bg-ink/5 text-ink-soft',
    good: 'bg-good-soft text-good',
    warn: 'bg-warn-soft text-warn',
    accent: 'bg-accent-soft text-accent',
  }
  return <span className={clsx('inline-flex items-center rounded-full px-2.5 py-1 text-xs font-semibold', tones[tone])}>{children}</span>
}

export function Stat({ label, value, sub }: { label: string; value: ReactNode; sub?: ReactNode }) {
  return (
    <div className="rounded-2xl bg-white/70 p-4">
      <p className="text-xs font-semibold uppercase tracking-[0.08em] text-muted">{label}</p>
      <p className="num mt-1 font-display text-xl font-semibold">{value}</p>
      {sub && <p className="mt-0.5 text-xs text-muted">{sub}</p>}
    </div>
  )
}

export function CopyButton({ value, label = 'Copy', disabled }: { value: string; label?: string; disabled?: boolean }) {
  const [done, setDone] = useState(false)
  return (
    <Button
      variant="ghost"
      disabled={disabled}
      onClick={async () => {
        await navigator.clipboard.writeText(value)
        setDone(true)
        setTimeout(() => setDone(false), 1500)
      }}
    >
      {done ? <Check className="size-4" aria-hidden /> : <Copy className="size-4" aria-hidden />}
      {done ? 'Copied' : label}
    </Button>
  )
}

export function AddressLink({ address, you }: { address: string; you?: boolean }) {
  return (
    <a
      href={explorerAddress(address)}
      target="_blank"
      rel="noopener noreferrer"
      className="inline-flex items-center gap-1 font-mono text-xs text-ink-soft hover:text-accent"
      title={address}
    >
      {shortAddress(address)}
      {you && <Badge tone="accent">You</Badge>}
      <ExternalLink className="size-3" aria-hidden />
    </a>
  )
}
