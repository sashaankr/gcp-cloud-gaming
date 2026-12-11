import { readFileSync, readdirSync } from 'node:fs'
import { homedir } from 'node:os'
import { isAbsolute, join, resolve } from 'node:path'

export function runtimeRoot() {
  const override = process.env.CLOUD_GAMING_RUNTIME_ROOT
  if (override && !isAbsolute(override)) throw new Error('The gaming runtime path must be absolute.')
  return override ? resolve(override) : join(process.env.LOCALAPPDATA ?? join(homedir(), 'AppData', 'Local'), 'CloudGaming')
}

export function requiresLiveRecovery(root: string): boolean {
  function read(path: string): string | undefined {
    try { return readFileSync(path, 'utf8') }
    catch (error) { if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error }
  }
  const saved = read(join(root, 'dashboard', 'live.json'))
  if (saved) {
    const phase = JSON.parse(saved).snapshot?.phase
    if (!['idle', 'review', 'clean'].includes(phase)) return true
  }
  function readSessions(path: string) {
    try { return readdirSync(path, { withFileTypes: true }) }
    catch (error) {
      if ((error as NodeJS.ErrnoException).code === 'ENOENT') return []
      throw error
    }
  }
  const sessions = join(root, 'sessions')
  const entries = readSessions(sessions)
  return entries.some(entry => {
    if (!entry.isDirectory() || !/^[a-f0-9]{8}$/.test(entry.name)) return false
    const journal = read(join(sessions, entry.name, 'execution.log'))
    return Boolean(journal && !/ (?:CLEAN|SESSION_CLEAN) /.test(journal.trimEnd().split(/\r?\n/).at(-1) ?? ''))
  })
}
