import { useState, type FormEvent } from 'react'
import { Link } from 'react-router'
import { AuthCard, ErrorText, Field } from '../components'
import { errorCode } from '../lib/errors'
import { googleEnabled, supabase } from '../lib/supabase'
import { useAction } from '../lib/useAction'
import { ConfirmEmail } from './ConfirmEmail'

export function Login() {
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [unconfirmed, setUnconfirmed] = useState(false)
  const { busy, error, run } = useAction()

  function submit(event: FormEvent) {
    event.preventDefault()
    void run(async () => {
      const { error } = await supabase.auth.signInWithPassword({ email: email.trim(), password })
      if (errorCode(error) === 'email_not_confirmed') {
        const resent = await supabase.auth.resend({ type: 'signup', email: email.trim() })
        if (resent.error) throw resent.error
        setUnconfirmed(true)
      } else if (error) throw error
    })
  }

  function signInWithGoogle() {
    void run(async () => {
      const { error } = await supabase.auth.signInWithOAuth({
        provider: 'google',
        options: { redirectTo: window.location.origin },
      })
      if (error) throw error
    })
  }

  if (unconfirmed) return <ConfirmEmail email={email.trim()} />
  return (
    <AuthCard title="Zaloguj się">
      <form onSubmit={submit}>
        <Field label="E-mail" type="email" autoComplete="email" required value={email} onChange={(e) => setEmail(e.target.value)} />
        <Field label="Hasło" type="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} />
        <ErrorText>{error}</ErrorText>
        <button disabled={busy}>{busy ? 'Loguję…' : 'Zaloguj się'}</button>
      </form>
      {googleEnabled && (
        <>
          <p className="or">lub</p>
          <button className="google" disabled={busy} onClick={signInWithGoogle}>
            <img src="/google.svg" alt="" width="22" height="22" />
            Zaloguj się przez Google
          </button>
        </>
      )}
      <p><Link to="/haslo">Nie pamiętam hasła</Link></p>
      <p>Nie masz konta? <Link to="/rejestracja">Załóż konto</Link></p>
    </AuthCard>
  )
}
