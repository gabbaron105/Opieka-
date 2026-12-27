import { useCallback, useEffect, useState } from 'react'
import { Link } from 'react-router'
import { ErrorText } from '../components'
import { errorMessage } from '../lib/errors'
import { formatDate, listRecipients, type Recipient } from '../lib/recipients'

export function Home() {
  const [recipients, setRecipients] = useState<Recipient[]>()
  const [error, setError] = useState<string | null>(null)

  const load = useCallback(() => {
    listRecipients().then(
      (list) => {
        setRecipients(list)
        setError(null)
      },
      (e: unknown) => setError(errorMessage(e)),
    )
  }, [])

  // Coming back to the tab shows changes made on the phone.
  useEffect(() => {
    load()
    window.addEventListener('focus', load)
    return () => window.removeEventListener('focus', load)
  }, [load])

  return (
    <>
      <h1>Kim się opiekujesz?</h1>
      <ErrorText>{error}</ErrorText>
      {error && <button className="secondary" onClick={load}>Spróbuj ponownie</button>}
      {!recipients && !error && <p role="status">Wczytuję…</p>}
      {recipients?.length === 0 && (
        <p>Dodaj mamę, tatę lub inną bliską osobę. Wystarczy imię, resztę uzupełnisz później.</p>
      )}
      <ul className="cards">
        {recipients?.map((r) => (
          <li key={r.id} className="card">
            <h2>{r.full_name}</h2>
            <dl>
              {r.birth_date && <><dt>Data urodzenia</dt><dd>{formatDate(r.birth_date)}</dd></>}
              {r.allergies && <><dt>Alergie</dt><dd>{r.allergies}</dd></>}
              {r.notes && <><dt>Notatki</dt><dd>{r.notes}</dd></>}
              {(r.emergency_contact_name || r.emergency_contact_phone) && (
                <>
                  <dt>Kontakt alarmowy</dt>
                  <dd>
                    {r.emergency_contact_name}{' '}
                    {r.emergency_contact_phone && (
                      <a href={`tel:${r.emergency_contact_phone.replace(/[^\d+]/g, '')}`}>{r.emergency_contact_phone}</a>
                    )}
                  </dd>
                </>
              )}
            </dl>
            <Link className="button secondary" to={`/osoba/${r.id}`} aria-label={`Edytuj profil: ${r.full_name}`}>Edytuj</Link>
          </li>
        ))}
      </ul>
      {recipients && <Link className="button" to="/osoba/nowa">Dodaj osobę</Link>}
    </>
  )
}
