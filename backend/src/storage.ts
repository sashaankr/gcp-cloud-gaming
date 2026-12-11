import { readFileSync, writeFileSync, renameSync, mkdirSync } from 'node:fs'
import { dirname } from 'node:path'
import { initial, Session } from './session.ts'
import type { Snapshot } from './contracts.ts'

export function openSession(path: string, create: (snapshot: Snapshot, save: (snapshot: Snapshot) => void) => Session = (snapshot, save) => new Session(snapshot, save)) {
  let saved = initial()
  try {
    const stored = JSON.parse(readFileSync(path, 'utf8'))
    if (stored.version !== 1 || !stored.snapshot?.configuration || !Array.isArray(stored.snapshot.history)) {
      throw new Error('Unrecognized simulator state. Preserve the record for inspection.')
    }
    saved = stored.snapshot
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error
  }
  return create(saved, (snapshot: Snapshot) => {
    mkdirSync(dirname(path), { recursive: true })
    writeFileSync(`${path}.tmp`, JSON.stringify({ version: 1, snapshot }), { mode: 0o600 })
    renameSync(`${path}.tmp`, path)
  })
}
