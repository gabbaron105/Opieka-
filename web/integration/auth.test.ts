// Runs the real sign-up, sign-in and password reset against local Supabase.
// Needs `npm run db:start`. Test accounts are removed afterwards.
import { createClient } from '@supabase/supabase-js'
import { execFileSync } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { afterAll, expect, it } from 'vitest'

const env = import.meta.env
const run = randomUUID().slice(0, 8)
const emails = [`a-${run}@test.local`, `b-${run}@test.local`]
const client = (flowType: 'implicit' | 'pkce' = 'implicit') =>
  createClient(env.VITE_SUPABASE_URL, env.VITE_SUPABASE_PUBLISHABLE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false, flowType },
  })

async function codeFor(email: string, subject: string): Promise<string> {
  for (let i = 0; i < 40; i++) {
    const query = encodeURIComponent(`to:"${email}" subject:"${subject}"`)
    const found = await (await fetch(`http://127.0.0.1:54324/api/v1/search?query=${query}`)).json()
    if (found.messages?.length) {
      const mail = await (await fetch(`http://127.0.0.1:54324/api/v1/message/${found.messages[0].ID}`)).json()
      const code = /\b\d{6}\b/.exec(mail.Text)?.[0]
      if (code) return code
    }
    await new Promise((r) => setTimeout(r, 250))
  }
  throw new Error(`No email "${subject}" for ${email}`)
}

async function register(email: string) {
  const c = client()
  const created = await c.auth.signUp({ email, password: 'haslo-testowe-1', options: { data: { display_name: 'Ania' } } })
  expect(created.error).toBeNull()
  expect(created.data.session).toBeNull()
  const early = await c.auth.signInWithPassword({ email, password: 'haslo-testowe-1' })
  expect(early.error?.code).toBe('email_not_confirmed')
  const verified = await c.auth.verifyOtp({ email, token: await codeFor(email, 'Kod potwierdzający konto'), type: 'signup' })
  expect(verified.error).toBeNull()
  return c
}

afterAll(() => {
  const list = emails.map((e) => `'${e}'`).join(',')
  execFileSync('docker', ['exec', 'supabase_db_projektStarsi', 'psql', '-U', 'postgres', '-q', '-v', 'ON_ERROR_STOP=1', '-c',
    `delete from public.families where created_by in (select id from auth.users where email in (${list}));
     delete from auth.users where email in (${list});`])
})

it('one person can start alone and a stranger sees nothing', async () => {
  const [a, b] = await Promise.all(emails.map(register))
  const profile = await a.from('profiles').select('display_name').single()
  expect(profile.data?.display_name).toBe('Ania')

  const family = await a.from('families').select('id').single()
  const added = await a.from('care_recipients').insert({ family_id: family.data!.id, full_name: 'Mama', birth_date: '1948-05-01' })
  expect(added.error).toBeNull()
  expect((await a.from('care_recipients').select('full_name, birth_date')).data).toEqual([{ full_name: 'Mama', birth_date: '1948-05-01' }])
  expect((await b.from('care_recipients').select('id')).data).toEqual([])
  const intruder = await b.from('care_recipients').insert({ family_id: family.data!.id, full_name: 'X' })
  expect(intruder.error?.code).toBe('42501')
})

it('password reset works with a code, also in the flow used by the phone', async () => {
  const phone = client('pkce')
  expect((await phone.auth.resetPasswordForEmail(emails[0])).error).toBeNull()
  const token = await codeFor(emails[0], 'Kod do zmiany hasła')
  const wrong = await phone.auth.verifyOtp({ email: emails[0], token: token === '000000' ? '111111' : '000000', type: 'recovery' })
  expect(wrong.error?.code).toBe('otp_expired')
  expect((await phone.auth.verifyOtp({ email: emails[0], token, type: 'recovery' })).error).toBeNull()
  expect((await phone.auth.updateUser({ password: 'nowe-haslo-123' })).error).toBeNull()
  expect((await client().auth.signInWithPassword({ email: emails[0], password: 'haslo-testowe-1' })).error?.code).toBe('invalid_credentials')
  expect((await client().auth.signInWithPassword({ email: emails[0], password: 'nowe-haslo-123' })).error).toBeNull()
})
