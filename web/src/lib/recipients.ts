import { supabase } from './supabase'

export interface RecipientInput {
  full_name: string
  birth_date: string
  allergies: string
  notes: string
  emergency_contact_name: string
  emergency_contact_phone: string
}

export interface Recipient {
  id: string
  full_name: string
  birth_date: string | null
  allergies: string | null
  notes: string | null
  emergency_contact_name: string | null
  emergency_contact_phone: string | null
}

const COLUMNS =
  'id, full_name, birth_date, allergies, notes, emergency_contact_name, emergency_contact_phone'

export const emptyRecipient: RecipientInput = {
  full_name: '',
  birth_date: '',
  allergies: '',
  notes: '',
  emergency_contact_name: '',
  emergency_contact_phone: '',
}

export function localToday(now = new Date()): string {
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`
}

export function validateRecipient(input: RecipientInput, today = localToday()): string | null {
  if (!input.full_name.trim()) return 'Wpisz imię.'
  if (input.birth_date && (input.birth_date < '1900-01-01' || input.birth_date > today)) {
    return 'Sprawdź datę urodzenia.'
  }
  return null
}

/** Trims everything and stores empty optional fields as null. */
export function toRow(input: RecipientInput) {
  const optional = (value: string) => value.trim() || null
  return {
    full_name: input.full_name.trim(),
    birth_date: optional(input.birth_date),
    allergies: optional(input.allergies),
    notes: optional(input.notes),
    emergency_contact_name: optional(input.emergency_contact_name),
    emergency_contact_phone: optional(input.emergency_contact_phone),
  }
}

export function formatDate(iso: string): string {
  const [year, month, day] = iso.split('-')
  return `${day}.${month}.${year}`
}

export async function listRecipients(): Promise<Recipient[]> {
  const { data, error } = await supabase
    .from('care_recipients')
    .select(COLUMNS)
    .order('created_at')
  if (error) throw error
  return data
}

export async function getRecipient(id: string): Promise<Recipient | null> {
  const { data, error } = await supabase
    .from('care_recipients')
    .select(COLUMNS)
    .eq('id', id)
    .maybeSingle()
  if (error) throw error
  return data
}

export async function saveRecipient(id: string | null, input: RecipientInput): Promise<void> {
  if (id) {
    const { error } = await supabase
      .from('care_recipients')
      .update(toRow(input))
      .eq('id', id)
      .select('id')
      .single()
    if (error) throw error
    return
  }
  // Choosing between several families comes with family groups (stage 6).
  const family = await supabase.from('families').select('id').order('created_at').limit(1).single()
  if (family.error) throw family.error
  const { error } = await supabase
    .from('care_recipients')
    .insert({ ...toRow(input), family_id: family.data.id })
  if (error) throw error
}

export async function deleteRecipient(id: string): Promise<void> {
  const { error } = await supabase
    .from('care_recipients')
    .delete()
    .eq('id', id)
    .select('id')
    .single()
  if (error) throw error
}
