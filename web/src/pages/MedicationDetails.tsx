import { useCallback, useState, type FormEvent } from 'react'
import { Link, useNavigate, useParams } from 'react-router'
import { ErrorText, Field, LoadError } from '../components'
import { formatDate } from '../lib/recipients'
import {
  doseToConfirm, listMedications, parseQuantity, recordAsNeeded, recordCount, recordPurchase, stopMedication,
  type DoseToConfirm, type Medication,
} from '../lib/medications'
import { useAction } from '../lib/useAction'
import { useLoad } from '../lib/useLoad'
import { Supply } from './Medications'

type Panel = 'purchase' | 'count' | 'intake' | 'stop' | null

export function MedicationDetails() {
  const { id: recipientId, medicationId } = useParams()
  const { data, error, load } = useLoad(
    useCallback(async () => {
      const all = await listMedications(recipientId!)
      return { medication: all.find((m) => m.id === medicationId) }
    }, [recipientId, medicationId]),
  )
  const [panel, setPanel] = useState<Panel>(null)
  const [dose, setDose] = useState<DoseToConfirm | null>(null)
  const [saved, setSaved] = useState(false)
  const { busy, error: actionError, run } = useAction()
  const navigate = useNavigate()
  const back = `/osoba/${recipientId}/leki`
  const m = data?.medication

  function open(next: Panel) {
    void run(async () => {
      setSaved(false)
      if (next === 'count') setDose(await doseToConfirm(medicationId!))
      setPanel(next)
    })
  }

  async function done() {
    setPanel(null)
    setSaved(true)
    await load()
  }

  return (
    <>
      <p><Link to={back}>← Leki</Link></p>
      <LoadError error={error} retry={load} />
      {!data && !error && <p role="status">Wczytuję…</p>}
      {data && !m && <p>Nie znaleziono tego leku.</p>}
      {m && (
        <>
          <h1>{m.name} {m.strength}</h1>
          <div className="card">
            <Supply medication={m} />
            {m.instructions && <p>{m.instructions}</p>}
            {m.end_date && <p>Przyjmować do: {formatDate(m.end_date)}</p>}
          </div>
          {saved && <p role="status" className="taken">✓ Zapisano.</p>}
          <ErrorText>{actionError}</ErrorText>
          {panel === null && m.is_active && (
            <>
              {m.is_as_needed && <button disabled={busy} onClick={() => open('intake')}>Zapisz wziętą dawkę</button>}
              <button disabled={busy} onClick={() => open('purchase')}>Dodaj kupione opakowanie</button>
              <button className="secondary" disabled={busy} onClick={() => open('count')}>Przelicz zapas</button>
              <Link className="button secondary" to="edytuj">Zmień lek lub godziny</Link>
              <button className="danger" disabled={busy} onClick={() => open('stop')}>Zakończ przyjmowanie</button>
            </>
          )}
          {(panel === 'purchase' || panel === 'count' || panel === 'intake') && (
            <QuantityForm key={panel} kind={panel} medication={m} dose={panel === 'count' ? dose : null} onDone={done} onCancel={() => setPanel(null)} />
          )}
          {panel === 'stop' && (
            <div className="card" role="alert">
              <p>Zakończyć przyjmowanie „{m.name}”? Lek zniknie z planu dnia, a historia zostanie.</p>
              <button
                className="danger"
                disabled={busy}
                onClick={() => void run(async () => {
                  await stopMedication(m.id)
                  await navigate(back)
                })}
              >
                Tak, zakończ
              </button>
              <button className="secondary" disabled={busy} onClick={() => setPanel(null)}>Nie</button>
            </div>
          )}
        </>
      )}
    </>
  )
}

const TEXTS = {
  purchase: { title: 'Kupione opakowanie', label: 'Ile dokupiono?' },
  count: { title: 'Przelicz zapas', label: 'Ile jest teraz w opakowaniu?' },
  intake: { title: 'Wzięta dawka', label: 'Ile wzięto?' },
}

function QuantityForm(props: {
  kind: keyof typeof TEXTS
  medication: Medication
  dose: DoseToConfirm | null
  onDone: () => Promise<void>
  onCancel: () => void
}) {
  const { kind, medication: m, dose } = props
  // One id per opened form: pressing again after a lost connection saves it once.
  const [operationId] = useState(() => crypto.randomUUID())
  const [text, setText] = useState('')
  const [taken, setTaken] = useState<boolean | null>(null)
  const { busy, error, setError, run } = useAction()

  function submit(event: FormEvent) {
    event.preventDefault()
    const quantity = parseQuantity(text)
    if (quantity === null || (quantity === 0 && kind !== 'count')) return setError('Wpisz liczbę, np. 30 albo 0,5.')
    if (dose && taken === null) return setError('Zaznacz, czy dawka została już wzięta.')
    void run(async () => {
      if (kind === 'purchase') await recordPurchase(m.id, quantity, operationId)
      else if (kind === 'intake') await recordAsNeeded(m.id, quantity, operationId)
      else await recordCount(m.id, quantity, operationId, dose, taken)
      await props.onDone()
    })
  }

  return (
    <form className="card" onSubmit={submit}>
      <h2>{TEXTS[kind].title}</h2>
      <Field label={`${TEXTS[kind].label} (${m.unit})`} inputMode="decimal" autoComplete="off" autoFocus value={text} onChange={(e) => setText(e.target.value)} />
      {dose && (
        <fieldset>
          <legend>Czy dawka z godziny {dose.local_time} została już wzięta?</legend>
          <label className="choice"><input type="radio" name="taken" checked={taken === true} onChange={() => setTaken(true)} /> Tak</label>
          <label className="choice"><input type="radio" name="taken" checked={taken === false} onChange={() => setTaken(false)} /> Nie, jest jeszcze w opakowaniu</label>
        </fieldset>
      )}
      <ErrorText>{error}</ErrorText>
      <button disabled={busy}>{busy ? 'Zapisuję…' : 'Zapisz'}</button>
      <button type="button" className="secondary" disabled={busy} onClick={props.onCancel}>Anuluj</button>
    </form>
  )
}
