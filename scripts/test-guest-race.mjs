// Several guests claim the same request at the same moment, over separate
// database connections. Exactly one may win. Local database only; the test
// data is removed afterwards.
import { spawn } from 'node:child_process'
import { randomUUID } from 'node:crypto'

const CONTAINER = 'supabase_db_projektStarsi'
const GUESTS = 8
const userId = randomUUID()
const recipientId = randomUUID()
const taskId = randomUUID()
const token = `race-${randomUUID()}`

function sql(query) {
  return new Promise((resolve, reject) => {
    const child = spawn('docker', ['exec', '-i', CONTAINER, 'psql', '-U', 'postgres', '-qAt', '-v', 'ON_ERROR_STOP=1'])
    let out = ''
    let err = ''
    child.stdout.on('data', (d) => (out += d))
    child.stderr.on('data', (d) => (err += d))
    child.on('error', reject)
    child.on('close', (code) => (code === 0 ? resolve(out.trim()) : reject(new Error(err))))
    child.stdin.end(query)
  })
}

try {
  await sql(`
    insert into auth.users (id, email) values ('${userId}', '${userId}@test.local');
    insert into public.care_recipients (id, family_id, full_name)
      select '${recipientId}', family_id, 'Race' from public.family_members where user_id = '${userId}';
    insert into public.tasks (id, care_recipient_id, title) values ('${taskId}', '${recipientId}', 'Race');
    insert into public.share_links (task_id, token_hash, expires_at)
      values ('${taskId}', extensions.digest('${token}', 'sha256'), now() + interval '1 hour');`)

  // Everyone waits for the same moment; the winner holds the row lock for a while.
  const startAt = new Date(Date.now() + 4000).toISOString()
  const results = await Promise.all(
    Array.from({ length: GUESTS }, (_, i) =>
      sql(`begin;
        do $$ begin perform pg_sleep(greatest(0, extract(epoch from '${startAt}'::timestamptz - clock_timestamp()))); end $$;
        select public.guest_claim_request('${token}', 'Guest ${i}', gen_random_uuid());
        do $$ begin perform pg_sleep(0.3); end $$;
        commit;`),
    ),
  )
  const count = (value) => results.filter((r) => r === value).length
  if (count('claimed') !== 1 || count('already_taken') !== GUESTS - 1) {
    throw new Error(`Unexpected results: ${results.join(', ')}`)
  }
  console.log(`OK: 1 of ${GUESTS} simultaneous guests got the request, the rest saw that it is taken`)
} finally {
  await sql(`
    delete from public.families where created_by = '${userId}';
    delete from auth.users where id = '${userId}';`)
}
