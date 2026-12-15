import { Link, NavLink, Route, Routes } from 'react-router-dom'
import { ConnectKitButton } from 'connectkit'
import { useAccount, useSwitchChain } from 'wagmi'
import { Split } from 'lucide-react'
import Home from '@/pages/Home'
import Create from '@/pages/Create'
import VaultPage from '@/pages/VaultPage'
import Pay from '@/pages/Pay'
import { Button } from '@/components/ui'
import { CHAIN, CHAIN_ID } from '@/lib/arc'

function WrongNetwork() {
  const { isConnected, chainId } = useAccount()
  const { switchChain, isPending } = useSwitchChain()
  if (!isConnected || chainId === CHAIN_ID) return null
  return (
    <div className="bg-warn-soft px-4 py-2 text-center text-sm text-warn">
      Your wallet is on another network.{' '}
      <Button variant="ghost" className="ml-2 min-h-9 px-3" loading={isPending} onClick={() => switchChain({ chainId: CHAIN_ID })}>
        Switch to {CHAIN.name}
      </Button>
    </div>
  )
}

const navClass = ({ isActive }: { isActive: boolean }) =>
  `rounded-full px-4 py-2 text-sm font-semibold transition-colors ${isActive ? 'bg-ink text-white' : 'text-ink-soft hover:bg-white'}`

export default function App() {
  return (
    <div className="min-h-dvh">
      <WrongNetwork />
      <header className="mx-auto flex max-w-5xl items-center justify-between gap-3 px-4 py-4">
        <Link to="/" className="flex items-center gap-2 font-display text-xl font-bold tracking-tight">
          <span className="grid size-9 place-items-center rounded-xl bg-ink text-white">
            <Split className="size-5" aria-hidden />
          </span>
          ArcSplit
        </Link>
        <nav className="hidden items-center gap-1 sm:flex" aria-label="Main">
          <NavLink to="/" end className={navClass}>
            Dashboard
          </NavLink>
          <NavLink to="/create" className={navClass}>
            New vault
          </NavLink>
        </nav>
        <ConnectKitButton />
      </header>
      <nav className="mx-auto flex max-w-5xl gap-1 px-4 pb-2 sm:hidden" aria-label="Main mobile">
        <NavLink to="/" end className={navClass}>
          Dashboard
        </NavLink>
        <NavLink to="/create" className={navClass}>
          New vault
        </NavLink>
      </nav>
      <main className="mx-auto max-w-5xl px-4 pb-24 pt-4">
        <Routes>
          <Route path="/" element={<Home />} />
          <Route path="/create" element={<Create />} />
          <Route path="/vault/:address" element={<VaultPage />} />
          <Route path="/pay/:address" element={<Pay />} />
          <Route path="*" element={<Home />} />
        </Routes>
      </main>
    </div>
  )
}
