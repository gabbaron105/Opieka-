import { useState, type FormEvent } from 'react'
import { Link } from 'react-router'
import { AuthCard, ErrorText, Field } from '../components'
import { supabase } from '../lib/supabase'
import { useAction } from '../lib/useAction'
import { ConfirmEmail } from './ConfirmEmail'

export function Signup() {
  const [name, setName] = useState('')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [sent, setSent] = useState(false)
  const { busy, error, run } = useAction()

  function submit(event: FormEvent) {
    event.preventDefault()
    void run(async () => {
      const { error } = await supabase.auth.signUp({
        email: email.trim(),
        password,
        options: { data: { display_name: name.trim() } },
      })
      if (error) throw error
      setSent(true)
    })
  }

  if (sent) return <ConfirmEmail email={email.trim()} />
  return (
    <AuthCard title="Załóż konto">
      <form onSubmit={submit}>
        <Field label="Twoje imię" autoComplete="given-name" required pattern=".*\S.*" maxLength={80} value={name} onChange={(e) => setName(e.target.value)} />
        <Field label="E-mail" type="email" autoComplete="email" required value={email} onChange={(e) => setEmail(e.target.value)} />
        <Field label="Hasło" hint="Co najmniej 8 znaków." type="password" autoComplete="new-password" required minLength={8} value={password} onChange={(e) => setPassword(e.target.value)} />
        <ErrorText>{error}</ErrorText>
        <button disabled={busy}>{busy ? 'Zakładam konto…' : 'Załóż konto'}</button>
      </form>
      <p>Masz już konto? <Link to="/logowanie">Zaloguj się</Link></p>
    </AuthCard>
  )
}
