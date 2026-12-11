import { createHash, randomUUID } from 'node:crypto'
import { active, alternate, defaults, estimatedCost, zone } from './contracts.ts'
import type { Configuration, Entry, Phase, Snapshot } from './contracts.ts'

export class Conflict extends Error {}
export const initial = (): Snapshot => ({
  phase: 'idle', configuration: { ...defaults }, revision: 0, plan: null,
  region: defaults.region, startedAt: null, deadline: null, nextAt: null,
  fallback: false, failedDeployment: false, cleanupAttempts: 0,
  events: [], history: [], connection: 'disconnected',
})
const editable = (phase: Phase) => ['idle', 'review', 'clean'].includes(phase)
const stepMs = 2600
const planHash = (configuration: Configuration, text: string) =>
  createHash('sha256').update(JSON.stringify({ configuration, text })).digest('hex')

export class Session {
  state: Snapshot
  readonly #persist: (s: Snapshot) => void

  constructor(saved: Snapshot, persist: (s: Snapshot) => void) {
    this.state = saved
    this.#persist = persist
  }

  protected change(update: (next: Snapshot) => void) {
    const next = structuredClone(this.state)
    update(next)
    this.#persist(next)
    this.state = next
    return next
  }

  discardReview() {
    if (this.state.phase === 'review') this.change(s => { s.phase = 'idle'; s.plan = null; s.events = [] })
  }

  configure(configuration: Configuration) {
    if (!editable(this.state.phase)) throw new Conflict('Configuration is locked until cleanup is verified.')
    if (JSON.stringify(configuration) === JSON.stringify(this.state.configuration)) return this.state
    return this.change(s => {
      s.configuration = configuration
      s.revision++
      if (s.phase === 'review') {
        s.plan = null
        s.phase = 'idle'
        s.events = []
      }
    })
  }

  plan(revision: number, now: number) {
    if (!editable(this.state.phase) || revision !== this.state.revision) throw new Conflict('Configuration changed. Review the current settings.')
    return this.change(s => {
      const c = s.configuration
      const id = randomUUID().slice(0, 8)
      const resourceLines = '+ google_compute_instance.gaming\n+ google_compute_network.gaming\n+ google_compute_subnetwork.gaming\n+ google_compute_firewall.iap_rdp\n+ google_iap_tunnel_instance_iam_member.rdp[0]'
      const text = `SIMULATED TERRAFORM PLAN · ${id}\n\n${c.machine} · NVIDIA L4 RTX vWS · Windows Server 2022\n${c.minutes} minutes · ${c.streaming ? 'RDP + Moonlight' : 'IAP RDP only'} · disposable\n\n` +
        [c.region, alternate(c.region)].map(region => `${region} · ${zone(region)}\n${resourceLines}\nPlan: 5 to add, 0 to change, 0 to destroy.`).join('\n\n')
      const hash = planHash(c, text)
      Object.assign(s, {
        phase: 'review', plan: { id, hash, text, approved: false }, region: c.region,
        startedAt: null, deadline: null, nextAt: null, fallback: false,
        failedDeployment: false, cleanupAttempts: 0, connection: 'disconnected',
        events: [{ at: now, text: 'Simulated plan ready for review.' }],
      })
    })
  }

  approve(id: string, hash: string, now: number) {
    const { phase, plan } = this.state
    if (phase !== 'review' || !plan || plan.approved || id !== plan.id || hash !== plan.hash || hash !== planHash(this.state.configuration, plan.text)) {
      throw new Conflict('This plan is stale, already approved, or does not match the reviewed hash.')
    }
    return this.change(s => {
      s.plan!.approved = true
      this.#transition(s, 'deploying', now, `Plan approved. Requesting ${s.region} capacity.`, true)
    })
  }

