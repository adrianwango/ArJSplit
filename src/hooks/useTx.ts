import { useCallback, useState } from 'react'
import type { Abi, Address } from 'viem'
import { useAccount, usePublicClient, useSwitchChain, useWriteContract } from 'wagmi'
import { useQueryClient } from '@tanstack/react-query'
import { toast } from 'sonner'
import { CHAIN_ID, explorerTx } from '@/lib/arc'
import { parseTxError } from '@/lib/format'

type WriteParams = { address: Address; abi: Abi; functionName: string; args?: readonly unknown[] }

/**
 * Sends one contract write end to end: switches to Arc Testnet if needed, asks the wallet to sign,
 * waits for the real receipt, reports the outcome, and refreshes every on-screen read.
 */
export function useTx() {
  const { chainId, isConnected } = useAccount()
  const { switchChainAsync } = useSwitchChain()
  const { writeContractAsync } = useWriteContract()
  const publicClient = usePublicClient({ chainId: CHAIN_ID })
  const queryClient = useQueryClient()
  const [busy, setBusy] = useState<string | null>(null)

  const run = useCallback(
    async (label: string, params: WriteParams, successMessage?: string) => {
      if (!isConnected) {
        toast.error('Connect your wallet first.')
        return undefined
      }
      if (!publicClient) return undefined
      setBusy(label)
      try {
        if (chainId !== CHAIN_ID) await switchChainAsync({ chainId: CHAIN_ID })
        const hash = await writeContractAsync({ ...params, chainId: CHAIN_ID } as Parameters<typeof writeContractAsync>[0])
        const toastId = toast.loading('Waiting for confirmation...')
        const receipt = await publicClient.waitForTransactionReceipt({ hash })
        if (receipt.status !== 'success') {
          toast.error('The transaction reverted onchain.', { id: toastId })
          return undefined
        }
        toast.success(successMessage ?? 'Confirmed', {
          id: toastId,
          action: { label: 'View', onClick: () => window.open(explorerTx(hash), '_blank', 'noopener,noreferrer') },
        })
        await queryClient.invalidateQueries()
        return receipt
      } catch (error) {
        const message = parseTxError(error)
        if (message) toast.error(message)
        return undefined
      } finally {
        setBusy(null)
      }
    },
    [chainId, isConnected, publicClient, queryClient, switchChainAsync, writeContractAsync],
  )

  return { run, busy }
}
