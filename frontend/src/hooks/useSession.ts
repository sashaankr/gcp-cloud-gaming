import { useCallback, useEffect, useRef, useState } from 'react'
import type { Snapshot } from '../../../backend/src/contracts'
import { getWindowsCredentials, json, login, mutate } from '../services/api'

export function useSession() {
  const [snapshot, setSnapshot] = useState<Snapshot>()
  const [error, setError] = useState('')
  const [liveEnabled, setLiveEnabled] = useState(false)
  const [online, setOnline] = useState(false)
  const [busy, setBusy] = useState(false)
  const pending = useRef(false)
  const csrf = useRef('')
  useEffect(() => {
    let stopped = false
    let source: EventSource | undefined
    let retry: number | undefined
    async function connect() {
      try {
        const session = await login()
        csrf.current = session.csrf
        if (!stopped) setLiveEnabled(session.liveEnabled)
        const state = await json<Snapshot>('/api/state')
        if (stopped) return
        setSnapshot(state)
        setError('')
        setOnline(true)
        source = new EventSource('/api/events')
        source.onmessage = message => setSnapshot(JSON.parse(message.data) as Snapshot)
        source.onerror = () => {
          source?.close()
          setOnline(false)
          setError('Connection to the local simulator was lost. Reconnecting…')
          retry = window.setTimeout(connect, 2000)
        }
      } catch (cause) {
        if (stopped) return
        setOnline(false)
        setError(cause instanceof Error ? cause.message : 'Local simulator unavailable.')
        retry = window.setTimeout(connect, 2000)
      }
    }
    void connect()
    return () => { stopped = true; source?.close(); window.clearTimeout(retry) }
  }, [])

  async function act(path: string, body?: object, method: 'POST' | 'PUT' = 'POST') {
    if (pending.current || !online) return false
    pending.current = true
    setBusy(true)
    setError('')
    try {
      await mutate(path, csrf.current, method, body)
      return true
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Local action failed.')
      return false
    } finally {
      pending.current = false
      setBusy(false)
    }
  }

  const loadCredentials = useCallback((id: string, retry: boolean, signal: AbortSignal) => getWindowsCredentials(id, retry, csrf.current, signal), [])

  return { snapshot, error, online, busy, liveEnabled, act, loadCredentials }
}
