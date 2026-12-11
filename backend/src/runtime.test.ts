import assert from 'node:assert/strict'
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { requiresLiveRecovery } from './runtime.ts'

test('only unfinished live state or journals trigger live startup', t => {
  const root = mkdtempSync(join(tmpdir(), 'gaming-startup-'))
  t.after(() => rmSync(root, { recursive: true, force: true }))
  const dashboard = join(root, 'dashboard')
  const run = join(root, 'sessions', '1234abcd')
  mkdirSync(dashboard)
  mkdirSync(run, { recursive: true })
  writeFileSync(join(dashboard, 'mode'), 'live')
  const save = (phase: string) => writeFileSync(join(dashboard, 'live.json'), JSON.stringify({ snapshot: { phase } }))
  save('review')
  assert.equal(requiresLiveRecovery(root), false)
  save('cleanup-failed')
  assert.equal(requiresLiveRecovery(root), true)
  save('clean')
  const journal = join(run, 'execution.log')
  writeFileSync(journal, '0 START zone vm\n')
  assert.equal(requiresLiveRecovery(root), true)
  writeFileSync(journal, '0 START zone vm\n1 SESSION_CLEAN zone vm\n')
  assert.equal(requiresLiveRecovery(root), false)
})
