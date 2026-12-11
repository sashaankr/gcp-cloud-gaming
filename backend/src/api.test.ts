import { test } from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { createApi } from './api.ts'
import { initial, Session } from './session.ts'
import { openSession } from './storage.ts'
import { defaults } from './contracts.ts'
import type { Scenario, Snapshot } from './contracts.ts'

const port = 49117
const host = `127.0.0.1:${port}`
const sameOrigin = `http://${host}`

async function fixture(session = new Session(initial(), () => {}), clock = { now: 100_000 }) {
  const app = createApi(session, { port, clock: () => clock.now })
  const bootstrap = await app.inject({ url: '/api/bootstrap', headers: { host, 'x-gaming-bootstrap': '1' } })
  assert.equal(bootstrap.statusCode, 200)
  const cookie = String(bootstrap.headers['set-cookie']).split(';')[0]
  const headers = { host, cookie, origin: sameOrigin, 'x-gaming-csrf': bootstrap.json().csrf }
  return {
    app, clock, headers,
    async call(url: string, method: 'GET' | 'POST' | 'PUT' = 'GET', payload?: object) {
      const response = await app.inject({ url: `/api/${url}`, method, headers, payload })
      assert.equal(response.statusCode, 200, response.body)
      return response.json<Snapshot>()
    },
  }
}
type Fixture = Awaited<ReturnType<typeof fixture>>
async function start(context: Fixture, scenario: Scenario = 'success', streaming = false) {
  const configured = await context.call('configuration', 'PUT', { ...defaults, scenario, streaming })
  const planState = await context.call('plan', 'POST', { revision: configured.revision })
  const { id, hash } = planState.plan!
  assert.equal((await context.call('approve', 'POST', { id, hash })).phase, 'deploying')
  return { id, hash }
}
async function advance(context: Fixture, elapsed = 2600) {
  context.clock.now += elapsed
  return context.call('state')
}

test('loopback authentication, exact origin, CSRF and strict input contracts', async t => {
  const { app, headers } = await fixture()
  t.after(() => app.close())
  for (const [path, received, code] of [
    ['state', { host }, 401],
    ['state', { ...headers, host: 'rebound.invalid' }, 403],
    ['state', { ...headers, origin: 'http://other.invalid' }, 403],
    ['state', { ...headers, 'sec-fetch-site': 'cross-site' }, 403],
    ['bootstrap', { host, 'sec-fetch-site': 'cross-site', 'x-gaming-bootstrap': '1' }, 403],
    ['bootstrap', { host }, 401],
  ] as const) {
    const result = await app.inject({ url: `/api/${path}`, headers: received })
    assert.equal(result.statusCode, code)
  }
  assert.equal((await app.inject({ method: 'POST', url: '/api/stop', headers: { ...headers, 'x-gaming-csrf': 'invalid' } })).statusCode, 403)
  const { origin: _origin, ...missingOrigin } = headers
  assert.equal((await app.inject({ method: 'POST', url: '/api/stop', headers: missingOrigin })).statusCode, 403)
  for (const payload of [{ ...defaults, minutes: '60' }, { ...defaults, command: 'untrusted' }, { ...defaults, minutes: 481 }]) {
    assert.equal((await app.inject({ method: 'PUT', url: '/api/configuration', headers, payload })).statusCode, 400)
  }
  assert.equal((await app.inject({ method: 'POST', url: '/api/execute', headers, payload: { command: 'untrusted' } })).statusCode, 404)
})

test('approval checks the exact hash, invalidates on configuration change and rejects duplicate requests', async t => {
  const context = await fixture()
  const { app, headers } = context
  t.after(() => app.close())
  const plan = (await context.call('plan', 'POST', { revision: 0 })).plan!
  const approve = (hash: string, id = plan.id) => app.inject({ method: 'POST', url: '/api/approve', headers, payload: { id, hash } })
  assert.equal((await approve('0'.repeat(64))).statusCode, 409)
  const revised = await context.call('configuration', 'PUT', { ...defaults, minutes: 90 })
  assert.equal(revised.plan, null)
  assert.equal((await approve(plan.hash)).statusCode, 409)
  const newPlan = (await context.call('plan', 'POST', { revision: 1 })).plan!
  const attempts = await Promise.all([approve(newPlan.hash, newPlan.id), approve(newPlan.hash, newPlan.id)])
  assert.deepEqual(attempts.map(result => result.statusCode).sort(), [200, 409])
  assert.equal((await app.inject({ method: 'PUT', url: '/api/configuration', headers, payload: defaults })).statusCode, 409)
})

