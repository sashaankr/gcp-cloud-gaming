import { join } from 'node:path'
import { runtimeRoot } from './runtime.ts'
import { fileURLToPath } from 'node:url'
import { createApi } from './api.ts'
import { openSession } from './storage.ts'

const port = 4173
const app = createApi(openSession(join(runtimeRoot(), 'dashboard', 'simulation.json')), {
  port, dist: fileURLToPath(new URL('../../frontend/dist', import.meta.url)),
})
await app.listen({ host: '127.0.0.1', port })
console.log(`Cloud Gaming simulation is running at http://127.0.0.1:${port}`)
for (const signal of ['SIGINT', 'SIGTERM'] as const) {
  process.once(signal, () => { void app.close() })
}
