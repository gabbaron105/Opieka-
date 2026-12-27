import { Link } from 'react-router'
import { ErrorText, LoadError } from '../components'
import {
  formatQuantity, listMedications, markDose, supplyMessage, todaysDoses, type Dose, type Medication,
} from '../lib/medications'
import { listRecipients, type Recipient } from '../lib/recipients'
import { useAction } from '../lib/useAction'
import { useLoad } from '../lib/useLoad'

interface Overview {
  recipient: Recipient
  doses: Dose[]
  medications: Medication[]
}

async function loadOverview(): Promise<Overview[]> {
  const recipients = await listRecipients()
  return Promise.all(
    recipients.map(async (recipient) => {
      const [doses, medications] = await Promise.all([todaysDoses(recipient.id), listMedications(recipient.id)])
      return { recipient, doses, medications }
    }),
  )
}

export function Home() {
  const { data, error, load } = useLoad(loadOverview)
  return (
    <>
      <h1>Dzisiaj</h1>
      <LoadError error={error} retry={load} />
      {!data && !error && <p role="status">Wczytuję…</p>}
      {data?.length === 0 && (
        <p>Dodaj mamę, tatę lub inną bliską osobę. Wystarczy imię, resztę uzupełnisz później.</p>
      )}
      <ul className="cards">
        {data?.map((o) => (
          <li key={o.recipient.id} className="card">
            <RecipientCard overview={o} reload={load} />
          </li>
        ))}
      </ul>
      {data && <Link className="button secondary" to="/osoba/nowa">Dodaj osobę</Link>}
    </>
  )
}

function RecipientCard({ overview, reload }: { overview: Overview; reload: () => Promise<void> }) {
  const { recipient, doses, medications } = overview
  const { busy, error, run } = useAction()
  const ending = medications.filter((m) => m.stock.status === 'low' || m.stock.status === 'out')

  const mark = (dose: Dose, status: Dose['status']) =>
    void run(async () => {
      await markDose(dose, status)
      await reload()
    })

  return (
    <>
      <h2>{recipient.full_name}</h2>
      {ending.length > 0 && (
        <section className="warning">
          <h3>Kończy się</h3>
          <ul className="plain">
            {ending.map((m) => (
              <li key={m.id}>
                <Link to={`/osoba/${recipient.id}/leki/${m.id}`}>{m.name}</Link>: {supplyMessage(m.stock)}
              </li>
            ))}
          </ul>
        </section>
      )}
      <h3>Leki na dziś</h3>
      {doses.length === 0 && <p>Dziś nie ma już zaplanowanych leków.</p>}
      <ul className="plain">
        {doses.map((d) => (
          <li key={d.schedule_id} className="dose">
            <p>
              <strong>{d.local_time}</strong> {[d.medication_name, d.medication_strength].filter(Boolean).join(' ')}, {formatQuantity(d.quantity)} {d.unit}
            </p>
            {d.status ? (
              <div className="row">
                <span className={d.status}>{d.status === 'taken' ? '✓ Wzięty' : 'Pominięty'}</span>
                <button className="secondary" disabled={busy} onClick={() => mark(d, null)} aria-label={`Cofnij: ${d.medication_name}, ${d.local_time}`}>Cofnij</button>
              </div>
            ) : (
              <div className="row">
                <button disabled={busy || !d.can_mark_taken} onClick={() => mark(d, 'taken')} aria-label={`Wzięty: ${d.medication_name}, ${d.local_time}`}>Wzięty</button>
                <button className="secondary" disabled={busy} onClick={() => mark(d, 'skipped')} aria-label={`Pominięty: ${d.medication_name}, ${d.local_time}`}>Pominięty</button>
              </div>
            )}
          </li>
        ))}
      </ul>
      <ErrorText>{error}</ErrorText>
      {recipient.allergies && <p><strong>Alergie:</strong> {recipient.allergies}</p>}
      <div className="row">
        <Link className="button" to={`/osoba/${recipient.id}/leki`} aria-label={`Leki: ${recipient.full_name}`}>Leki</Link>
        <Link className="button secondary" to={`/osoba/${recipient.id}`} aria-label={`Profil: ${recipient.full_name}`}>Profil</Link>
      </div>
    </>
  )
}
