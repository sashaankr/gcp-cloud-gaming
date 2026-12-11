import { useEffect, useRef } from 'react'
import { FiX } from 'react-icons/fi'
import type { ReactNode } from 'react'

export function Modal({ title, close, children }: { title: string; close: () => void; children: ReactNode }) {
  const dialog = useRef<HTMLDialogElement>(null)
  useEffect(() => { dialog.current?.showModal() }, [])
  return <dialog ref={dialog} aria-labelledby="dialog-title" onCancel={event => { event.preventDefault(); close() }}>
    <header><h2 id="dialog-title">{title}</h2><button className="icon-button" aria-label="Close dialog" onClick={close}><FiX/></button></header>
    {children}
  </dialog>
}
