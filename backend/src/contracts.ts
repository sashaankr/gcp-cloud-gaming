import rates from '../../powershell/GamingRates.json' with { type: 'json' }

export const scenarios = ['success', 'capacity', 'unexpected', 'fallback-cleanup', 'cleanup'] as const
export type Scenario = typeof scenarios[number]
export type Region = 'Singapore' | 'Taiwan'
export type Configuration = {
  machine: 'g2-standard-4' | 'g2-standard-8'
  region: Region
  minutes: number
  streaming: boolean
  project: string
  scenario: Scenario
}
export const defaults: Configuration = {
  machine: 'g2-standard-4', region: 'Singapore', minutes: 60,
  streaming: false, project: '', scenario: 'success',
}
export type Phase = 'idle' | 'review' | 'planning' | 'deploying' | 'fallback-cleanup' | 'installing' |
  'awaiting-setup' | 'ready' | 'cleaning' | 'clean' | 'cleanup-failed'
export type Plan = { id: string; hash: string; text: string; approved: boolean }
export type CredentialState = 'pending' | 'ready' | 'retry' | 'blocked' | 'unavailable'
export type WindowsCredentials = { username: string; password: string; instance: string; expiry: string }
export type Activity = { at: number; text: string }
export type Entry = {
  id: string; configuration: Configuration; region: Region; startedAt: number | null
  endedAt: number; vmEndedAt?: number | null; cost: number | null; outcome: 'completed' | 'deployment failed'; cleanup: 'verified'; mode?: 'simulation' | 'live'
}
export type Snapshot = {
  mode?: 'simulation' | 'live'; notice?: string | null; instance?: string | null; cloudZone?: string | null
  credentialsApproved?: boolean; credentialState?: CredentialState; vmEndedAt?: number | null
  provisioning?: string; guest?: string; checks?: Record<string, boolean>
  phase: Phase; configuration: Configuration; revision: number; plan: Plan | null; region: Region
  startedAt: number | null; deadline: number | null; nextAt: number | null
  fallback: boolean; failedDeployment: boolean; cleanupAttempts: number
  events: Activity[]; history: Entry[]; connection: 'disconnected' | 'rdp' | 'moonlight'
}
export function zone(region: Region) { return region === 'Singapore' ? 'asia-southeast1-c' : 'asia-east1-b' }
export function alternate(region: Region): Region { return region === 'Singapore' ? 'Taiwan' : 'Singapore' }
export function estimatedCost(config: Configuration, region = config.region, minutes = config.minutes) {
  const rate = rates.regions[region]
  const large = config.machine === 'g2-standard-8'
  const compute = (large ? rate.large + rates.windowsLargeHourly : rate.small + rates.windowsSmallHourly)
  const hourly = compute + rates.workstationAndIPv4Hourly + rates.bootDiskGiB * rate.diskPerGiBMonth / rates.hoursPerMonth
  return Math.round(Math.max(0, minutes) * hourly / 60 * 100) / 100
}
export function estimatedEgress(config: Configuration) {
  const mbps = config.streaming ? rates.moonlightEstimateMbps : rates.rdpEstimateMbps
  const gib = mbps * 1_000_000 / 8 * 60 * config.minutes / (1024 ** 3)
  return { mbps, usd: gib * rates.defaultEgressPerGiB }
}
export const active = (phase: Phase) => ['installing', 'awaiting-setup', 'ready'].includes(phase)
