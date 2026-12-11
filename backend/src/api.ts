import Fastify from 'fastify'
import staticFiles from '@fastify/static'
import { randomBytes } from 'node:crypto'
import { scenarios } from './contracts.ts'
import type { Configuration } from './contracts.ts'
import type { LiveSession } from './live.ts'
import { Conflict, Session } from './session.ts'

const closedObject = (properties: Record<string, object>) => ({
  type: 'object', properties, required: Object.keys(properties), additionalProperties: false,
})
const revisionSchema = closedObject({ revision: { type: 'integer', minimum: 0 } })
const configSchema = closedObject({
  machine: { enum: ['g2-standard-4', 'g2-standard-8'] },
  region: { enum: ['Singapore', 'Taiwan'] },
  minutes: { type: 'integer', minimum: 15, maximum: 480 },
  streaming: { type: 'boolean' },
  project: { type: 'string', pattern: '^([a-z][a-z0-9-]{4,28}[a-z0-9])?$' },
  scenario: { enum: scenarios },
})
const credentialApprovalSchema = {
  type: 'object', additionalProperties: false, required: ['id', 'hash'],
  properties: { id: { type: 'string', pattern: '^[a-f0-9]{8}$' }, hash: { type: 'string', pattern: '^[a-f0-9]{64}$' }, generateCredentials: { type: 'boolean' } },
}
const approvalSchema = closedObject({
  id: { type: 'string', pattern: '^[a-f0-9]{8}$' },
  hash: { type: 'string', pattern: '^[a-f0-9]{64}$' },
})
const cookieName = 'gaming_local_session'

