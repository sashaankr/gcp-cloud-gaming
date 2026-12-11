import { fileURLToPath } from 'node:url'
import { createApi } from '../../backend/src/api.ts'
import { initial, Session } from '../../backend/src/session.ts'

const app = createApi(new Session(initial(), () => {}), {
  port: 4174, dist: fileURLToPath(new URL('../dist', import.meta.url)),
})
await app.listen({ host: '127.0.0.1', port: 4174 })
