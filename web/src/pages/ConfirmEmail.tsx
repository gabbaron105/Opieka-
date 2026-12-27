import { useState, type FormEvent } from 'react'
import { AuthCard, CodeField, ErrorText } from '../components'
import { supabase } from '../lib/supabase'
import { useAction } from '../lib/useAction'

/** A correct code also signs the user in, and the router then opens the app. */
export function ConfirmEmail({ email }: { email: string }) {
  const [code, setCode] = useState('')
  const [resent, setResent] = useState(false)
  const { busy, error, run } = useAction()

  function submit(event: FormEvent) {
    event.preventDefault()
    void run(async () => {
      const { error } = await supabase.auth.verifyOtp({ email, token: code, type: 'signup' })
      if (error) throw error
    })
  }

  function resend() {
    void run(async () => {
      setResent(false)
      const { error } = await supabase.auth.resend({ type: 'signup', email })
      if (error) throw error
      setResent(true)
    })
  }

  return (
    <AuthCard title="Sprawdź pocztę">
      <p>Wysłaliśmy kod na adres <strong>{email}</strong>.</p>
      <form onSubmit={submit}>
        <CodeField value={code} onChange={setCode} />
        <ErrorText>{error}</ErrorText>
        <button disabled={busy}>Potwierdź</button>
      </form>
      <button className="secondary" disabled={busy} onClick={resend}>Wyślij kod ponownie</button>
      {resent && <p role="status">Wysłaliśmy nowy kod.</p>}
      {/* A full reload, so it also works when this step is shown on the login page. */}
      <p>Kod nie przychodzi? Możliwe, że masz już konto. <a href="/logowanie">Zaloguj się</a></p>
    </AuthCard>
  )
}