export function createApi(simulation: Session, options: {
  port: number; dist?: string; clock?: () => number; live?: LiveSession
  initialMode?: 'simulation' | 'live'; saveMode?: (mode: 'simulation' | 'live') => void
}) {
  let session: Session = options.initialMode === 'live' && options.live ? options.live : simulation
  const mode = () => session === simulation ? 'simulation' : 'live'
  const now = options.clock ?? Date.now
  const host = `127.0.0.1:${options.port}`
  const origin = `http://${host}`
  const token = randomBytes(32).toString('hex')
  const csrf = randomBytes(32).toString('hex')
  const app = Fastify({ bodyLimit: 4096, ajv: { customOptions: { coerceTypes: false, removeAdditional: false } } })
  const clients = new Set<import('node:http').ServerResponse>()
  let published = session.state

  function publish() {
    if (published === session.state) return
    published = session.state
    for (const client of clients) {
      if (!client.write(`data: ${JSON.stringify(published)}\n\n`)) client.destroy()
    }
  }

  const timer = setInterval(() => {
    try {
      session.tick(now())
      publish()
    } catch {
      for (const client of clients) client.destroy()
    }
  }, 500)
  timer.unref()
  app.addHook('preClose', async () => {
    clearInterval(timer)
    for (const client of clients) client.end()
  })
  app.addHook('onRequest', async (req, reply) => {
    reply.header('X-Content-Type-Options', 'nosniff')
    reply.header('Referrer-Policy', 'no-referrer')
    reply.header('Content-Security-Policy', "default-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'")
    if (req.headers.host !== host) return reply.code(403).send({ message: 'Invalid host.' })
    if (!req.url.startsWith('/api/')) return
    reply.header('Cache-Control', 'no-store')
    const source = req.headers.origin
    if ((source !== undefined && source !== origin) ||
        (req.headers['sec-fetch-site'] && req.headers['sec-fetch-site'] !== 'same-origin')) {
      return reply.code(403).send({ message: 'Invalid origin.' })
    }
    if (req.method === 'GET' && req.url === '/api/bootstrap' && req.headers['x-gaming-bootstrap'] === '1') return
    const cookies = req.headers.cookie?.split(';').map(value => value.trim())
    if (!cookies?.includes(`${cookieName}=${token}`)) return reply.code(401).send({ message: 'Open the local dashboard to authenticate.' })
    if (req.method !== 'GET' && (source !== origin || req.headers['x-gaming-csrf'] !== csrf)) {
      return reply.code(403).send({ message: 'Invalid request verification.' })
    }
  })
  app.setErrorHandler((error, _req, reply) => {
    const status = error instanceof Conflict ? 409 : (error as { statusCode?: number }).statusCode === 400 ? 400 : 500
    reply.code(status).send({ message: error instanceof Conflict ? error.message : status === 400 ? 'Invalid request.' : 'The local simulator could not update its state.' })
  })

  app.get('/api/bootstrap', async (_req, reply) => {
    reply.header('Set-Cookie', `${cookieName}=${token}; HttpOnly; SameSite=Strict; Path=/api`)
    return { csrf, mode: mode(), liveEnabled: Boolean(options.live) }
  })
  app.post<{ Body: { mode: 'simulation' | 'live' } }>('/api/mode', {
    schema: { body: closedObject({ mode: { enum: ['simulation', 'live'] } }) },
  }, req => {
    if (!options.live) throw new Conflict('Live integration has not been enabled for this server.')
    if (req.body.mode === mode()) return session.state
    if (!['idle', 'review', 'clean'].includes(session.state.phase) ||
        (session === options.live && !options.live.switchable)) {
      throw new Conflict('Mode is locked during active or unresolved work.')
    }
    session.discardReview()
    options.saveMode?.(req.body.mode)
    session = req.body.mode === 'live' ? options.live : simulation
    session.tick(now())
    publish()
    return session.state
  })
  app.post<{ Body: { id: string; hash: string } }>('/api/review', { schema: { body: approvalSchema } }, async req => {
    if (!options.live || session !== options.live) throw new Conflict('Local review is available only in live mode.')
    await options.live.openReview(req.body.id, req.body.hash)
    return session.state
  })
  app.get('/api/preflight', async () => {
    if (!options.live || session !== options.live) throw new Conflict('Preflight is available only in live mode.')
    return options.live.preflight()
  })
  app.get('/api/state', async () => {
    session.tick(now())
    publish()
    return session.state
  })
  app.get('/api/events', async (_req, reply) => {
    if (clients.size >= 8) return reply.code(429).send({ message: 'Too many dashboard tabs are listening.' })
    session.tick(now())
    publish()
    reply.hijack()
    for (const [key, value] of Object.entries(reply.getHeaders())) {
      if (value !== undefined) reply.raw.setHeader(key, value)
    }
    reply.raw.setHeader('Content-Type', 'text/event-stream')
    reply.raw.flushHeaders()
    reply.raw.write(`data: ${JSON.stringify(session.state)}\n\n`)
    clients.add(reply.raw)
    const heartbeat = setInterval(() => { reply.raw.write(': heartbeat\n\n') }, 15000)
    reply.raw.once('close', () => {
      clearInterval(heartbeat)
      clients.delete(reply.raw)
    })
  })

  const run = (action: () => void) => {
    session.tick(now())
    publish()
    action()
    publish()
    return session.state
  }
  app.put<{ Body: Configuration }>('/api/configuration', { schema: { body: configSchema } }, req => run(() => { session.configure(req.body) }))
  app.post<{ Body: { revision: number } }>('/api/plan', { schema: { body: revisionSchema } }, req => run(() => { session.plan(req.body.revision, now()) }))
  app.post<{ Body: { id: string; hash: string; generateCredentials?: boolean } }>('/api/approve', { schema: { body: credentialApprovalSchema } }, req => run(() => {
    const { id, hash, generateCredentials } = req.body
    if (options.live && session === options.live) options.live.approve(id, hash, now(), generateCredentials === true)
    else session.approve(id, hash, now())
  }))
  app.post('/api/stop', () => run(() => { session.stop(now()) }))
  app.post('/api/streaming/setup', () => run(() => { session.setup(now()) }))
  app.post<{ Body: { id: string; retry: boolean } }>('/api/connect/credentials', {
    schema: { body: closedObject({ id: { type: 'string', pattern: '^[a-f0-9]{8}$' }, retry: { type: 'boolean' } }) },
  }, async (req, reply) => {
    reply.header('Cache-Control', 'no-store, private, max-age=0').header('Pragma', 'no-cache')
    if (!options.live || session !== options.live) throw new Conflict('Credentials are available only in live mode.')
    return options.live.windowsCredentials(req.body.id, req.body.retry, now())
  })
  app.post('/api/connect/rdp', () => run(() => { session.connect('rdp', now()) }))
  app.post('/api/connect/moonlight', () => run(() => { session.connect('moonlight', now()) }))

  if (options.dist) {
    app.register(staticFiles, { root: options.dist, index: 'index.html' })
  }
  return app
}
