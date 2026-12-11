import { active, alternate, estimatedCost, zone } from './contracts.ts'
import type { Configuration, CredentialState, Snapshot, WindowsCredentials } from './contracts.ts'
import { Conflict, Session } from './session.ts'
import type { Bridge } from './powershell.ts'

const runId = /^[a-f0-9]{8}$/
const sha = /^[a-f0-9]{64}$/
const guestPhases = new Set(['ready','awaiting-authentication','awaiting-stream-test','failed','not-reported','installing','rebooting','verifying','telemetry-stale','telemetry-invalid','telemetry-unavailable'])
const infrastructureStates = new Set(['RUNNING','PROVISIONING','STAGING','STOPPING','SUSPENDING','SUSPENDED','TERMINATED','REPAIRING','VM_ABSENT_CLEANUP_PENDING','QUERY_FAILED','START','WINNER','CLEAN','SESSION_CLEAN','PLAN_READY'])
const clean = (journal: unknown) => journal === 'CLEAN' || journal === 'SESSION_CLEAN'
const idle = (s: Snapshot) => ['idle','review','clean'].includes(s.phase)

function timestamp(value: unknown) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}T/.test(value)) return null
  const time = Date.parse(value)
  return Number.isFinite(time) ? time : null
}

export class LiveSession extends Session {
  readonly #bridge: Bridge
  #job: Promise<void> | undefined
  #credentialJob: Promise<void> | undefined
  #probe: Promise<void> | undefined
  #nextProbe = 0
  #recovering: boolean
  #checked = false
  #externallyLocked = false

  constructor(saved: Snapshot, save: (s: Snapshot) => void, bridge: Bridge) {
    super({ ...saved, mode: 'live' }, save)
    this.#bridge = bridge
    this.#recovering = saved.phase === 'deploying' || saved.phase === 'cleaning' || saved.phase === 'planning'
  }

  get switchable() { return idle(this.state) && this.#checked && !this.#externallyLocked && !this.#job && !this.#probe && !this.#recovering }

  async preflight() {
    const result = await this.#bridge({ operation: 'preflight', project: this.state.configuration.project }) as Record<string, unknown>
    const tools = result.tools as Record<string, unknown> | undefined
    return {
      authenticated: result.authenticated === true, projectValid: result.projectValid === true,
      terraform: tools?.terraform === true, gcloud: tools?.['gcloud.cmd'] === true, rdp: tools?.['mstsc.exe'] === true,
    }
  }

  #event(s: Snapshot, text: string, at = Date.now()) {
    s.events = [...s.events.slice(-99), { text, at }]
  }

