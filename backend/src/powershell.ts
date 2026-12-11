import { spawn } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { appendFileSync, existsSync, mkdirSync, readFileSync, statSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import type { Configuration } from './contracts.ts'
import { runtimeRoot } from './runtime.ts'

export type BridgeRequest =
  | { operation: 'preflight'; project: string }
  | { operation: 'discover' }
  | { operation: 'plan'; configuration: Configuration }
  | { operation: 'apply'; id: string; hash: string; generateCredentials?: boolean }
  | { operation: 'review'; id: string; hash: string }
  | { operation: 'stop'; id: string; hash?: string }
  | { operation: 'inspect' | 'rdp' | 'moonlight' | 'credentials' | 'prepare-credentials'; id: string }

export type Bridge = (request: BridgeRequest) => Promise<unknown>

const script = fileURLToPath(new URL('../../powershell/Invoke-GamingDashboard.ps1', import.meta.url))
const launcher = fileURLToPath(new URL('../../powershell/Start-GamingDashboardWorker.ps1', import.meta.url))

function runAttached(path: string, args: string[], input?: string) {
  return new Promise<{ code: number | null; stdout: string; stderr: boolean }>((resolve, reject) => {
    const child = spawn('pwsh.exe', ['-NoProfile', '-NonInteractive', '-File', path, ...args], {
      shell: false, windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'],
    })
    let stdout = ''
    let stderr = false
    const timeout = setTimeout(() => { child.kill(); reject(new Error('PowerShell operation timed out.')) }, 120_000)
    timeout.unref()
    child.stdout.setEncoding('utf8').on('data', chunk => { if (stdout.length <= 65536) stdout += chunk })
    child.stderr.on('data', () => { stderr = true })
    child.stdin.on('error', () => { /* Process completion is checked below. */ })
    child.once('error', () => { clearTimeout(timeout); reject(new Error('PowerShell launch failed.')) })
    child.once('close', code => { clearTimeout(timeout); resolve({ code, stdout, stderr }) })
    child.stdin.end(input)
  })
}

function envelope(output: string, code: number | null) {
  try {
    if (code !== 0 || output.length > 65536) throw new Error()
    const parsed = JSON.parse(output)
    if (parsed.ok !== true || !('data' in parsed)) throw new Error()
    return parsed.data
  } catch { throw new Error('The local infrastructure operation did not return verified JSON.') }
}

async function runWorker(request: BridgeRequest & { id: string }) {
  if (!/^[a-f0-9]{8}$/.test(request.id)) throw new Error('Invalid run identifier.')
  const session = join(runtimeRoot(), 'sessions', request.id)
  if (!existsSync(join(session, 'manifest.json'))) throw new Error('Saved manifest is unavailable.')
  const job = join(session, 'workers', randomUUID())
  mkdirSync(job, { recursive: true })
  writeFileSync(join(job, 'request.json'), JSON.stringify(request), { flag: 'wx', mode: 0o600 })
  const launchLog = (message: object) => appendFileSync(join(job, 'launch.jsonl'), JSON.stringify(message) + '\n')
  try {
    const launched = await runAttached(launcher, ['-JobDirectory', job])
    let pid: unknown
    try { pid = JSON.parse(launched.stdout).pid } catch { /* Invalid launch response. */ }
    launchLog({
      exitCode: launched.code, stdout: Number.isInteger(pid) ? 'worker PID' : 'no valid worker PID',
      stderr: launched.stderr ? 'present (redacted)' : 'empty', pid: Number.isInteger(pid) ? pid : null,
    })
    if (launched.code !== 0 || !Number.isInteger(pid)) throw new Error('Worker launch was not confirmed.')
  } catch (error) {
    launchLog({ failure: 'worker-launch-unverified' })
    throw error
  }

  const receiptPath = join(job, 'receipt.json')
  const observationDeadline = Date.now() + 30 * 60_000
  for (;;) {
    if (existsSync(receiptPath)) {
      const receipt = JSON.parse(readFileSync(receiptPath, 'utf8'))
      return envelope(JSON.stringify(receipt.result), receipt.exitCode)
    }
    // PowerShell owns the operation. A deadline on observing its response must never kill it.
    await new Promise(resolve => setTimeout(resolve, 500))
    if (!existsSync(receiptPath) && !workerAlive(job)) throw new Error('Worker exited without a receipt.')
    if (Date.now() >= observationDeadline) throw new Error('Worker receipt is pending; reconcile the journal without replaying the operation.')
  }
}

function workerAlive(job: string) {
  const ownerPath = join(job, 'owner.json')
  if (!existsSync(ownerPath)) return Date.now() - statSync(job).birthtimeMs < 30_000
  try {
    const owner = JSON.parse(readFileSync(ownerPath, 'utf8'))
    if (!Number.isInteger(owner.pid) || owner.pid <= 0) return false
    process.kill(owner.pid, 0)
    return true
  } catch { return false }
}


export const invokePowerShell: Bridge = async request => {
  if (request.operation === 'apply' || request.operation === 'stop' || request.operation === 'rdp') return runWorker(request)
  const result = await runAttached(script, [], JSON.stringify(request))
  return envelope(result.stdout, result.code)
}
