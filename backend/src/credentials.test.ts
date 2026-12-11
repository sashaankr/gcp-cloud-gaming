import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createApi } from './api.ts'
import { defaults } from './contracts.ts'
import { LiveSession } from './live.ts'
import { initial, Session } from './session.ts'
import type { BridgeRequest } from './powershell.ts'

const id = '153accc4'
const instance = `gcp-cloud-gaming-f${id}-1`
const hash = '1'.repeat(64)
const host = '127.0.0.1:49145'
const now = Date.now()
const deadline = now + 3_600_000
const secret = 'offline-mock-only!'
const settle = () => new Promise<void>(resolve => setImmediate(resolve))
const winner = {
  id, instance, journal: 'WINNER', infrastructure: 'RUNNING', guest: 'ready',
  zone: 'asia-southeast1-c', startUtc: new Date(now).toISOString(), endUtc: new Date(deadline).toISOString(),
}
const batch = {
  id, hash, candidates: [
    { instance, zone: 'asia-southeast1-c', hash: 'a'.repeat(64) },
    { instance: `gcp-cloud-gaming-f${id}-2`, zone: 'asia-east1-b', hash: 'b'.repeat(64) },
  ],
}
const credentials = { state: 'ready', password: secret, username: '.\\gamingadmin', instance, expiry: new Date(deadline).toISOString() }

test('approved credentials prepare once and the non-cacheable API rejects untrusted origins, old runs and expiry', async t => {
  const requests: BridgeRequest[] = []
  let clock = now
  let finishApply!: (result: typeof winner) => void
  const applyReceipt = new Promise<typeof winner>(resolve => { finishApply = resolve })
  const live = new LiveSession(initial(), () => {}, async request => {
    requests.push(request)
    if (request.operation === 'discover') return { journal: 'NONE' }
    if (request.operation === 'plan') return batch
    if (request.operation === 'apply') return applyReceipt
    if (request.operation === 'inspect') return winner
    if (request.operation === 'prepare-credentials') return { state: 'ready' }
    if (request.operation === 'credentials') return credentials
    throw new Error('Unexpected mock request')
  })
  const app = createApi(new Session(initial(), () => {}), { port: 49145, live, initialMode: 'live', clock: () => clock })
  t.after(() => app.close())
  const bootstrap = await app.inject({ url: '/api/bootstrap', headers: { host, 'x-gaming-bootstrap': '1' } })
  const headers = { host, origin: `http://${host}`, cookie: String(bootstrap.headers['set-cookie']).split(';')[0], 'x-gaming-csrf': bootstrap.json().csrf }
  const send = (url: string, payload: object, overrides: Record<string, string> = {}) =>
    app.inject({ method: 'POST', url, headers: { ...headers, ...overrides }, payload })
  live.tick(clock)
  await settle()
  const config = await app.inject({
    method: 'PUT', url: '/api/configuration', headers, payload: { ...defaults, project: 'test-project' },
  })
  assert.equal((await send('/api/plan', { revision: config.json().revision })).statusCode, 200)
  await settle()
  assert.equal((await send('/api/approve', { id, hash, generateCredentials: true })).statusCode, 200)
  await settle()
  live.tick(clock + 15_000)
  await settle()
  assert.equal(live.state.phase, 'ready')
  const pending = await send('/api/connect/credentials', { id, retry: false })
  assert.equal(pending.statusCode, 200)
  assert.equal(pending.json().state, 'pending')
  finishApply(winner)
  await settle()
  live.tick(clock + 16_000)
  await settle()
  assert.equal(live.state.credentialState, 'ready')
  const payload = { id, retry: false }
  const path = '/api/connect/credentials'
  const invalidHeaders: Record<string, string>[] = [{ origin: 'http://other.invalid' }, { 'x-gaming-csrf': 'bad' }, { host: 'bad' }, { cookie: '' }]
  for (const overrides of invalidHeaders) {
    const result = await send(path, payload, overrides)
    assert.ok([401, 403].includes(result.statusCode), result.body)
    assert.doesNotMatch(result.body, /offline-mock-only/)
  }
  for (const body of [payload, { id, retry: true }]) {
    const result = await send(path, body)
    assert.equal(result.statusCode, 200)
    assert.match(String(result.headers['cache-control']), /no-store/)
    assert.deepEqual(result.json().credentials, { username: credentials.username, password: secret, instance, expiry: credentials.expiry })
  }
  assert.equal(requests.filter(r => r.operation === 'prepare-credentials').length, 1)
  assert.doesNotMatch(JSON.stringify(live.state), /offline-mock-only/)
  assert.equal((await send(path, { id: '00000000', retry: false })).statusCode, 409)
  clock = deadline + 1
  assert.equal((await send(path, payload)).statusCode, 409)
})

test('verified 409-era status recovers without clearing authorization and RDP acknowledges its real listener', async () => {
  const saved = {
    ...initial(), phase: 'ready' as const, configuration: { ...defaults, project: 'test-project' },
    plan: { id, hash, text: '', approved: true }, credentialsApproved: true, credentialState: 'ready' as const,
    provisioning: 'RUNNING', startedAt: now, deadline, instance,
  }
  let listening = true
  const ended = now + 15 * 60_000
  const live = new LiveSession(saved, () => {}, async r => {
    if (r.operation === 'inspect') return { ...winner, rdpListening: listening }
    if (r.operation === 'rdp') return { launched: true }
    if (r.operation === 'stop') return { ...winner, journal: 'SESSION_CLEAN', infrastructure: 'SESSION_CLEAN', vmEndedUtc: new Date(ended).toISOString() }
    throw new Error('Unexpected mock request')
  })
  live.connect('rdp', now)
  await settle()
  assert.match(live.state.events.at(-1)!.text, /owned IAP tunnel is listening/)
  live.tick(now + 20_000)
  await settle()
  assert.equal(live.state.connection, 'rdp')
  listening = false
  live.tick(now + 40_000)
  await settle()
  assert.equal(live.state.connection, 'disconnected')
  live.stop(now)
  await settle()
  assert.equal(live.state.history[0].vmEndedAt, ended)
  assert.equal(live.state.history[0].cost, 0.32)
  assert.equal(live.state.credentialState, 'unavailable')
  await assert.rejects(live.windowsCredentials(id, false, now), /unavailable/)
})
