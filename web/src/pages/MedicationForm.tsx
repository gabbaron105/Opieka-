import { useEffect, useState, type FormEvent } from 'react'
import { Link, useNavigate, useParams } from 'react-router'
import { ErrorText, Field, TextArea } from '../components'
import { errorMessage } from '../lib/errors'
import {
  ALL_DAYS, UNITS, createMedication, dayName, listMedications, toInput, updateMedication, validateMedication,
  type EntryInput, type Medication, type MedicationInput,
} from '../lib/medications'
import { useAction } from '../lib/useAction'

const NEW: MedicationInput = {
  name: '', strength: '', unit: 'tabl.', instructions: '', end_date: '', warning_days: '7', is_as_needed: false,
  entries: [{ time: '08:00', quantity: '1', days: ALL_DAYS }], initial_quantity: '',
}

export function MedicationForm() {
  const { id: recipientId, medicationId } = useParams()
  const [newId] = useState(() => crypto.randomUUID())
  const [before, setBefore] = useState<Medication | null>(null)
  const [input, setInput] = useState<MedicationInput | null>(medicationId ? null : NEW)
  const [fromTomorrow, setFromTomorrow] = useState(true)
  const [loadError, setLoadError] = useState<string | null>(null)
  const { busy, error, setError, run } = useAction()
  const navigate = useNavigate()
  const back = `/osoba/${recipientId}/leki${medicationId ? `/${medicationId}` : ''}`

  useEffect(() => {
    if (!medicationId) return
    let active = true
    listMedications(recipientId!).then(
      (all) => {
        if (!active) return
        const found = all.find((m) => m.id === medicationId)
        if (!found) return setLoadError('Nie znaleziono tego leku.')
        setBefore(found)
        setInput(toInput(found))
      },
      (e: unknown) => active && setLoadError(errorMessage(e)),
    )
    return () => {
      active = false
    }
  }, [recipientId, medicationId])

  if (loadError) return <><ErrorText>{loadError}</ErrorText><Link to={back}>Wróć</Link></>
  if (!input) return <p role="status">Wczytuję…</p>

  const set = (change: Partial<MedicationInput>) => setInput({ ...input, ...change })
  const setEntry = (index: number, change: Partial<EntryInput>) =>
    set({ entries: input.entries.map((e, i) => (i === index ? { ...e, ...change } : e)) })

  function submit(event: FormEvent) {
    event.preventDefault()
    if (!input) return
    const problem = validateMedication(input, !before)
    if (problem) return setError(problem)
    void run(async () => {
      if (before) await updateMedication(before, input, fromTomorrow)
      else await createMedication(newId, recipientId!, input)
      await navigate(back)
    })
  }

  return (
    <>
      <h1>{before ? 'Zmień lek' : 'Dodaj lek'}</h1>
      <form onSubmit={submit}>
        <Field label="Nazwa leku" required maxLength={160} value={input.name} onChange={(e) => set({ name: e.target.value })} />
        <Field label="Moc" placeholder="np. 5 mg" value={input.strength} onChange={(e) => set({ strength: e.target.value })} />
        <div className="field">
          <label htmlFor="unit">Jednostka</label>
          <select id="unit" value={input.unit} onChange={(e) => set({ unit: e.target.value })}>
            {(UNITS.includes(input.unit) ? UNITS : [input.unit, ...UNITS]).map((u) => <option key={u}>{u}</option>)}
          </select>
        </div>
        {!before && (
          <label className="choice">
            <input type="checkbox" checked={input.is_as_needed} onChange={(e) => set({ is_as_needed: e.target.checked })} />
            Lek doraźny, tylko w razie potrzeby
          </label>
        )}
        {!input.is_as_needed && (
          <>
            <h2>Kiedy i ile</h2>
            {input.entries.map((entry, i) => (
              <fieldset key={i} className="card">
                <legend>Dawka {i + 1}</legend>
                <Field label="Godzina" type="time" required value={entry.time} onChange={(e) => setEntry(i, { time: e.target.value })} />
                <Field label={`Ilość (${input.unit})`} hint="Połówka to 0,5." inputMode="decimal" value={entry.quantity} onChange={(e) => setEntry(i, { quantity: e.target.value })} />
                <div className="days" role="group" aria-label="Dni tygodnia">
                  {ALL_DAYS.map((d) => (
                    <label key={d}>
                      <input
                        type="checkbox"
                        checked={entry.days.includes(d)}
                        onChange={() => setEntry(i, { days: entry.days.includes(d) ? entry.days.filter((x) => x !== d) : [...entry.days, d] })}
                      />
                      {dayName(d)}
                    </label>
                  ))}
                </div>
                {input.entries.length > 1 && (
                  <button type="button" className="danger" onClick={() => set({ entries: input.entries.filter((_, x) => x !== i) })}>Usuń tę dawkę</button>
                )}
              </fieldset>
            ))}
            <button type="button" className="secondary" onClick={() => set({ entries: [...input.entries, { time: '20:00', quantity: '1', days: ALL_DAYS }] })}>
              Dodaj kolejną godzinę
            </button>
            {before && (
              <fieldset>
                <legend>Nowe godziny i dawki obowiązują</legend>
                <label className="choice"><input type="radio" name="from" checked={fromTomorrow} onChange={() => setFromTomorrow(true)} /> od jutra</label>
                <label className="choice"><input type="radio" name="from" checked={!fromTomorrow} onChange={() => setFromTomorrow(false)} /> od teraz</label>
              </fieldset>
            )}
          </>
        )}
        {!before && (
          <Field label={`Ile masz teraz? (${input.unit})`} hint="Możesz wpisać później." inputMode="decimal" value={input.initial_quantity} onChange={(e) => set({ initial_quantity: e.target.value })} />
        )}
        {!input.is_as_needed && (
          <>
            <Field label="Ostrzegaj, gdy zapasu zostanie na tyle dni" inputMode="numeric" value={input.warning_days} onChange={(e) => set({ warning_days: e.target.value })} />
            <Field label="Przyjmować do" hint="Zostaw puste, jeśli na stałe." type="date" value={input.end_date} onChange={(e) => set({ end_date: e.target.value })} />
          </>
        )}
        <TextArea label="Wskazówki" placeholder="np. po jedzeniu" value={input.instructions} onChange={(e) => set({ instructions: e.target.value })} />
        <ErrorText>{error}</ErrorText>
        <button disabled={busy}>{busy ? 'Zapisuję…' : 'Zapisz'}</button>
        <Link className="button secondary" to={back}>Anuluj</Link>
      </form>
    </>
  )
}