test('ordinary deployment, RDP, streaming readiness and verified cleanup', async t => {
  const context = await fixture()
  t.after(() => context.app.close())
  await start(context, 'success', true)
  assert.equal((await advance(context)).phase, 'installing')
  assert.equal((await context.call('connect/rdp','POST')).connection, 'rdp')
  assert.equal((await advance(context)).phase, 'awaiting-setup')
  assert.equal((await context.call('streaming/setup','POST')).phase, 'ready')
  assert.equal((await context.call('connect/moonlight','POST')).connection, 'moonlight')
  assert.equal((await context.call('stop','POST')).phase, 'cleaning')
  const clean = await advance(context)
  assert.equal(clean.phase, 'clean')
  assert.equal(clean.history[0].cleanup, 'verified')
  assert.equal(clean.connection, 'disconnected')
})

test('regional fallback waits for verification and stops on the first success', async t => {
  const context = await fixture()
  t.after(() => context.app.close())
  await start(context, 'capacity')
  const pending = await advance(context)
  assert.equal(pending.phase, 'fallback-cleanup')
  assert.equal(pending.region, 'Singapore')
  const fallback = await advance(context)
  assert.equal(fallback.phase, 'deploying')
  assert.equal(fallback.region, 'Taiwan')
  const winner = await advance(context, 5200)
  assert.equal(winner.phase, 'ready')
  assert.equal(winner.region, 'Taiwan')
})

for (const scenario of ['unexpected', 'fallback-cleanup', 'cleanup'] as const) {
  test(`${scenario} blocks deployments until cleanup is verified`, async t => {
    const context = await fixture()
    t.after(() => context.app.close())
    await start(context, scenario)
    if (scenario === 'cleanup') {
      await advance(context, 5200)
      await context.call('stop', 'POST')
    }
    const failed = await advance(context, 5200)
    assert.equal(failed.phase, 'cleanup-failed')
    assert.equal(failed.region, 'Singapore')
    assert.equal(failed.history.length, 0)
    const plan = await context.app.inject({
      method: 'POST', url: '/api/plan', headers: context.headers, payload: { revision: failed.revision },
    })
    assert.equal(plan.statusCode, 409)
    await context.call('stop', 'POST')
    const clean = await advance(context)
    assert.equal(clean.phase, 'clean')
    assert.equal(clean.history[0].outcome, scenario === 'cleanup' ? 'completed' : 'deployment failed')
  })
}

test('restart recovers interrupted deployment, original deadline, and interrupted cleanup', async t => {
  const directory = mkdtempSync(join(tmpdir(), 'gaming-api-test-'))
  t.after(() => rmSync(directory, { recursive: true, force: true }))
  const path = join(directory, 'session.json')
  const clock = { now: 1_000_000 }
  const first = await fixture(openSession(path), clock)
  const { id } = await start(first)
  await first.app.close()

  clock.now += 5200
  const second = await fixture(openSession(path), clock)
  const ready = await second.call('state')
  const deadline = ready.deadline!
  assert.equal(ready.plan?.id, id)
  assert.equal(ready.phase, 'ready')
  assert.equal(ready.startedAt, 1_002_600)
  assert.equal(deadline, 4_602_600)
  assert.equal((await advance(second, deadline - clock.now)).phase, 'cleaning')
  await second.app.close()

  clock.now += 2600
  const third = await fixture(openSession(path), clock)
  const clean = await third.call('state')
  assert.equal(clean.phase, 'clean')
  assert.equal(clean.history.length, 1)
  assert.equal(clean.history[0].cost, 1.28)
  await third.app.close()
})
