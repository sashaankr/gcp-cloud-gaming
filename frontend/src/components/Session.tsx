import { useEffect, useState } from 'react'
import { Button } from '@chakra-ui/react'
import { FiCheckCircle, FiClock, FiMonitor, FiRadio } from 'react-icons/fi'
import { active, estimatedCost, zone } from '../../../backend/src/contracts'
import type { Phase, Snapshot } from '../../../backend/src/contracts'
import { usd } from './Configuration'

export const phaseLabels: Record<Phase, string> = {
  idle: 'No active session', planning: 'Generating saved plans', review: 'Awaiting plan approval', deploying: 'Requesting capacity',
  'fallback-cleanup': 'Verifying failed attempt cleanup', installing: 'Installing Windows software',
  'awaiting-setup': 'Awaiting streaming setup', ready: 'Ready to play',
  cleaning: 'Verifying cleanup', clean: 'Cleanup verified', 'cleanup-failed': 'Cleanup needs attention',
}
export function timeLeft(deadline: number | null, now: number) {
  const seconds = deadline === null ? 0 : Math.max(0, Math.ceil((deadline - now) / 1000))
  return [Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60, seconds % 60].map(n => String(n).padStart(2,'0')).join(':')
}
type Props = { s: Snapshot; disabled: boolean; connect: (path: string) => void; viewCredentials: () => void; stop: () => void }

export function CurrentSession({ s, disabled, connect, viewCredentials, stop }: Props) {
  const [now, setNow] = useState(Date.now)
  useEffect(() => {
    const timer = window.setInterval(() => setNow(Date.now()), 500)
    return () => window.clearInterval(timer)
  }, [])
  const live = s.mode === 'live'
  const running = active(s.phase) && (!live || s.provisioning === 'RUNNING')
  const pending = ['planning', 'deploying', 'fallback-cleanup', 'installing', 'cleaning'].includes(s.phase)
  const guestReady = ['ready', 'awaiting-setup'].includes(s.phase)
  const remaining = s.deadline !== null && s.phase !== 'clean' && s.provisioning !== 'VM_ABSENT_CLEANUP_PENDING'
  const accrued = s.startedAt === null ? 0 : estimatedCost(s.configuration, s.region, (Math.min(now, s.vmEndedAt ?? now, s.deadline ?? now) - s.startedAt) / 60000)
  return <section className="panel session">
    <div className="section-title"><h2>Current session</h2><p className={s.phase === 'cleanup-failed' ? 'danger' : 'session-phase'} aria-live="polite"><FiRadio/> {phaseLabels[s.phase]}</p></div>
    {pending && <div className="progress" aria-label={phaseLabels[s.phase]} role="progressbar"><span/></div>}
    {s.plan?.approved && <p className="muted">{s.configuration.machine} · {s.cloudZone ?? zone(s.region)} · Run {s.plan.id}{s.instance && <> · {s.instance}</>}</p>}
    {remaining && <div className="countdown"><span><FiClock/> {live ? 'Cloud deletion deadline' : 'Simulated deletion deadline'}</span><strong>{timeLeft(s.deadline, now)}</strong><span>{usd(accrued)} estimated accrued</span></div>}
    {live && s.plan?.approved && s.phase !== 'clean' && s.deadline === null && <p className="muted">Cloud deletion timestamp unavailable.</p>}
    {live && s.provisioning === 'VM_ABSENT_CLEANUP_PENDING' && s.phase !== 'clean' &&
      <p className="danger" role="status">VM absent. Complete infrastructure cleanup is still unverified.</p>}
    {running && <>
      <ul className="checks">
        {[['NVIDIA L4 and WDDM', 'WDDM'], ['RTX Workstation license', 'VwsLicensed'], ['Epic Games Launcher', 'Epic'], ['Windows Audio', 'AudioServices']].map(([item, key]) => {
          const ready = live ? s.checks?.[key] : guestReady ? true : undefined
          return <li key={item}><FiCheckCircle className={ready ? 'positive' : 'muted'}/> {item}<span>{ready === true ? 'Passed' : ready === false ? 'Not ready' : 'Pending'}</span></li>
        })}
      </ul>
      <p className="muted">Connection: {s.connection === 'disconnected' ? 'Disconnected' : s.connection === 'rdp' ? (live ? 'IAP tunnel listening' : 'Simulated IAP RDP') : (live ? 'Moonlight launched' : 'Simulated Moonlight')}</p>
      <div className="button-row">
        <Button className="secondary" disabled={disabled} onClick={() => connect('connect/rdp')}><FiMonitor/> Connect RDP</Button>
        {live && s.credentialsApproved && <Button className="secondary" disabled={disabled || !s.deadline || now >= s.deadline} onClick={viewCredentials}>View Windows Credentials</Button>}
        {s.phase === 'awaiting-setup' && !live && <Button className="secondary" disabled={disabled} onClick={() => connect('streaming/setup')}>Simulate streaming setup</Button>}
        {s.configuration.streaming && (s.phase === 'ready' || (live && s.guest === 'awaiting-stream-test' && s.checks?.ConsoleSession && s.checks.StreamFirewall)) && <Button className="secondary" disabled={disabled} onClick={() => connect('connect/moonlight')}>Connect Moonlight</Button>}
      </div>
    </>}
    {live && s.phase === 'awaiting-setup' && <p className="muted">Use IAP RDP to sign in to Tailscale, pair Moonlight in Sunshine and hand off to the console.</p>}
    {s.phase === 'cleanup-failed' && <p className="danger">New deployments are blocked until cleanup is verified.</p>}
    {(active(s.phase) || s.phase === 'cleanup-failed' || (live && s.phase === 'cleaning')) && <Button className="stop" disabled={disabled} onClick={stop}>{active(s.phase) ? 'Stop and Clean Up' : 'Retry cleanup'}</Button>}
  </section>
}