  stop(now: number) {
    if (!active(this.state.phase) && this.state.phase !== 'cleanup-failed') throw new Conflict('Cleanup is unavailable in this phase.')
    return this.change(s => this.#clean(s, now, 'Removing disposable resources and checking inventory.'))
  }

  setup(now: number) {
    if (this.state.phase !== 'awaiting-setup') throw new Conflict('Streaming setup is unavailable in this phase.')
    return this.change(s => this.#transition(s, 'ready', now, 'Simulated Tailscale, pairing and console handoff complete.'))
  }

  connect(method: 'rdp' | 'moonlight', now: number) {
    if (!active(this.state.phase) || (method === 'moonlight' && (this.state.phase !== 'ready' || !this.state.configuration.streaming))) {
      throw new Conflict('This connection is unavailable in the current phase.')
    }
    return this.change(s => {
      s.connection = method
      this.#record(s, now, method === 'rdp' ? 'Simulated IAP tunnel and Remote Desktop launch.' : 'Simulated private Moonlight launch.')
    })
  }

  #record(s: Snapshot, at: number, text: string) {
    s.events = [...s.events.slice(-99), { at, text }]
  }

  #transition(s: Snapshot, phase: Phase, at: number, message: string, queued = false) {
    s.phase = phase
    s.nextAt = queued ? at + stepMs : null
    this.#record(s, at, message)
  }

  #clean(s: Snapshot, at: number, message: string) {
    s.cleanupAttempts++
    s.connection = 'disconnected'
    this.#transition(s, 'cleaning', at, message, true)
  }

  tick(now: number) {
    const { phase, nextAt, deadline } = this.state
    if (!(nextAt !== null && nextAt <= now) && !(active(phase) && deadline !== null && deadline <= now)) return
    this.change(s => {
      // Advance using scheduled transition timestamps so downtime does not extend a session.
      for (let count = 0; count < 12; count++) {
        if (active(s.phase) && s.deadline !== null && s.deadline <= now &&
            (s.nextAt === null || s.deadline <= s.nextAt)) {
          this.#clean(s, s.deadline, 'Simulated VM deadline reached. Verifying teardown.')
          continue
        }
        if (s.nextAt === null || s.nextAt > now) break
        const at = s.nextAt
        switch (s.phase) {
          case 'deploying':
            if (s.configuration.scenario === 'unexpected') {
              s.failedDeployment = true
              this.#transition(s, 'cleanup-failed', at, 'Unexpected deployment error. Verify cleanup before another attempt.')
            } else if (!s.fallback && ['capacity', 'fallback-cleanup'].includes(s.configuration.scenario)) {
              s.failedDeployment = true
              this.#transition(s, 'fallback-cleanup', at, 'Capacity unavailable. Verifying failed attempt cleanup.', true)
            } else {
              s.failedDeployment = false
              s.startedAt = at
              s.deadline = at + s.configuration.minutes * 60_000
              this.#transition(s, 'installing', at, 'VM running. IAP RDP available. Windows bootstrap started.', true)
            }
            break
          case 'fallback-cleanup':
            if (s.configuration.scenario === 'fallback-cleanup') {
              this.#transition(s, 'cleanup-failed', at, 'Failed attempt cleanup could not be verified. Regional fallback stopped.')
            } else {
              s.fallback = true
              s.region = alternate(s.region)
              this.#transition(s, 'deploying', at, `Cleanup verified. Requesting ${s.region} capacity.`, true)
            }
            break
          case 'installing':
            this.#transition(s, s.configuration.streaming ? 'awaiting-setup' : 'ready', at,
              'NVIDIA L4, graphics license, Epic Games Launcher and Windows Audio checks passed.')
            break
          case 'cleaning':
            if (s.configuration.scenario === 'cleanup' && s.cleanupAttempts === 1) {
              this.#transition(s, 'cleanup-failed', at, 'Cleanup incomplete. Retry verification to unlock deployments.')
            } else {
              const elapsed = s.startedAt === null ? 0 : Math.min(s.configuration.minutes, (at - s.startedAt) / 60_000)
              const entry: Entry = {
                id: s.plan!.id, configuration: s.configuration, region: s.region, startedAt: s.startedAt,
                endedAt: at, cost: estimatedCost(s.configuration, s.region, elapsed),
                outcome: s.failedDeployment ? 'deployment failed' : 'completed', cleanup: 'verified',
              }
              s.history = [entry, ...s.history].slice(0, 100)
              this.#transition(s, 'clean', at, 'Verified disposable resource removal and empty session state.')
            }
            break
          default: throw new Error('Invalid scheduled phase')
        }
      }
    })
  }
}
