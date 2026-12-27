import { useState, type FormEvent } from 'react'
import { Link, useNavigate } from 'react-router'
import { AuthCard, CodeField, ErrorText, Field } from '../components'
import { supabase } from '../lib/supabase'
import { useAction } from '../lib/useAction'

export function ResetPassword() {
  const [step, setStep] = useState<'email' | 'code' | 'password'>('email')
  const [email, setEmail] = useState('')
  const [code, setCode] = useState('')
  const [password, setPassword] = useState('')
  const { busy, error, run } = useAction()
  const navigate = useNavigate()

  function submit(event: FormEvent) {
    event.preventDefault()
    void run(async () => {
      if (step === 'email') {
        const { error } = await supabase.auth.resetPasswordForEmail(email.trim())
        if (error) throw error
        setStep('code')
      } else if (step === 'code') {
        const { error } = await supabase.auth.verifyOtp({ email: email.trim(), token: code, type: 'recovery' })
        if (error) throw error
        setStep('password')
      } else {
        const { error } = await supabase.auth.updateUser({ password })
        if (error) throw error
        await navigate('/')
      }
    })
  }

  return (
    <AuthCard title="Ustaw nowe hasło">
      {step === 'code' && <p>Jeśli konto <strong>{email.trim()}</strong> istnieje, wysłaliśmy na nie kod.</p>}
      <form onSubmit={submit}>
        {step === 'email' && (
          <Field label="E-mail" type="email" autoComplete="email" required value={email} onChange={(e) => setEmail(e.target.value)} />
        )}
        {step === 'code' && <CodeField value={code} onChange={setCode} />}
        {step === 'password' && (
          <Field label="Nowe hasło" hint="Co najmniej 8 znaków." type="password" autoComplete="new-password" required minLength={8} value={password} onChange={(e) => setPassword(e.target.value)} />
        )}
        <ErrorText>{error}</ErrorText>
        <button disabled={busy}>{{ email: 'Wyślij kod', code: 'Dalej', password: 'Zapisz hasło' }[step]}</button>
      </form>
      {step !== 'password' && <p><Link to="/logowanie">Wróć do logowania</Link></p>}
    </AuthCard>
  )
}
