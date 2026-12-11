import { homedir } from 'node:os'
import { isAbsolute, join, resolve } from 'node:path'

export function runtimeRoot() {
  const override = process.env.CLOUD_GAMING_RUNTIME_ROOT
  if (override && !isAbsolute(override)) throw new Error('The gaming runtime path must be absolute.')
  return override ? resolve(override) : join(process.env.LOCALAPPDATA ?? join(homedir(), 'AppData', 'Local'), 'CloudGaming')
}
