import { Button } from '@chakra-ui/react'
import { FiArrowRight, FiCpu, FiHardDrive, FiMonitor, FiZap } from 'react-icons/fi'
import type { Configuration as Config } from '../../../backend/src/contracts'
import { estimatedCost, estimatedEgress, zone } from '../../../backend/src/contracts'

export type Change = (patch: Partial<Config>) => void
export const usd = (value: number) => new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD' }).format(value)

export function MachineConfig({ config, change, locked, start }: { config: Config; change: Change; locked: boolean; start: () => void }) {
  return <section className="panel configuration">
    <div className="section-title"><h2>Configure your Gaming PC</h2><p>Choose the performance and session length you need.</p></div>
    <fieldset disabled={locked}>
      <legend>Machine profile</legend>
      <div className="machine-grid">
        {(['g2-standard-4', 'g2-standard-8'] as const).map((machine, index) =>
          <label key={machine} className={`machine ${config.machine === machine ? 'selected' : ''}`}>
            <input type="radio" name="machine" checked={config.machine === machine} onChange={() => change({ machine })} />
            <span className="machine-icon">{index ? <FiZap/> : <FiCpu/>}</span>
            <strong>{index ? 'Performance' : 'Standard'}</strong>
            <span>{index ? '8 vCPU · 32 GiB RAM' : '4 vCPU · 16 GiB RAM'}</span>
            <span className="gpu">NVIDIA L4 RTX Workstation</span>
          </label>)}
      </div>
      <div className="fields">
        <label>Primary region<select value={config.region} onChange={event => change({ region: event.currentTarget.value as Config['region'] })}>
          <option>Singapore</option><option>Taiwan</option>
        </select></label>
        <Duration minutes={config.minutes} change={change} />
        <label>Connection method<select value={config.streaming ? 'moonlight' : 'rdp'} onChange={event => change({ streaming: event.currentTarget.value === 'moonlight' })}>
          <option value="rdp">RDP Only</option><option value="moonlight">RDP + Moonlight</option>
        </select></label>
      </div>
    </fieldset>
    <div className="config-footer">
      <span><FiHardDrive/> Disposable storage <i/> <FiMonitor/> {zone(config.region)}</span>
      <Button className="primary" disabled={locked} onClick={start}>Start Gaming PC <FiArrowRight/></Button>
    </div>
  </section>
}

export function Duration({ minutes, change }: { minutes: number; change: Change }) {
  return <label>Session duration (minutes)
    <input type="number" min="15" max="480" key={minutes} defaultValue={minutes}
      onBlur={event => {
        const value = event.currentTarget.valueAsNumber
        if (Number.isInteger(value) && value >= 15 && value <= 480) {
          if (minutes !== value) change({ minutes: value })
        } else event.currentTarget.value = String(minutes)
      }}
      onKeyDown={event => { if (event.key === 'Enter') event.currentTarget.blur() }}
    />
  </label>
}

export function Estimate({ config }: { config: Config }) {
  return <section className="panel estimate">
    <h2>Session estimate</h2>
    <strong>{usd(estimatedCost(config))}</strong>
    <p>{config.minutes} minutes in {config.region}</p>
    <div className="estimate-note">Estimated infrastructure only. Potential egress {usd(estimatedEgress(config).usd)} at {estimatedEgress(config).mbps} Mbps. Taxes and credits excluded.</div>
  </section>
}
