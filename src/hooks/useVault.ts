import { useAccount, useReadContract, useReadContracts } from 'wagmi'
import { erc20Abi, zeroAddress, type Address } from 'viem'
import { splitVaultAbi } from '@/abi/SplitVault'
import { arcSplitFactoryAbi } from '@/abi/ArcSplitFactory'
import { CHAIN_ID, FACTORY_ADDRESS, USDC_ADDRESS } from '@/lib/arc'

const POLL = { refetchInterval: 5_000 }

export type VaultData = NonNullable<ReturnType<typeof useVault>['vault']>

/** Everything the vault screens need, in one multicall that refreshes every few seconds. */
export function useVault(address: Address | undefined) {
  const { address: account } = useAccount()
  const base = { address: address ?? zeroAddress, abi: splitVaultAbi, chainId: CHAIN_ID } as const
  const me = account ?? zeroAddress

  const query = useReadContracts({
    contracts: [
      { ...base, functionName: 'summary' },
      { ...base, functionName: 'getRecipients' },
      { ...base, functionName: 'pendingFees' },
      { ...base, functionName: 'distributable' },
      { ...base, functionName: 'waterfallDue' },
      { ...base, functionName: 'proposalCount' },
      { ...base, functionName: 'claimable', args: [me] },
      { ...base, functionName: 'claimableNet', args: [me] },
      { ...base, functionName: 'isRecipient', args: [me] },
    ],
    query: { enabled: Boolean(address), ...POLL },
  })

  const d = query.data
  const summary = d?.[0]?.result
  const recipients = d?.[1]?.result

  const vault =
    address && summary && recipients
      ? {
          address,
          name: summary[0],
          creator: summary[1],
          treasury: summary[2],
          waterfallCap: summary[3],
          waterfallReleased: summary[4],
          lockMode: Number(summary[5]),
          feeBps: Number(summary[6]),
          totalReceived: summary[7],
          totalPaidOut: summary[8],
          splitVersion: Number(summary[9]),
          recipientCount: Number(summary[10]),
          members: recipients[0].map((who, i) => ({
            address: who,
            bps: Number(recipients[1][i]),
            claimedGross: recipients[2][i],
            claimable: recipients[3][i],
          })),
          pendingFees: d?.[2]?.result ?? 0n,
          distributable: d?.[3]?.result ?? 0n,
          waterfallDue: d?.[4]?.result ?? 0n,
          proposalCount: Number(d?.[5]?.result ?? 0n),
          myClaimable: d?.[6]?.result ?? 0n,
          myClaimableNet: d?.[7]?.result ?? 0n,
          isMember: Boolean(d?.[8]?.result),
        }
      : undefined

  return { vault, isLoading: query.isLoading, isError: query.isError || (!query.isLoading && !vault) }
}

export function useUsdcBalance(account: Address | undefined) {
  return useReadContract({
    address: USDC_ADDRESS,
    abi: erc20Abi,
    functionName: 'balanceOf',
    args: [account ?? zeroAddress],
    chainId: CHAIN_ID,
    query: { enabled: Boolean(account), ...POLL },
  })
}

/** Vaults the account created or belongs to, newest first. Needs no log scanning: the factory indexes members. */
export function useMyVaults(account: Address | undefined) {
  const base = { address: FACTORY_ADDRESS ?? zeroAddress, abi: arcSplitFactoryAbi, chainId: CHAIN_ID } as const
  const query = useReadContracts({
    contracts: [
      { ...base, functionName: 'getVaultsByCreator', args: [account ?? zeroAddress] },
      { ...base, functionName: 'getVaultsOfMember', args: [account ?? zeroAddress] },
    ],
    query: { enabled: Boolean(account && FACTORY_ADDRESS), ...POLL },
  })
  const created = query.data?.[0]?.result ?? []
  const member = query.data?.[1]?.result ?? []
  const all = Array.from(new Set([...created, ...member].map((v) => v.toLowerCase()))).reverse() as Address[]
  const createdSet = new Set(created.map((v) => v.toLowerCase()))
  return { vaults: all, createdSet, isLoading: query.isLoading }
}
