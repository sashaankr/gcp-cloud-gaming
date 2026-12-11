import type { Snapshot } from '../../../backend/src/contracts'

export async function json<T>(path: string, options?: RequestInit): Promise<T> {
  const response = await fetch(path, options)
  if (!response.ok) {
    const problem = await response.json().catch(() => ({})) as { message?: string }
    throw new Error(problem.message || 'The local simulator is unavailable.')
  }
  return response.json() as Promise<T>
}

export function login() {
  return json<{ csrf: string; liveEnabled: boolean }>('/api/bootstrap', { headers: { 'X-Gaming-Bootstrap': '1' } })
}

export function mutate(path: string, csrf: string, method: 'POST' | 'PUT', body?: object) {
  return json<Snapshot>(`/api/${path}`, {
    method,
    headers: { 'X-Gaming-CSRF': csrf, ...(body ? { 'Content-Type': 'application/json' } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  })
}
