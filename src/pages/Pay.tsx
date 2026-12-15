import { useState } from 'react'
import { Link, useParams } from 'react-router-dom'
import { useAccount } from 'wagmi'
import { erc20Abi, isAddress } from 'viem'
import { ConnectKitButton } from 'connectkit'
import { TokenUSDC } from '@web3icons/react'
import { AddressLink, Button, Card, Input, Label } from '@/components/ui'
import { useUsdcBalance, useVault } from '@/hooks/useVault'
import { useTx } from '@/hooks/useTx'
import { FAUCET_URL, USDC_ADDRESS } from '@/lib/arc'
import { bpsToPercent, formatUsdc, parseUsdc } from '@/lib/format'

const QUICK = ['10', '50', '100', '500']

/** Hosted payment page: a customer pays USDC straight into the vault. */
export default function Pay() {
  const params = useParams()
  const vaultAddress = params.address && isAddress(params.address) ? params.address : undefined
  const { address, isConnected } = useAccount()
  const { vault, isLoading, isError } = useVault(vaultAddress)
  const balance = useUsdcBalance(address)
  const { run, busy } = useTx()
  const [amount, setAmount] = useState('')
  const [paid, setPaid] = useState<string>()

  if (!vaultAddress) return <Card>That is not a valid payment link.</Card>
  if (isLoading) return <p className="px-1 text-sm text-muted">Loading payment details...</p>
  if (isError || !vault) return <Card>Could not find this vault on Arc Testnet.</Card>

  const raw = parseUsdc(amount)
  const bal = balance.data
  const insufficient = raw !== undefined && bal !== undefined && raw > bal
  const invalid = amount !== '' && (raw === undefined || raw === 0n)

  const pay = async () => {
    if (!raw || raw === 0n) return
    const receipt = await run(
      'pay',
      { address: USDC_ADDRESS, abi: erc20Abi, functionName: 'transfer', args: [vaultAddress, raw] },
      'Payment sent',
    )
    if (receipt) {
      setPaid(amount)
      setAmount('')
    }
  }

  return (
    <div className="mx-auto max-w-md space-y-4">
      <Card className="text-center">
        <p className="text-xs font-semibold uppercase tracking-[0.1em] text-muted">Pay</p>
        <h1 className="mt-1 font-display text-3xl font-bold tracking-tight">{vault.name}</h1>
        <p className="mt-2 text-sm text-ink-soft">
          Split between {vault.recipientCount} {vault.recipientCount === 1 ? 'member' : 'members'} automatically.
        </p>
        <ul className="mt-3 flex flex-wrap justify-center gap-1.5">
          {vault.members.map((m) => (
            <li key={m.address} className="rounded-full bg-ink/5 px-2.5 py-1 font-mono text-xs text-ink-soft">
              {m.address.slice(0, 6)}...{m.address.slice(-4)} <span className="num font-sans font-semibold">{bpsToPercent(m.bps)}%</span>
            </li>
          ))}
        </ul>
      </Card>

      <Card>
        {paid ? (
          <div className="text-center" role="status">
            <p className="font-display text-2xl font-bold">Payment sent</p>
            <p className="num mt-1 text-ink-soft">{paid} USDC is now in the vault.</p>
            <Button variant="ghost" className="mt-4" onClick={() => setPaid(undefined)}>
              Send another payment
            </Button>
          </div>
        ) : (
          <>
            <label className="block">
              <Label hint={isConnected && bal !== undefined ? `Balance ${formatUsdc(bal)} USDC` : undefined}>Amount</Label>
              <div className="relative">
                <Input
                  inputMode="decimal"
                  placeholder="0.00"
                  value={amount}
                  invalid={invalid || insufficient}
                  onChange={(e) => setAmount(e.target.value)}
                  className="num h-16 pr-24 font-display text-3xl font-semibold"
                />
                <span className="pointer-events-none absolute right-4 top-1/2 flex -translate-y-1/2 items-center gap-1.5 text-sm font-semibold">
                  <TokenUSDC variant="branded" size={20} /> USDC
                </span>
              </div>
            </label>
            <div className="mt-3 flex flex-wrap gap-2">
              {QUICK.map((q) => (
                <Button key={q} variant="ghost" className="min-h-9 px-4" onClick={() => setAmount(q)}>
                  {q}
                </Button>
              ))}
            </div>
            {insufficient && (
              <p className="mt-3 text-xs text-bad">
                Not enough USDC. Get test USDC from{' '}
                <a className="underline" href={FAUCET_URL} target="_blank" rel="noopener noreferrer">
                  the Circle faucet
                </a>
                .
              </p>
            )}
            <div className="mt-5">
              {!isConnected ? (
                <ConnectKitButton.Custom>
                  {({ show }) => (
                    <Button className="w-full" onClick={show}>
                      Connect wallet to pay
                    </Button>
                  )}
                </ConnectKitButton.Custom>
              ) : (
                <Button className="w-full" disabled={!raw || invalid || insufficient} loading={busy === 'pay'} onClick={pay}>
                  {busy === 'pay' ? 'Sending...' : `Pay ${amount || ''} USDC`}
                </Button>
              )}
            </div>
          </>
        )}
      </Card>

      <p className="flex items-center justify-center gap-2 text-center text-xs text-muted">
        Vault <AddressLink address={vault.address} /> ·{' '}
        <Link to={`/vault/${vault.address}`} className="font-semibold text-accent">
          View vault
        </Link>
      </p>
    </div>
  )
}
