import assert from 'node:assert/strict'
import { spawn, spawnSync } from 'node:child_process'
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { fileURLToPath } from 'node:url'

const fixture = `param([string]$RequestFile)
$r=Get-Content -LiteralPath $RequestFile -Raw | ConvertFrom-Json
if ($r.probe -eq 'slow') {
  Start-Sleep -Seconds 4
  $mock = Start-Process -FilePath (Join-Path $PSHOME 'pwsh.exe') -WindowStyle Hidden -PassThru -ArgumentList '-NoProfile -Command "Start-Sleep -Seconds 20"' -RedirectStandardOutput "$RequestFile.monitor.log" -RedirectStandardError "$RequestFile.monitor.err"
  Set-Content -LiteralPath "$RequestFile.monitor.pid" -Value $mock.Id
}
if ($r.probe -eq 'stderr') { [Console]::Error.WriteLine('example private diagnostic'); exit 23 }
if ($r.probe -eq 'empty') { exit 0 }
if ($r.probe -eq 'malformed') { [Console]::WriteLine('example private diagnostic'); exit 0 }
[Console]::WriteLine((@{ok=$true; data=@{operation=$r.operation}} | ConvertTo-Json -Compress))
exit 0
`
const limit = Date.now
async function awaitPath(path: string) {
  const deadline = limit() + 20_000
  while (!existsSync(path)) {
    if (limit() >= deadline) throw new Error('A Windows worker artifact did not appear.')
    await new Promise(resolve => setTimeout(resolve, 100))
  }
  return JSON.parse(readFileSync(path, 'utf8'))
}

test('Windows native workers preserve results across controller exit and redact failed process output', {
  skip: process.platform !== 'win32', timeout: 75_000,
}, async () => {
  const root = mkdtempSync(join(tmpdir(), 'gaming-worker-test-'))
  try {
    const source = fileURLToPath(new URL('../../powershell/', import.meta.url))
    for (const name of ['Start-GamingDashboardWorker.ps1', 'Invoke-GamingDashboardWorker.ps1']) {
      copyFileSync(join(source, name), join(root, name))
    }
    writeFileSync(join(root, 'Invoke-GamingDashboard.ps1'), fixture)
    const launcher = join(root, 'Start-GamingDashboardWorker.ps1')
    const session = join(root, '1234abcd')
    function prepare(operation: string, probe: string) {
      const job = join(session, 'workers', probe)
      mkdirSync(job, { recursive: true })
      writeFileSync(join(job, 'request.json'), JSON.stringify({ operation, probe }))
      return job
    }
    const args = (job: string) => ['-NoProfile', '-NonInteractive', '-File', launcher, '-JobDirectory', job]
    const slow = prepare('apply', 'slow')
    const controller = spawn(process.execPath, ['-e', `
      const child = require('node:child_process').spawn('pwsh.exe', ${JSON.stringify(args(slow))},
        {windowsHide: true, stdio: 'ignore'});
      setInterval(() => {}, 1000)
    `], { windowsHide: true, stdio: 'ignore' })
    const owner = await awaitPath(join(slow, 'owner.json'))
    assert.ok(owner.pid > 0 && typeof owner.startTicks === 'string')
    const closed = new Promise(resolve => controller.once('close', resolve))
    assert.equal(controller.kill(), true)
    await closed

    function launch(job: string) {
      const launch = spawnSync('pwsh.exe', args(job), { windowsHide: true, encoding: 'utf8' })
      assert.equal(launch.status, 0, launch.stderr)
      assert.ok(JSON.parse(launch.stdout).pid > 0)
    }

    const duplicate = prepare('stop', 'duplicate')
    launch(duplicate)
    assert.equal((await awaitPath(join(duplicate, 'receipt.json'))).error, 'worker-lock-unavailable')
    const recovered = await awaitPath(join(slow, 'receipt.json'))
    assert.equal(recovered.exitCode, 0)
    assert.equal(recovered.result.data.operation, 'apply')
    const monitorPid = Number(readFileSync(join(slow, 'request.json.monitor.pid'), 'utf8'))
    assert.doesNotThrow(() => process.kill(monitorPid, 0))
    process.kill(monitorPid)
    for (const [probe, code, stdout, stderr] of [
      ['success', 0, 'success envelope', 'empty'],
      ['stderr', 23, 'empty', 'present (redacted)'],
      ['empty', 0, 'empty', 'empty'],
      ['malformed', 0, 'invalid JSON (redacted)', 'empty'],
    ] as const) {
      const job = prepare('stop', probe)
      launch(job)
      const receipt = await awaitPath(join(job, 'receipt.json'))
      assert.equal(receipt.exitCode, code)
      assert.equal(receipt.stdout, stdout)
      assert.equal(receipt.stderr, stderr)
      assert.doesNotMatch(JSON.stringify(receipt), /example private diagnostic/)
      if (probe === 'success') assert.equal(receipt.result.data.operation, 'stop')
      else assert.equal(receipt.result, null)
    }
  } finally {
    rmSync(root, { recursive: true, force: true })
  }
})
