import { useEffect, useRef, useState } from 'react'
import { Button } from '@chakra-ui/react'
import { FiCopy, FiEye, FiEyeOff, FiMonitor, FiShield } from 'react-icons/fi'
import type { CredentialState, WindowsCredentials as Credential } from '../../../backend/src/contracts'
import { Modal } from './Modal'

type Result = { state: CredentialState; credentials?: Credential }
type Props = {
  load: (retry: boolean, signal: AbortSignal) => Promise<Result>
  status?: CredentialState
  deadline: number
  close: () => void
  connect: () => void
  disabled: boolean
}
const messages: Record<CredentialState, string> = {
  pending: 'Preparing the credentials approved for this session…',
  ready: 'Use these credentials in the Remote Desktop sign-in window.',
  retry: 'Credentials could not be retrieved. Retry when the VM is available.',
  blocked: 'The password reset result could not be verified. Automatic reset is blocked to protect this session.',
  unavailable: 'Credentials are unavailable for this session.',
}

export function WindowsCredentials({ load, status, deadline, close, connect, disabled }: Props) {
  const [data, setData] = useState<Credential>()
  const [state, setState] = useState<CredentialState>('pending')
  const [visible, setVisible] = useState(false)
  const [feedback, setFeedback] = useState('')
  const [retry, setRetry] = useState(0)
  const [expired, setExpired] = useState(false)
  const requestRetry = useRef(false)
  useEffect(() => {
    const controller = new AbortController()
    const requested = requestRetry.current
    requestRetry.current = false
    function poll(allowRetry: boolean) {
      return load(allowRetry, controller.signal).then(result => {
        if (controller.signal.aborted) return
        setState(result.state)
        if (result.state === 'ready' && result.credentials) setData(result.credentials)
        else { setData(undefined); setVisible(false) }
      }).catch(() => {
        if (!controller.signal.aborted) { setData(undefined); setVisible(false); setState('retry') }
      })
    }
    void poll(requested)
    return () => controller.abort()
  }, [load, status, retry])

  useEffect(() => {
    const end = Math.min(deadline, data ? Date.parse(data.expiry) : deadline)
    const timer = window.setTimeout(() => {
      setData(undefined)
      setVisible(false)
      setFeedback('')
      setExpired(true)
    }, Math.max(0, end - Date.now()))
    return () => window.clearTimeout(timer)
  }, [deadline, data])

  async function copy(field: 'username' | 'password') {
    if (expired || !data || Date.now() >= Math.min(deadline, Date.parse(data.expiry))) return
    try {
      await navigator.clipboard.writeText(data[field])
      setFeedback(field === 'password' ? 'Password copied. Clear your clipboard after signing in.' : 'Username copied.')
    } catch { setFeedback('Clipboard access was blocked by the browser.') }
  }

  return <Modal title="Windows credentials" close={close}>
    <p className="muted credential-intro"><FiShield aria-hidden="true"/> Available only for this approved session.</p>
    <p className={state === 'blocked' ? 'danger' : 'muted'} role="status">
      {expired ? 'This Windows session has expired.' : messages[state]}
    </p>
    {!expired && data && <dl className="credential-details">
      <dt>Instance</dt><dd>{data.instance}</dd>
      <dt>Session expiry</dt><dd><time dateTime={data.expiry}>{new Date(data.expiry).toLocaleString()}</time></dd>
      <dt>Username</dt><dd className="credential-row"><code>{data.username}</code><Button className="secondary" onClick={() => { void copy('username') }}><FiCopy/> Copy username</Button></dd>
      <dt>Password</dt><dd className="credential-row">
        <code aria-label={visible ? undefined : 'Masked password'}>{visible ? data.password : '••••••••••••'}</code>
        <Button className="secondary" onClick={() => setVisible(value => !value)}>{visible ? <FiEyeOff/> : <FiEye/>}{visible ? 'Hide password' : 'Show password'}</Button>
        <Button className="secondary" onClick={() => { void copy('password') }}><FiCopy/> Copy password</Button>
      </dd>
    </dl>}
    {feedback && <p className="muted" role="status">{feedback}</p>}
    <div className="dialog-actions">
      {!expired && state === 'retry' && <Button className="secondary" disabled={disabled} onClick={() => {
        requestRetry.current = true
        setState('pending')
        setRetry(n => n + 1)
      }}>Retry</Button>}
      <Button className="primary" disabled={disabled || expired} onClick={connect}><FiMonitor/> Connect RDP</Button>
    </div>
  </Modal>
}
