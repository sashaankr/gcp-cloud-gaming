import { useEffect, useState } from 'react'
import { Button } from '@chakra-ui/react'
import { FiCheckCircle, FiClock, FiMonitor, FiRadio } from 'react-icons/fi'
import { active, estimatedCost, zone } from '../../../backend/src/contracts'
import type { Phase, Snapshot } from '../../../backend/src/contracts'
import { usd } from './Configuration'

export const phaseLabels: Record<Phase, string> = {
  idle: 'No active session', review: 'Awaiting plan approval', deploying: 'Requesting capacity',
  'fallback-cleanup': 'Verifying failed attempt cleanup', installing: 'Installing Windows software',
  'awaiting-setup': 'Awaiting streaming setup', ready: 'Ready to play',
  cleaning: 'Verifying cleanup', clean: 'Cleanup verified', 'cleanup-failed': 'Cleanup needs attention',
}
export function timeLeft(deadline: number | null, now: number) {
  const seconds = deadline === null ? 0 : Math.max(0, Math.ceil((deadline - now) / 1000))
  return [Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60, seconds % 60].map(n => String(n).padStart(2,'0')).join(':')
}
type Props = { s: Snapshot; disabled: boolean; connect: (path: string) => void; stop: () => void }

export function CurrentSession({ s, disabled, connect, stop }: Props) {
  const [now, setNow] = useState(Date.now)
  useEffect(() => {
    const timer = window.setInterval(() => setNow(Date.now()), 500)
    return () => window.clearInterval(timer)
  }, [])
  const running = active(s.phase)
  const pending = ['deploying', 'fallback-cleanup', 'installing', 'cleaning'].includes(s.phase)
  const guestReady = ['ready', 'awaiting-setup'].includes(s.phase)
  const remaining = s.deadline !== null && s.phase !== 'clean'
  const accrued = s.startedAt === null ? 0 : estimatedCost(s.configuration, s.region, (Math.min(now, s.deadline ?? now) - s.startedAt) / 60000)
  return <section className="panel session">
    <div className="section-title"><h2>Current session</h2><p className={s.phase === 'cleanup-failed' ? 'danger' : 'session-phase'} aria-live="polite"><FiRadio/> {phaseLabels[s.phase]}</p></div>
    {pending && <div className="progress" aria-label={phaseLabels[s.phase]} role="progressbar"><span/></div>}
    {s.plan?.approved && <p className="muted">{s.configuration.machine} · {zone(s.region)} · Run {s.plan.id}</p>}
    {remaining && <div className="countdown"><span><FiClock/> Simulated deletion deadline</span><strong>{timeLeft(s.deadline, now)}</strong><span>{usd(accrued)} estimated accrued</span></div>}
    {running && <>
      <ul className="checks">
        {['NVIDIA L4 and WDDM', 'RTX Workstation license', 'Epic Games Launcher', 'Windows Audio'].map(item =>
          <li key={item}><FiCheckCircle className={guestReady ? 'positive' : 'muted'}/> {item}<span>{guestReady ? 'Passed' : 'Pending'}</span></li>)}
      </ul>
      <p className="muted">Connection: {s.connection === 'disconnected' ? 'Disconnected' : s.connection === 'rdp' ? 'Simulated IAP RDP' : 'Simulated Moonlight'}</p>
      <div className="button-row">
        <Button className="secondary" disabled={disabled} onClick={() => connect('connect/rdp')}><FiMonitor/> Connect RDP</Button>
        {s.phase === 'awaiting-setup' && <Button className="secondary" disabled={disabled} onClick={() => connect('streaming/setup')}>Simulate streaming setup</Button>}
        {s.configuration.streaming && s.phase === 'ready' && <Button className="secondary" disabled={disabled} onClick={() => connect('connect/moonlight')}>Connect Moonlight</Button>}
      </div>
    </>}
    {s.phase === 'cleanup-failed' && <p className="danger">New deployments are blocked until cleanup is verified.</p>}
    {(running || s.phase === 'cleanup-failed') && <Button className="stop" disabled={disabled} onClick={stop}>{running ? 'Stop and Clean Up' : 'Retry cleanup'}</Button>}
  </section>
}
