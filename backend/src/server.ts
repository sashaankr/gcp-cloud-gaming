import { join } from 'node:path'
import { mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs'
import { LiveSession } from './live.ts'
import { invokePowerShell } from './powershell.ts'
import { runtimeRoot } from './runtime.ts'
import { fileURLToPath } from 'node:url'
import { createApi } from './api.ts'
import { openSession } from './storage.ts'

const port = 4173
const directory = join(runtimeRoot(), 'dashboard')
const modeFile = join(directory, 'mode')
const enabled = process.argv.includes('--enable-live')
const live = enabled ? openSession(join(directory, 'live.json'), (saved, save) => new LiveSession(saved, save, invokePowerShell)) as LiveSession : undefined
let initialMode: 'simulation' | 'live' = 'simulation'
if (enabled) {
  try { if (readFileSync(modeFile, 'utf8') === 'live') initialMode = 'live' }
  catch (error) { if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error }
}
const app = createApi(openSession(join(directory, 'simulation.json')), {
  live, initialMode,
  saveMode(mode) {
    mkdirSync(directory, { recursive: true })
    writeFileSync(`${modeFile}.tmp`, mode, { mode: 0o600 })
    renameSync(`${modeFile}.tmp`, modeFile)
  },
  port, dist: fileURLToPath(new URL('../../frontend/dist', import.meta.url)),
})
await app.listen({ host: '127.0.0.1', port })
console.log(`Cloud Gaming dashboard is running at http://127.0.0.1:${port}`)
for (const signal of ['SIGINT', 'SIGTERM'] as const) {
  process.once(signal, () => { void app.close() })
}
