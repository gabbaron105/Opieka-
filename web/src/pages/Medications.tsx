import { useCallback } from 'react'
import { Link, useParams } from 'react-router'
import { LoadError } from '../components'
import { formatQuantity, formatSchedule, listMedications, supplyMessage, type Medication } from '../lib/medications'
import { getRecipient } from '../lib/recipients'
import { useLoad } from '../lib/useLoad'

export function Medications() {
  const recipientId = useParams().id!
  const { data, error, load } = useLoad(
    useCallback(async () => {
      const [recipient, medications] = await Promise.all([getRecipient(recipientId), listMedications(recipientId)])
      return { recipient, medications }
    }, [recipientId]),
  )
  const active = data?.medications.filter((m) => m.is_active) ?? []
  const stopped = data?.medications.filter((m) => !m.is_active) ?? []

  return (
    <>
      <p><Link to="/">← Dzisiaj</Link></p>
      <h1>Leki{data?.recipient && `: ${data.recipient.full_name}`}</h1>
      <LoadError error={error} retry={load} />
      {!data && !error && <p role="status">Wczytuję…</p>}
      {data && !data.recipient && <p>Nie znaleziono tej osoby.</p>}
      {data?.recipient && (
        <>
          {active.length === 0 && <p>Nie ma tu jeszcze leków.</p>}
          <ul className="cards">
            {active.map((m) => (
              <li key={m.id} className="card">
                <h2>{m.name} {m.strength}</h2>
                <Supply medication={m} />
                <Link className="button secondary" to={m.id} aria-label={`Zapas i szczegóły: ${m.name}`}>Zapas i szczegóły</Link>
              </li>
            ))}
          </ul>
          <Link className="button" to="nowy">Dodaj lek</Link>
          {stopped.length > 0 && (
            <>
              <h2>Zakończone</h2>
              <ul>{stopped.map((m) => <li key={m.id}>{m.name} {m.strength}</li>)}</ul>
            </>
          )}
        </>
      )}
    </>
  )
}

export function Supply({ medication: m }: { medication: Medication }) {
  const message = supplyMessage(m.stock)
  const urgent = m.stock.status === 'low' || m.stock.status === 'out'
  return (
    <>
      {m.is_as_needed ? <p>Doraźnie, w razie potrzeby</p> : m.schedules.map((s) => <p key={s.id}>{formatSchedule(s, m.unit)}</p>)}
      {m.stock.quantity !== null && <p>Zapas: <strong>{formatQuantity(m.stock.quantity)} {m.unit}</strong></p>}
      {message && <p className={urgent ? 'warning' : undefined}>{message}</p>}
    </>
  )
}
