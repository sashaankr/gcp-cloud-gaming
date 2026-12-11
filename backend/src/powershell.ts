import { spawn } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import type { Configuration } from './contracts.ts'

export type BridgeRequest =
  | { operation: 'preflight'; project: string }
  | { operation: 'discover' }
  | { operation: 'plan'; configuration: Configuration }
  | { operation: 'apply' | 'review'; id: string; hash: string }
  | { operation: 'stop'; id: string; hash?: string }
  | { operation: 'inspect' | 'rdp' | 'moonlight' | 'credentials'; id: string }

export type Bridge = (request: BridgeRequest) => Promise<unknown>

const script = fileURLToPath(new URL('../../powershell/Invoke-GamingDashboard.ps1', import.meta.url))

export const invokePowerShell: Bridge = request => new Promise((resolve, reject) => {
  const mutating = request.operation === 'apply' || request.operation === 'stop'
  const child = spawn('pwsh.exe', ['-NoProfile', '-NonInteractive', '-File', script], {
    shell: false, windowsHide: true, detached: mutating, stdio: ['pipe', 'pipe', 'ignore'],
  })
  let output = ''
  // A provisioning or teardown task is never killed by an API request timeout.
  const timeout = mutating ? undefined : setTimeout(() => { child.kill(); reject(new Error('Local command timed out.')) }, 120_000)
  timeout?.unref()
  child.stdin.on('error', () => { /* The close handler reports the generic process failure. */ })
  child.stdout.setEncoding('utf8').on('data', chunk => {
    if (output.length <= 65536) output += chunk
  })
  child.once('error', () => {
    clearTimeout(timeout)
    reject(new Error('PowerShell is unavailable.'))
  })
  child.once('close', code => {
    clearTimeout(timeout)
    try {
      const result = JSON.parse(output)
      if (code !== 0 || !result.ok || output.length > 65536) throw new Error()
      resolve(result.data)
    } catch { reject(new Error('The local infrastructure operation failed.')) }
  })
  child.stdin.end(JSON.stringify(request))
})
