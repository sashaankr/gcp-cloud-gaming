import { useCallback, useState } from 'react'
import { Button } from '@chakra-ui/react'
import { motion, MotionConfig } from 'framer-motion'
import { FiActivity, FiArrowUpRight, FiClock, FiGrid, FiMonitor, FiSettings, FiShield, FiZap } from 'react-icons/fi'
import { active, alternate, estimatedCost, estimatedEgress, scenarios } from '../../backend/src/contracts'
import type { Configuration, Scenario } from '../../backend/src/contracts'
import { Duration, Estimate, MachineConfig, usd } from './components/Configuration'
import { WindowsCredentials } from './components/WindowsCredentials'
import { CurrentSession } from './components/Session'
import { Modal } from './components/Modal'
import { json } from './services/api'
import { useSession } from './hooks/useSession'

const nav = [
  ['Overview', FiGrid], ['Gaming PC', FiMonitor], ['Session History', FiClock], ['Settings', FiSettings],
] as const
const labels: Record<Scenario, string> = {
  success: 'Successful deployment', capacity: 'Capacity failure and fallback', unexpected: 'Unexpected deployment error',
  'fallback-cleanup': 'Fallback cleanup failure', cleanup: 'Cleanup failure and retry',
}

export function App() {
  const { snapshot: s, error, online, busy, liveEnabled, act, loadCredentials } = useSession()
  const [page, setPage] = useState<typeof nav[number][0]>('Overview')
  const [review, setReview] = useState(true)
  const [confirmStop, setConfirmStop] = useState(false)

  const live = s?.mode === 'live'
  const [modeTarget, setModeTarget] = useState<'simulation' | 'live'>()
  const [preflight, setPreflight] = useState('')
  const [credentialRun, setCredentialRun] = useState<string>()
  const load = useCallback((retry: boolean, signal: AbortSignal) => loadCredentials(credentialRun ?? '', retry, signal), [credentialRun, loadCredentials])
  const disabled = !online || busy
  const canEdit = s && ['idle', 'review', 'clean'].includes(s.phase)
  const plan = s?.phase === 'review' ? s.plan : null
  const change = (patch: Partial<Configuration>) => {
    if (s && canEdit) void act('configuration', { ...s.configuration, ...patch }, 'PUT')
  }
  async function generate() {
    if (s && await act('plan', { revision: s.revision })) {
      setReview(true)
    }
  }

  return <MotionConfig reducedMotion="user">
    <div className="shell">
      <aside className="sidebar">
        <a className="brand" href="#" onClick={event => { event.preventDefault(); setPage('Overview') }}>
          <span><FiZap/></span><div>Cloud Gaming<small>LOCAL CONTROL CENTER</small></div>
        </a>
        <nav aria-label="Dashboard">
          {nav.map(([label, Icon]) => <button key={label} aria-current={label === page ? 'page' : undefined}
            className={label === page ? 'nav-active' : ''} onClick={() => setPage(label)}><Icon/><span>{label}</span></button>)}
        </nav>
        <div className="sidebar-foot"><FiShield/><div>Local workspace<small>{live ? 'Live infrastructure' : 'Simulation environment'}</small></div></div>
      </aside>
      <main>
        <header className="topbar"><div className="breadcrumb">Workspace <span>/</span> <strong>{page}</strong></div>
          <span className={live ? "badge badge-live" : "badge"}><i className={online ? '' : 'offline'}/>{live ? (online ? 'LIVE · Google Cloud' : 'LIVE · Reconnecting') : online ? 'Simulation only · Online' : 'Reconnecting'}</span>
        </header>
        <div className="content">
          {(error || s?.notice) && <div className="error-banner" role="alert">{error || s?.notice}</div>}
          {page === 'Overview' && <motion.section className="hero" initial={{ opacity: 0 }} animate={{ opacity: 1 }}>
            <div><span className="hero-chip"><FiZap/> NVIDIA L4 RTX</span>
              <h1>Your cloud<br/>gaming PC.</h1>
              <p>Launch a Windows gaming PC for a single session, then verify it’s cleaned up.</p>
              <button className="hero-action" onClick={() => setPage('Gaming PC')}>Manage gaming PC <FiArrowUpRight/></button>
            </div>
          </motion.section>}
          {page !== 'Overview' && <div className="page-title"><h1>{page}</h1></div>}
          {!s && <div className="panel" aria-live="polite">Connecting to the local simulator…</div>}

          {s && (page === 'Overview' || page === 'Gaming PC') && <div className="dashboard">
            <div className="stack">
              <MachineConfig config={s.configuration} change={change} locked={disabled || !canEdit} start={() => { void generate() }}/>
              <section className="panel activity"><div className="section-title"><h2>Activity</h2><FiActivity/></div>
                {s.events.length ? <ol aria-label="Session activity">{s.events.slice().reverse().map((event, index) =>
                  <li key={`${event.at}-${index}`}><time dateTime={new Date(event.at).toISOString()}>{new Date(event.at).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' })}</time><span>{event.text}</span></li>
                )}</ol> : <p className="muted">Session updates will appear here.</p>}
              </section>
            </div>
            <div className="stack">
              <CurrentSession s={s} disabled={disabled} connect={path => { void act(path) }} viewCredentials={() => setCredentialRun(s.plan?.id)} stop={() => setConfirmStop(true)}/>
              <Estimate config={s.configuration}/>
              {plan && <Button className="secondary" onClick={() => setReview(true)}>View pending plan</Button>}
            </div>
          </div>}

          {s && page === 'Session History' && <section className="panel history">
            <h2>Previous sessions</h2>
            {s.history.length ? <div className="table-scroll"><table><thead><tr>
              <th>Run / machine</th><th>Region</th><th>Duration</th><th>Est. cost</th><th>Outcome</th><th>Cleanup</th>
            </tr></thead><tbody>{s.history.map(entry => <tr key={entry.id}>
              <td><strong>{entry.id}</strong><br/>{entry.configuration.machine}</td><td>{entry.region}</td>
              <td>{entry.startedAt === null || (entry.mode === 'live' && !entry.vmEndedAt) ? '—' : `${Math.max(0, Math.ceil(((entry.vmEndedAt ?? entry.endedAt) - entry.startedAt) / 60_000))} min`}<br/><small>{entry.configuration.minutes} min configured</small></td>
              <td>{entry.cost === null ? 'Unavailable' : usd(entry.cost)}</td><td>{entry.outcome}</td><td className="positive">Verified</td>
            </tr>)}</tbody></table></div> : <p className="muted">Completed sessions will appear here after verified cleanup.</p>}
          </section>}

          {s && page === 'Settings' && <div className="settings stack">
            <section className="panel"><h2>Session defaults</h2>
              <fieldset disabled={disabled || !canEdit} className="fields settings-fields">
                <label>Google Cloud project ID<input key={s.configuration.project} defaultValue={s.configuration.project} placeholder="Optional in simulation" maxLength={30}
                  onBlur={event => { if (event.currentTarget.value !== s.configuration.project) change({ project: event.currentTarget.value }) }}/></label>
                <label>Machine<select value={s.configuration.machine} onChange={e => change({ machine: e.currentTarget.value as Configuration['machine'] })}><option value="g2-standard-4">Standard</option><option value="g2-standard-8">Performance</option></select></label>
                <label>Region<select value={s.configuration.region} onChange={e => change({ region: e.currentTarget.value as Configuration['region'] })}><option>Singapore</option><option>Taiwan</option></select></label>
                <Duration minutes={s.configuration.minutes} change={change}/>
                <label>Connection<select value={s.configuration.streaming ? 'moonlight' : 'rdp'} onChange={e => change({ streaming: e.currentTarget.value === 'moonlight' })}><option value="rdp">RDP Only</option><option value="moonlight">RDP + Moonlight</option></select></label>
              </fieldset>
            </section>
            <section className="panel"><h2>Local prerequisites</h2>
              <p className="muted">This prototype uses Node.js and a browser. Future live sessions will require PowerShell 7, Terraform, the Google Cloud CLI and Remote Desktop. Moonlight mode will also require Tailscale and Moonlight PC.</p>
            </section>
            {liveEnabled && <section className="panel"><h2>Operating mode</h2>
              <p className="muted">{live ? 'Live mode uses your configured Google Cloud project.' : 'Simulation runs locally with mocked resources.'}</p>
              <Button className="secondary" disabled={disabled || !canEdit} onClick={() => setModeTarget(live ? 'simulation' : 'live')}>Switch to {live ? 'simulation' : 'live mode'}</Button>
              {live && <Button className="secondary" disabled={disabled} onClick={async () => {
                try {
                  const p = await json<{ authenticated: boolean; projectValid: boolean; terraform: boolean; gcloud: boolean; rdp: boolean }>('/api/preflight')
                  setPreflight(p.authenticated && p.projectValid && p.terraform && p.gcloud && p.rdp ? 'Local tools, Google authentication and project access verified.' : 'Check gcloud sign-in, project access, Terraform and Remote Desktop.')
                } catch { setPreflight('Unable to verify local prerequisites.') }
              }}>Check prerequisites</Button>}
              {live && preflight && <p role="status" className="muted">{preflight}</p>}
            </section>}
            {!live && <section className="panel"><h2>Simulation settings</h2><p className="muted">Choose an outcome to exercise in the next simulated session.</p>
              <label>Scenario<select disabled={disabled || !canEdit} value={s.configuration.scenario} onChange={e => change({ scenario: e.currentTarget.value as Scenario })}>
                {scenarios.map(scenario => <option key={scenario} value={scenario}>{labels[scenario]}</option>)}
              </select></label>
            </section>}
          </div>}
        </div>
      </main>

      {live && online && s?.plan?.id === credentialRun && s?.credentialsApproved && s.deadline && active(s.phase) &&
        <WindowsCredentials load={load} deadline={s.deadline} status={s.credentialState} disabled={disabled}
          close={() => setCredentialRun(undefined)} connect={() => { void act('connect/rdp') }}/>}
      {s && plan && review && <Modal title={live ? 'Review live deployment' : 'Review simulated deployment'} close={() => setReview(false)}>
        <p className="muted">{s.configuration.minutes} minutes · {s.configuration.streaming ? 'RDP + Moonlight' : 'RDP Only'}</p>
        <div className="plan-prices">{[s.configuration.region, alternate(s.configuration.region)].map(region => <div key={region}>{region}<strong>{usd(estimatedCost(s.configuration, region))}</strong></div>)}</div>
        <p className="muted">Infrastructure estimates for the full session. Only one region can win.</p>
        <p className="muted">Potential egress {usd(estimatedEgress(s.configuration).usd)} at {estimatedEgress(s.configuration).mbps} Mbps for the full session. Taxes and credits excluded.</p>
        {live && <p className="muted">Approval includes one automatic Windows password generation for this VM. The dashboard stores it encrypted for this session only.</p>}
        {live && <Button className="secondary" disabled={disabled} onClick={() => { void act('review', { id: plan.id, hash: plan.hash }) }}>Open full plan in Notepad</Button>}
        <pre>{plan.text}</pre><p className="plan-hash"><strong>{live ? 'Manifest SHA-256' : 'SHA-256'}</strong> {plan.hash}</p>
        {error && <p className="danger" role="alert">{error}</p>}
        <div className="dialog-actions"><Button className="secondary" onClick={() => setReview(false)}>Back</Button>
          <Button className="primary" disabled={disabled} onClick={async () => {
            if (await act('approve', { id: plan.id, hash: plan.hash, ...(live ? { generateCredentials: true } : {}) })) setReview(false)
          }}>{live ? 'Approve exact live plans' : 'Approve simulated deployment'}</Button></div>
      </Modal>}
      {modeTarget && <Modal title={modeTarget === 'live' ? 'Enable live mode?' : 'Return to simulation?'} close={() => setModeTarget(undefined)}>
        <p className="muted">{modeTarget === 'live' ? 'Connecting the local dashboard to Google Cloud. Creating resources still requires approving a saved plan.' : 'Switch to an independent simulated session.'}</p>
        {error && <p className="danger" role="alert">{error}</p>}
        <div className="dialog-actions"><Button className="secondary" onClick={() => setModeTarget(undefined)}>Cancel</Button>
          <Button className="primary" disabled={disabled} onClick={async () => { if (await act('mode', { mode: modeTarget })) setModeTarget(undefined) }}>Confirm mode switch</Button></div>
      </Modal>}
      {confirmStop && <Modal title="Stop and clean up?" close={() => setConfirmStop(false)}>
        <p className="muted">{live ? 'End this live session and verify removal of its disposable resources.' : 'End this simulated session and verify removal of its disposable resources.'}</p>
        {error && <p className="danger" role="alert">{error}</p>}
        <div className="dialog-actions"><Button className="secondary" onClick={() => setConfirmStop(false)}>Cancel</Button>
          <Button className="stop" disabled={disabled} onClick={async () => { if (await act('stop')) setConfirmStop(false) }}>Confirm cleanup</Button></div>
      </Modal>}
    </div>
  </MotionConfig>
}
