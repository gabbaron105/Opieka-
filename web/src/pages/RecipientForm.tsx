import { useEffect, useState, type FormEvent } from 'react'
import { Link, useNavigate, useParams } from 'react-router'
import { ErrorText, Field, TextArea } from '../components'
import { errorMessage } from '../lib/errors'
import {
  deleteRecipient, emptyRecipient, getRecipient, localToday, saveRecipient, validateRecipient,
  type RecipientInput,
} from '../lib/recipients'
import { useAction } from '../lib/useAction'

export function RecipientForm() {
  const id = useParams().id ?? null
  const [input, setInput] = useState<RecipientInput | null>(id ? null : emptyRecipient)
  const [loadError, setLoadError] = useState<string | null>(null)
  const [confirmDelete, setConfirmDelete] = useState(false)
  const { busy, error, setError, run } = useAction()
  const navigate = useNavigate()

  useEffect(() => {
    if (!id) return
    let active = true
    getRecipient(id).then(
      (r) => {
        if (!active) return
        if (!r) return setLoadError('Nie znaleziono tej osoby.')
        setInput({
          full_name: r.full_name,
          birth_date: r.birth_date ?? '',
          allergies: r.allergies ?? '',
          notes: r.notes ?? '',
          emergency_contact_name: r.emergency_contact_name ?? '',
          emergency_contact_phone: r.emergency_contact_phone ?? '',
        })
      },
      (e: unknown) => active && setLoadError(errorMessage(e)),
    )
    return () => {
      active = false
    }
  }, [id])

  if (loadError) return <><ErrorText>{loadError}</ErrorText><Link to="/">Wróć</Link></>
  if (!input) return <p role="status">Wczytuję…</p>

  const bind = (key: keyof RecipientInput) => ({
    value: input[key],
    onChange: (e: { target: { value: string } }) => setInput({ ...input, [key]: e.target.value }),
  })

  function submit(event: FormEvent) {
    event.preventDefault()
    if (!input) return
    const problem = validateRecipient(input)
    if (problem) return setError(problem)
    void run(async () => {
      await saveRecipient(id, input)
      await navigate('/')
    })
  }

  function remove() {
    if (!id) return
    void run(async () => {
      await deleteRecipient(id)
      await navigate('/')
    })
  }

  return (
    <>
      <h1>{id ? 'Edytuj profil' : 'Dodaj osobę'}</h1>
      <form onSubmit={submit}>
        <Field label="Imię lub jak ją/jego nazywasz" placeholder="np. Mama" required maxLength={120} {...bind('full_name')} />
        <Field label="Data urodzenia" type="date" min="1900-01-01" max={localToday()} {...bind('birth_date')} />
        <TextArea label="Alergie" placeholder="np. penicylina" {...bind('allergies')} />
        <TextArea label="Notatki" {...bind('notes')} />
        <Field label="Kontakt alarmowy: imię" {...bind('emergency_contact_name')} />
        <Field label="Kontakt alarmowy: telefon" type="tel" {...bind('emergency_contact_phone')} />
        <ErrorText>{error}</ErrorText>
        <button disabled={busy}>{busy ? 'Zapisuję…' : 'Zapisz'}</button>
        <Link className="button secondary" to="/">Anuluj</Link>
      </form>
      {id && !confirmDelete && (
        <button className="danger" disabled={busy} onClick={() => setConfirmDelete(true)}>Usuń tę osobę</button>
      )}
      {id && confirmDelete && (
        <div className="card" role="alert">
          <p>Usunąć profil „{input.full_name}” razem ze wszystkimi danymi? Tego nie da się cofnąć.</p>
          <button className="danger" disabled={busy} onClick={remove}>Tak, usuń na zawsze</button>
          <button className="secondary" disabled={busy} onClick={() => setConfirmDelete(false)}>Nie usuwaj</button>
        </div>
      )}
    </>
  )
}
