import { useId, type InputHTMLAttributes, type ReactNode, type TextareaHTMLAttributes } from 'react'

export function Field({ label, hint, ...props }: { label: string; hint?: string } & InputHTMLAttributes<HTMLInputElement>) {
  const id = useId()
  return (
    <div className="field">
      <label htmlFor={id}>{label}</label>
      <input id={id} aria-describedby={hint ? `${id}-hint` : undefined} {...props} />
      {hint && <small id={`${id}-hint`}>{hint}</small>}
    </div>
  )
}

export function TextArea({ label, ...props }: { label: string } & TextareaHTMLAttributes<HTMLTextAreaElement>) {
  const id = useId()
  return (
    <div className="field">
      <label htmlFor={id}>{label}</label>
      <textarea id={id} rows={3} {...props} />
    </div>
  )
}

export function CodeField(props: { value: string; onChange: (value: string) => void }) {
  return (
    <Field
      label="Kod z e-maila"
      hint="6 cyfr. Sprawdź też folder ze spamem."
      inputMode="numeric"
      autoComplete="one-time-code"
      required
      pattern="[0-9]{6}"
      maxLength={6}
      value={props.value}
      onChange={(e) => props.onChange(e.target.value.replace(/\D/g, ''))}
    />
  )
}

export function ErrorText({ children }: { children: ReactNode }) {
  return children ? (
    <p className="error" role="alert">
      {children}
    </p>
  ) : null
}

export function AuthCard({ title, children }: { title: string; children: ReactNode }) {
  return (
    <main className="auth">
      <p className="brand">Opieka</p>
      <h1>{title}</h1>
      {children}
    </main>
  )
}

export function LoadError({ error, retry }: { error: string | null; retry: () => Promise<void> }) {
  return error ? (
    <>
      <ErrorText>{error}</ErrorText>
      <button className="secondary" onClick={() => void retry()}>Spróbuj ponownie</button>
    </>
  ) : null
}
