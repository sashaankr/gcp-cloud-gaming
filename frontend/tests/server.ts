import { fileURLToPath } from 'node:url'
import { createApi } from '../../backend/src/api.ts'
import { LiveSession } from '../../backend/src/live.ts'
import { initial, Session } from '../../backend/src/session.ts'

const id = '32f87c12'
const instance = `gcp-cloud-gaming-f${id}-1`
const started = Date.now()
const expiry = new Date(started + 3_600_000).toISOString()
let preparation = 0
let listening = false
const winner = {
  id, instance, zone: 'asia-southeast1-c', journal: 'WINNER', infrastructure: 'RUNNING',
  guest: 'ready', startUtc: new Date(started).toISOString(), endUtc: expiry, checks: { WDDM: true },
}
const live = new LiveSession(initial(), () => {}, async request => {
  switch (request.operation) {
    case 'discover': return { journal: 'NONE' }
    case 'plan': return {
      id, hash: '1'.repeat(64), candidates: [
        { instance, zone: 'asia-southeast1-c', hash: 'a'.repeat(64) },
        { instance: `gcp-cloud-gaming-f${id}-2`, zone: 'asia-east1-b', hash: 'b'.repeat(64) },
      ],
    }
    case 'apply':
      if (!request.generateCredentials) throw new Error('Credential disclosure was not acknowledged.')
      return winner
    case 'inspect': return { ...winner, rdpListening: listening }
    case 'prepare-credentials': return { state: ++preparation === 1 ? 'retry' : 'ready' }
    case 'credentials': return { state: 'ready', username: '.\\gamingadmin', password: 'mock-only-vm-password', instance, expiry }
    case 'rdp':
      listening = true
      return { launched: true }
    case 'stop':
      listening = false
      return { ...winner, infrastructure: 'SESSION_CLEAN', journal: 'SESSION_CLEAN',
        vmEndedUtc: new Date(started + 60_000).toISOString() }
    default: throw new Error('Unexpected mock bridge request.')
  }
})
const app = createApi(new Session(initial(), () => {}), {
  port: 4174, live, dist: fileURLToPath(new URL('../dist', import.meta.url)),
})
await app.listen({ host: '127.0.0.1', port: 4174 })