  #schedule(action: () => Promise<void>, failure: () => void) {
    if (this.#job) throw new Conflict('An infrastructure operation is already in progress.')
    this.#job = Promise.resolve().then(action).catch(() => {
      try { failure() } catch { /* Retain the persisted in-progress state if writing fails. */ }
    }).finally(() => { this.#job = undefined; this.#nextProbe = 0 })
    return this.state
  }

  #unresolved(message: string) {
    this.change(s => {
      s.phase = 'cleanup-failed'
      s.notice = message
      this.#event(s, message)
    })
  }

  override configure(configuration: Configuration) {
    if (this.#job || this.#recovering) throw new Conflict('Wait for live session reconciliation.')
    return super.configure({ ...configuration, scenario: 'success' })
  }

  override plan(revision: number, now: number) {
    if (!idle(this.state) || revision !== this.state.revision || this.#job || this.#recovering || !this.#checked || this.#externallyLocked) throw new Conflict('Live configuration changed or an operation is pending.')
    const configuration = structuredClone(this.state.configuration)
    if (!configuration.project) throw new Conflict('Set the Google Cloud project in Settings first.')
    this.change(s => {
      Object.assign(s, { phase: 'planning', plan: null, credentialsApproved: false, credentialState: 'unavailable', vmEndedAt: null, instance: null, cloudZone: null, notice: null, startedAt: null, deadline: null, checks: {}, events: [] })
      this.#event(s, 'Generating saved Terraform plans.', now)
    })
    return this.#schedule(async () => {
      const result = await this.#bridge({ operation: 'plan', configuration }) as { id: string; hash: string; candidates: { zone: string; instance: string; hash: string }[] }
      const expected = [zone(configuration.region), zone(alternate(configuration.region))]
      if (!runId.test(result.id) || !sha.test(result.hash) || result.candidates?.length !== 2 ||
        result.candidates.some((c, i) => c.zone !== expected[i] || !sha.test(c.hash) || c.instance !== `gcp-cloud-gaming-f${result.id}-${i + 1}`)) throw new Error()
      const text = result.candidates.map(c =>
        `${c.zone} · ${c.instance}\nSHA-256 ${c.hash}\n+ VM and boot disk\n+ VPC\n+ subnet\n+ IAP-only firewall\n+ IAP access grant\n5 to add, 0 to change, 0 to destroy`
      ).join('\n\n')
      this.change(s => {
        s.phase = 'review'
        s.plan = { id: result.id, hash: result.hash, text, approved: false }
        s.region = configuration.region
        this.#event(s, 'Saved candidate plans are ready for review.')
      })
    }, () => this.change(s => { s.phase = 'idle'; s.notice = 'Planning failed. Check prerequisites and the selected project.' }))
  }

  async openReview(id: string, hash: string) {
    const plan = this.state.plan
    if (this.state.phase !== 'review' || plan?.id !== id || plan.hash !== hash) throw new Conflict('Plan review is no longer current.')
    const result = await this.#bridge({ operation: 'review', id, hash }) as { opened: boolean }
    if (result.opened !== true) throw new Error('Unable to open the local review file.')
  }

  override approve(id: string, hash: string, now: number, generateCredentials = false) {
    const plan = this.state.plan
    if (this.#job || this.#recovering || this.state.phase !== 'review' || !plan || plan.approved || id !== plan.id || hash !== plan.hash) {
      throw new Conflict('Review the exact current saved batch before approving.')
    }
    this.change(s => {
      s.plan!.approved = true
      s.credentialsApproved = generateCredentials
      s.credentialState = generateCredentials ? 'pending' : 'unavailable'
      s.phase = 'deploying'
      s.notice = null
      this.#event(s, 'Approved exact saved batch. Deployment started.', now)
    })
    return this.#schedule(async () => {
      const result = await this.#bridge({ operation: 'apply', id, hash, generateCredentials })
      this.#observe(result)
    }, () => this.#unresolved('Deployment did not return a verified result. Checking the run before allowing another attempt.'))
  }

  override stop(now: number) {
    const id = this.state.plan?.id
    if (!id || this.#job || (!active(this.state.phase) && this.state.phase !== 'cleanup-failed' && this.state.phase !== 'cleaning')) {
      throw new Conflict('Cleanup is unavailable while another operation is running.')
    }
    this.change(s => { s.phase = 'cleaning'; s.notice = null; this.#event(s, 'Verifying disposable resource removal.', now) })
    return this.#schedule(async () => {
      const result = await this.#bridge({ operation: 'stop', id, hash: this.state.plan?.hash || undefined })
      this.#observe(result, true)
    }, () => this.#unresolved('Cleanup is not verified. Check local authentication and retry cleanup.'))
  }

  #credentialAccess(id: string, now: number) {
    const s = this.state
    return Boolean(s.credentialsApproved && s.plan?.approved && s.plan.id === id &&
      active(s.phase) && s.provisioning === 'RUNNING' && s.deadline !== null && s.deadline > now)
  }

  #prepareCredentials(now: number, retry = false) {
    const id = this.state.plan?.id
    const status = this.state.credentialState
    if (!id || this.#credentialJob || this.#job || !this.#checked || !this.#credentialAccess(id, now) ||
        (status !== 'pending' && !(retry && status === 'retry')) ||
        !['ready', 'awaiting-setup'].includes(this.state.phase)) return
    this.change(s => { s.credentialState = 'pending' })
    this.#credentialJob = Promise.resolve().then(async () => {
      const reply = await this.#bridge({ operation: 'prepare-credentials', id }) as { state?: CredentialState }
      const state = reply.state
      if (this.#credentialAccess(id, Date.now())) {
        this.change(s => { s.credentialState = state && ['ready', 'retry', 'blocked', 'unavailable'].includes(state) ? state : 'retry' })
      }
    }).catch(() => {
      if (this.#credentialAccess(id, Date.now())) this.change(s => { s.credentialState = 'retry' })
    }).finally(() => { this.#credentialJob = undefined })
  }

  async windowsCredentials(id: string, retry: boolean, now: number): Promise<{ state: CredentialState; credentials?: WindowsCredentials }> {
    if (!this.#credentialAccess(id, now)) throw new Conflict('Credentials are unavailable for this session.')
    if (retry) this.#prepareCredentials(now, true)
    if (this.#credentialJob || this.state.credentialState === 'pending') return { state: 'pending' }
    if (this.state.credentialState !== 'ready') return { state: this.state.credentialState ?? 'unavailable' }
    const result = await this.#bridge({ operation: 'credentials', id }) as Partial<WindowsCredentials> & { state?: CredentialState }
    const expiry = timestamp(result.expiry)
    if (!this.#credentialAccess(id, Date.now())) throw new Conflict('This Windows session is no longer available.')
    if (result.state !== 'ready' || result.instance !== this.state.instance || typeof result.password !== 'string' ||
        !result.password || typeof result.username !== 'string' || expiry === null ||
        expiry <= Date.now() || expiry > this.state.deadline! || !result.expiry) {
      return { state: result.state === 'blocked' ? 'blocked' : 'retry' }
    }
    return { state: 'ready', credentials: { username: result.username, password: result.password, instance: result.instance!, expiry: result.expiry } }
  }

  override setup(): never { throw new Conflict('Complete Tailscale sign-in, Sunshine pairing and console handoff inside the VM.') }

  override connect(method: 'rdp' | 'moonlight', now: number) {
    const id = this.state.plan?.id
    if (!id || this.#job || !active(this.state.phase) || this.state.provisioning !== 'RUNNING' ||
      (method === 'moonlight' && (!this.state.configuration.streaming ||
        (this.state.guest !== 'ready' && !(this.state.guest === 'awaiting-stream-test' && this.state.checks?.ConsoleSession && this.state.checks.StreamFirewall))))) {
      throw new Conflict('The connection is unavailable in the current phase.')
    }
    this.change(s => { s.notice = null; this.#event(s, `Opening local ${method === 'rdp' ? 'IAP RDP' : 'Moonlight'} client.`, now) })
    return this.#schedule(async () => {
      const result = await this.#bridge({ operation: method, id }) as { connected: boolean }
      if (method === 'rdp' ? (result as { launched?: boolean }).launched !== true : result.connected !== true) throw new Error()
      this.change(s => { s.connection = method; this.#event(s, method === 'rdp' ? 'Remote Desktop launched and the owned IAP tunnel is listening.' : 'Local Moonlight client launched.') })
    }, () => this.change(s => { s.connection = 'disconnected'; s.notice = 'The local connection failed. Check the VM and client prerequisites.' }))
  }

  override tick(now: number) {
    this.#prepareCredentials(now)
    if (this.#probe || now < this.#nextProbe) return
    this.#nextProbe = now + 12_000
    const id = this.state.plan?.approved && this.state.phase !== 'clean' ? this.state.plan.id : null
    const observedPhase = this.state.phase
    if (this.#job && (!id || this.state.phase === 'cleaning')) return
    const request = id ? { operation: 'inspect' as const, id } : { operation: 'discover' as const }
    this.#probe = this.#bridge(request).then(result => {
      if (observedPhase !== this.state.phase || (id && id !== this.state.plan?.id) || (!id && this.#job)) return
      const observed = result as { journal: string; locked?: boolean }
      this.#checked = true
      this.#externallyLocked = observed.locked === true
      if (observed.journal === 'NONE') {
        if (this.#recovering && this.state.phase === 'planning') this.change(s => { s.phase = 'idle'; s.notice = 'Planning was interrupted. Generate fresh plans.' })
      } else this.#observe(result)
      this.#recovering = this.#recovering && this.#externallyLocked
    }).catch(() => {
      if (this.#recovering || !idle(this.state)) this.change(s => { s.notice = 'Live status could not be verified. Check local authentication and retry.' })
    }).finally(() => { this.#probe = undefined })
  }

  #observe(value: unknown, stopping = false) {
    const v = value as Record<string, unknown>
    const id = typeof v.id === 'string' ? v.id : ''
    if (!runId.test(id) || !['PLAN_READY','START','WINNER','CLEAN','SESSION_CLEAN'].includes(String(v.journal))) throw new Error()
    if (this.state.plan?.approved && this.state.phase !== 'clean' && this.state.plan.id !== id) throw new Error()
    if (v.journal === 'PLAN_READY') {
      if (this.#recovering && !this.#job && !v.locked) this.#unresolved('The approved worker was interrupted before writing a deployment journal. Verify locally before continuing.')
      return
    }
    if (v.journal === 'CLEAN' && !stopping && (v.locked || (this.#job && this.state.phase === 'deploying'))) return
    const candidateZone = String(v.zone)
    const instance = String(v.instance)
    if (!['asia-southeast1-c','asia-east1-b'].includes(candidateZone) ||
        !/^gcp-cloud-gaming-f[a-f0-9]{8}-[12]$/.test(instance)) throw new Error()
    const guest = guestPhases.has(String(v.guest)) ? String(v.guest) : 'not-reported'
    const provisioning = infrastructureStates.has(String(v.infrastructure)) ? String(v.infrastructure) : 'QUERY_FAILED'
    const vmEnded = timestamp(v.vmEndedUtc)
    const observedChecks: Record<string, boolean> = {}
    for (const name of ['L4','Driver','WDDM','VwsLicensed','Epic','Runtimes','RdpPolicies','AudioServices','SunshineService','StreamFirewall','ConsoleSession','ConsoleAudioEndpoint']) {
      const flag = (v.checks as Record<string, unknown> | undefined)?.[name]
      if (typeof flag === 'boolean') observedChecks[name] = flag
    }
    this.change(s => {
      const previous = s.phase
      const priorZone = s.cloudZone
      s.region = candidateZone === 'asia-east1-b' ? 'Taiwan' : 'Singapore'
      s.cloudZone = candidateZone
      s.instance = instance
      s.guest = guest
      s.provisioning = provisioning
      s.checks = observedChecks
      if (vmEnded !== null) s.vmEndedAt = vmEnded
      if (v.rdpListening === true && provisioning === 'RUNNING') s.connection = 'rdp'
      else if (v.rdpListening === false && s.connection === 'rdp') s.connection = 'disconnected'
      if (!s.plan?.approved || s.plan.id !== id) {
        if ((v.machine !== 'g2-standard-4' && v.machine !== 'g2-standard-8') || !Number.isInteger(v.minutes) || Number(v.minutes) < 15 || Number(v.minutes) > 480 ||
          typeof v.project !== 'string' || !/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(v.project)) throw new Error()
        s.plan = { id, hash: '', text: '', approved: true }
        s.configuration = { machine: v.machine, project: v.project, minutes: Number(v.minutes), streaming: v.streaming === true, region: s.region, scenario: 'success' }
      }
      const start = timestamp(v.startUtc)
      const deadline = timestamp(v.endUtc)
      if (start !== null) s.startedAt = start
      if (deadline !== null || provisioning === 'RUNNING') s.deadline = deadline
      if (clean(v.journal)) {
        const at = Date.now()
        const outcome = s.startedAt === null ? 'deployment failed' : 'completed'
        if (!s.history.some(entry => entry.id === id)) {
          const vmEnd = s.vmEndedAt ?? null
          const cost = s.startedAt === null ? (v.recoveredUnstarted === true ? 0 : null) :
            vmEnd !== null && vmEnd >= s.startedAt ? estimatedCost(s.configuration, s.region, (vmEnd - s.startedAt) / 60_000) : null
          s.history = [{ id, configuration: s.configuration, region: s.region, startedAt: s.startedAt, endedAt: at, vmEndedAt: vmEnd, cost, outcome, cleanup: 'verified', mode: 'live' } as const, ...s.history].slice(0, 100)
        }
        s.phase = 'clean'; s.connection = 'disconnected'; s.notice = null; s.credentialState = 'unavailable'
      } else if (v.journal === 'START') {
        s.phase = this.#job || v.locked ? 'deploying' : 'cleanup-failed'
        if (!this.#job && !v.locked) s.notice = 'An interrupted deployment requires verified cleanup.'
      } else if (provisioning === 'RUNNING') {
        s.phase = guest === 'ready' ? 'ready' : guest.startsWith('awaiting-') ? 'awaiting-setup' : 'installing'
        const timedOut = s.startedAt !== null && Date.now() - s.startedAt >= 25 * 60_000 && s.phase === 'installing'
        s.notice = guest === 'failed' ? 'Windows bootstrap reported a failure. Review or clean up the VM.' :
          timedOut ? 'Windows bootstrap has not become ready within 25 minutes. You can inspect by IAP or clean up.' : null
      } else if (provisioning === 'QUERY_FAILED') {
        if (!active(s.phase)) s.phase = 'cleanup-failed'
        s.notice = 'Compute Engine status is unavailable. The last known deadline is retained.'
      } else {
        s.phase = 'cleaning'
        s.notice = 'Waiting for verified teardown. Retry cleanup if the monitor does not complete.'
      }
      if (previous !== s.phase || priorZone !== s.cloudZone) {
        this.#event(s, s.phase === 'clean' ? (v.recoveredUnstarted === true ? 'Closed unstarted batch after verifying both candidates were empty.' : 'Terraform and cloud cleanup verified.') :
          priorZone && priorZone !== s.cloudZone ? `Verified fallback advanced to ${candidateZone}.` :
          `Live status: ${s.phase.replaceAll('-', ' ')}.`)
      }
    })
  }
}
