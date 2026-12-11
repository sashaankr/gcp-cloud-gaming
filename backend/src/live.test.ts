import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createApi } from './api.ts'
import { defaults } from './contracts.ts'
import { LiveSession } from './live.ts'
import type { BridgeRequest } from './powershell.ts'
import { initial, Session } from './session.ts'

const id = '1234abcd'
const hash = '1'.repeat(64)
const now = Date.now()
const config = { ...defaults, project: 'test-project', streaming: true }
const batch = {
  id, hash, candidates: [
    { zone: 'asia-southeast1-c', instance: `gcp-cloud-gaming-f${id}-1`, hash: '2'.repeat(64) },
    { zone: 'asia-east1-b', instance: `gcp-cloud-gaming-f${id}-2`, hash: '3'.repeat(64) },
  ],
}
const winner = {
  id, journal: 'WINNER', zone: 'asia-east1-b', instance: `gcp-cloud-gaming-f${id}-2`,
  machine: config.machine, minutes: config.minutes, project: config.project, streaming: true,
  infrastructure: 'RUNNING', guest: 'ready', checks: { L4: true },
  startUtc: new Date(now).toISOString(), endUtc: new Date(now + 3_600_000).toISOString(),
}
const cleaned = { ...winner, journal: 'SESSION_CLEAN', infrastructure: 'SESSION_CLEAN' }
const settle = () => new Promise<void>(resolve => setImmediate(resolve))

function mock() {
  const calls: BridgeRequest[] = []
  const replies: Partial<Record<BridgeRequest['operation'], unknown>> = {
    discover: { journal: 'NONE' }, plan: batch, apply: winner, inspect: winner, stop: cleaned,
    rdp: { connected: true }, moonlight: { connected: true },
  }
  let saved = initial()
  const live = new LiveSession(saved, s => { saved = s }, async request => {
    calls.push(request)
    const result = replies[request.operation]
    if (result instanceof Error) throw result
    return result
  })
  return { calls, replies, live, saved: () => saved }
}

async function review(live: LiveSession) {
  live.tick(now)
  await settle()
  live.configure(config)
  live.plan(live.state.revision, now)
  await settle()
  assert.equal(live.state.phase, 'review')
}

test('live review is immutable across approval and one worker owns deployment', async () => {
  const { live, calls } = mock()
  await review(live)
  live.configure({ ...config, minutes: 75 })
  assert.throws(() => live.approve(id, hash, now))
  live.plan(live.state.revision, now)
  await settle()
  assert.throws(() => live.approve(id, '0'.repeat(64), now))
  live.approve(id, hash, now)
  assert.throws(() => live.approve(id, hash, now))
  assert.throws(() => live.configure(config))
  assert.equal(live.switchable, false)
  await settle()
  assert.equal(calls.filter(c => c.operation === 'apply').length, 1)
  assert.equal(live.state.instance, winner.instance)
  assert.equal(live.state.region, 'Taiwan')
  assert.equal(live.state.deadline, now + 3_600_000)
  assert.equal(live.state.checks?.L4, true)
})

test('changed plan output or deployment failure cannot start another worker', async () => {
  const { live, calls, replies } = mock()
  live.tick(now)
  await settle()
  live.configure(config)
  replies.plan = { ...batch, candidates: batch.candidates.toReversed() }
  live.plan(live.state.revision, now)
  await settle()
  assert.equal(live.state.phase, 'idle')
  assert.throws(() => live.approve(id, hash, now))
  assert.equal(calls.filter(c => c.operation === 'apply').length, 0)
  replies.plan = batch
  replies.apply = new Error('Sensitive test payload')
  live.plan(live.state.revision, now)
  await settle()
  live.approve(id, hash, now)
  await settle()
  assert.equal(live.state.phase, 'cleanup-failed')
  assert.doesNotMatch(JSON.stringify(live.state), /Sensitive test payload/)
  assert.throws(() => live.plan(live.state.revision, now))
})

test('status recovery uses Google deadline and keeps bootstrap timeout, RDP and cleanup failures recoverable', async () => {
  const { live, replies, saved } = mock()
  await review(live)
  live.approve(id, hash, now)
  await settle()
  const history = saved()
  const recovered = new LiveSession(history, () => {}, async request => {
    const result = replies[request.operation]
    if (result instanceof Error) throw result
    return result
  })
  replies.inspect = { ...winner, guest: 'installing', startUtc: new Date(now - 26 * 60_000).toISOString() }
  recovered.tick(now + 15_000)
  await settle()
  assert.equal(recovered.state.deadline, now + 3_600_000)
  assert.match(recovered.state.notice!, /25 minutes/)
  replies.rdp = new Error('Tunnel failure')
  recovered.connect('rdp', now)
  await settle()
  assert.match(recovered.state.notice!, /local connection failed/)
  replies.inspect = { ...winner, infrastructure: 'VM_ABSENT_CLEANUP_PENDING' }
  recovered.tick(now + 3_612_000)
  await settle()
  assert.equal(recovered.state.phase, 'cleaning')
  replies.stop = new Error('Cleanup did not verify')
  recovered.stop(now)
  await settle()
  assert.equal(recovered.state.phase, 'cleanup-failed')
  replies.stop = cleaned
  recovered.stop(now)
  await settle()
  assert.equal(recovered.state.phase, 'clean')
  assert.equal(recovered.state.history[0].mode, 'live')
})

test('an API running in simulation cannot reach the live bridge and cannot switch while deploying', async t => {
  const { live, calls } = mock()
  const sim = new Session(initial(), () => {})
  const host = '127.0.0.1:49118'
  const app = createApi(sim, { port: 49118, live, clock: () => now })
  t.after(() => app.close())
  const bootstrap = await app.inject({ url: '/api/bootstrap', headers: { host, 'x-gaming-bootstrap': '1' } })
  const headers = { host, origin: `http://${host}`, cookie: String(bootstrap.headers['set-cookie']).split(';')[0], 'x-gaming-csrf': bootstrap.json().csrf }
  const plan = await app.inject({ url: '/api/plan', method: 'POST', headers, payload: { revision: 0 } })
  const reviewed = plan.json().plan
  const started = await app.inject({ url: '/api/approve', method: 'POST', headers, payload: { id: reviewed.id, hash: reviewed.hash } })
  assert.equal(started.statusCode, 200)
  const switching = await app.inject({ url: '/api/mode', method: 'POST', headers, payload: { mode: 'live' } })
  assert.equal(switching.statusCode, 409)
  assert.equal(calls.length, 0)
})

test('an interrupted in-flight run remains locked until its journal can be reconciled', async () => {
  const { live, saved } = mock()
  await review(live)
  live.approve(id, hash, now)
  const starting = structuredClone(saved())
  let locked = true
  const recovered = new LiveSession(starting, () => {}, async () => ({ ...winner, journal: 'START', locked }))
  recovered.tick(now + 15000)
  await settle()
  assert.equal(recovered.state.phase, 'deploying')
  assert.equal(recovered.switchable, false)
  assert.throws(() => recovered.plan(recovered.state.revision, now))
  locked = false
  recovered.tick(now + 30000)
  await settle()
  assert.equal(recovered.state.phase, 'cleanup-failed')
})
