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
export type Phase = 'idle' | 'review' | 'deploying' | 'fallback-cleanup' | 'installing' |
  'awaiting-setup' | 'ready' | 'cleaning' | 'clean' | 'cleanup-failed'
export type Plan = { id: string; hash: string; text: string; approved: boolean }
export type Activity = { at: number; text: string }
export type Entry = {
  id: string; configuration: Configuration; region: Region; startedAt: number | null
  endedAt: number; cost: number; outcome: 'completed' | 'deployment failed'; cleanup: 'verified'
}
export type Snapshot = {
  phase: Phase; configuration: Configuration; revision: number; plan: Plan | null; region: Region
  startedAt: number | null; deadline: number | null; nextAt: number | null
  fallback: boolean; failedDeployment: boolean; cleanupAttempts: number
  events: Activity[]; history: Entry[]; connection: 'disconnected' | 'rdp' | 'moonlight'
}
export function zone(region: Region) { return region === 'Singapore' ? 'asia-southeast1-c' : 'asia-east1-b' }
export function alternate(region: Region): Region { return region === 'Singapore' ? 'Taiwan' : 'Singapore' }
export function estimatedCost(config: Configuration, region = config.region, minutes = config.minutes) {
  const hourly = config.machine === 'g2-standard-4' ? 1.35 : 1.90
  return Math.round(Math.max(0, minutes) * (hourly + (region === 'Taiwan' ? 0.15 : 0)) / 60 * 100) / 100
}
export const active = (phase: Phase) => ['installing', 'awaiting-setup', 'ready'].includes(phase)
