import { supabase } from './supabase'

export const UNITS = ['tabl.', 'kaps.', 'ml', 'krople', 'sasz.', 'szt.']
const DAY_NAMES = ['pn', 'wt', 'śr', 'czw', 'pt', 'sb', 'nd']

export interface Stock {
  quantity: number | null
  runs_out_on: string | null
  days_left: number | null
  status: 'inactive' | 'as_needed' | 'unknown' | 'no_schedule' | 'ok' | 'low' | 'out'
}

export interface Schedule {
  id: string
  time_of_day: string
  days_of_week: number[]
  dose_quantity: number
}

export interface Medication {
  id: string
  care_recipient_id: string
  name: string
  strength: string | null
  unit: string
  instructions: string | null
  end_date: string | null
  warning_days: number
  is_as_needed: boolean
  is_active: boolean
  /** The newest version; it may start tomorrow. */
  schedules: Schedule[]
  stock: Stock
}

export interface Dose {
  medication_id: string
  medication_name: string
  medication_strength: string | null
  unit: string
  schedule_id: string
  local_date: string
  local_time: string
  quantity: number
  status: 'taken' | 'skipped' | null
  can_mark_taken: boolean
}

export interface EntryInput {
  time: string
  quantity: string
  days: number[]
}

export interface MedicationInput {
  name: string
  strength: string
  unit: string
  instructions: string
  end_date: string
  warning_days: string
  is_as_needed: boolean
  entries: EntryInput[]
  initial_quantity: string
}

export const ALL_DAYS = [1, 2, 3, 4, 5, 6, 7]

/** Accepts "0,5" and "0.5". Null when it is not a number with at most 3 decimals. */
export function parseQuantity(text: string): number | null {
  const value = text.trim().replace(',', '.')
  if (!/^\d{1,5}(\.\d{1,3})?$/.test(value)) return null
  return Number(value)
}

export const formatQuantity = (n: number) => String(n).replace('.', ',')

export function formatDays(days: number[]): string {
  if (days.length === 7) return 'codziennie'
  return [...days].sort((a, b) => a - b).map((d) => DAY_NAMES[d - 1]).join(', ')
}
export const dayName = (day: number) => DAY_NAMES[day - 1]

export function formatSchedule(s: Schedule, unit: string): string {
  return `${s.time_of_day.slice(0, 5)} – ${formatQuantity(s.dose_quantity)} ${unit}, ${formatDays(s.days_of_week)}`
}

/** What the family should know about the supply. The numbers come from the server. */
export function supplyMessage(stock: Stock): string | null {
  const { status, days_left, runs_out_on } = stock
  if (status === 'unknown') return 'Wpisz, ile masz, a policzymy, kiedy zabraknie.'
  if (status === 'out') return 'Zapas się skończył.'
  if (status !== 'ok' && status !== 'low') return null
  if (days_left === null || !runs_out_on) return 'Zapasu wystarczy do końca kuracji.'
  const [y, m, d] = runs_out_on.split('-')
  if (days_left <= 0) return 'Zabraknie dzisiaj.'
  if (days_left === 1) return 'Zabraknie jutro.'
  return `Zabraknie za ${days_left} dni (${d}.${m}.${y}).`
}

export function validateMedication(input: MedicationInput, isNew: boolean): string | null {
  if (!input.name.trim()) return 'Wpisz nazwę leku.'
  const warning = Number(input.warning_days)
  if (!/^\d+$/.test(input.warning_days) || warning > 90) return 'Ostrzeżenie: wpisz od 0 do 90 dni.'
  if (!input.is_as_needed) {
    if (input.entries.length === 0) return 'Dodaj przynajmniej jedną godzinę.'
    for (const entry of input.entries) {
      if (!entry.time) return 'Wybierz godzinę każdej dawki.'
      if (!parseQuantity(entry.quantity)) return 'Wpisz ilość na dawkę, np. 1 albo 0,5.'
      if (entry.days.length === 0) return 'Wybierz dni dla każdej dawki.'
    }
    const slots = input.entries.flatMap((e) => e.days.map((d) => `${d} ${e.time}`))
    if (new Set(slots).size !== slots.length) return 'Ta sama godzina jest wpisana dwa razy.'
  }
  if (isNew && input.initial_quantity.trim() && parseQuantity(input.initial_quantity) === null) {
    return 'Sprawdź, ile leku masz teraz, np. 30.'
  }
  return null
}

const optional = (text: string) => text.trim() || null

export function toDetails(input: MedicationInput) {
  return {
    name: input.name.trim(),
    strength: optional(input.strength),
    unit: input.unit,
    instructions: optional(input.instructions),
    end_date: optional(input.end_date),
    warning_days: Number(input.warning_days),
    is_as_needed: input.is_as_needed,
  }
}

export function toEntries(input: MedicationInput) {
  return input.entries.map((e) => ({
    time: e.time,
    days: [...e.days].sort((a, b) => a - b),
    quantity: parseQuantity(e.quantity),
  }))
}

export function toInput(m: Medication): MedicationInput {
  return {
    name: m.name,
    strength: m.strength ?? '',
    unit: m.unit,
    instructions: m.instructions ?? '',
    end_date: m.end_date ?? '',
    warning_days: String(m.warning_days),
    is_as_needed: m.is_as_needed,
    entries: m.schedules.map((s) => ({
      time: s.time_of_day.slice(0, 5),
      quantity: formatQuantity(s.dose_quantity),
      days: s.days_of_week,
    })),
    initial_quantity: '',
  }
}

export async function listMedications(recipientId: string): Promise<Medication[]> {
  const [rows, stock] = await Promise.all([
    supabase
      .from('medications')
      .select(
        'id, care_recipient_id, name, strength, unit, instructions, end_date, warning_days, is_as_needed, is_active, medication_schedules(id, time_of_day, days_of_week, dose_quantity, valid_to)',
      )
      .eq('care_recipient_id', recipientId)
      .order('name'),
    supabase.rpc('get_medication_stock', { p_care_recipient_id: recipientId }),
  ])
  if (rows.error) throw rows.error
  if (stock.error) throw stock.error
  const byId = new Map<string, Stock>()
  for (const s of stock.data as (Stock & { medication_id: string })[]) byId.set(s.medication_id, s)
  return rows.data.map(({ medication_schedules, ...m }) => ({
    ...m,
    schedules: medication_schedules
      .filter((s) => s.valid_to === null)
      .sort((a, b) => a.time_of_day.localeCompare(b.time_of_day)),
    stock: byId.get(m.id) ?? { quantity: null, runs_out_on: null, days_left: null, status: 'unknown' },
  }))
}

async function call(name: string, args: Record<string, unknown>) {
  const { data, error } = await supabase.rpc(name, args)
  if (error) throw error
  return data as unknown
}

export const todaysDoses = async (recipientId: string) =>
  (await call('get_todays_doses', { p_care_recipient_id: recipientId })) as Dose[]

export const markDose = (dose: Dose, status: Dose['status']) =>
  call('mark_scheduled_dose', {
    p_schedule_id: dose.schedule_id,
    p_local_date: dose.local_date,
    p_status: status,
  })

export const createMedication = (id: string, recipientId: string, input: MedicationInput) =>
  call('create_medication', {
    p_id: id,
    p_care_recipient_id: recipientId,
    p_details: toDetails(input),
    p_entries: input.is_as_needed ? null : toEntries(input),
    p_initial_quantity: parseQuantity(input.initial_quantity),
  })

/** Sends the schedule only when it changed, so its history stays clean. */
export function updateMedication(before: Medication, input: MedicationInput, fromTomorrow: boolean) {
  const changed =
    !input.is_as_needed && JSON.stringify(toEntries(input)) !== JSON.stringify(toEntries(toInput(before)))
  return call('update_medication', {
    p_medication_id: before.id,
    p_details: toDetails(input),
    p_entries: changed ? toEntries(input) : null,
    p_from_tomorrow: fromTomorrow,
  })
}

export async function stopMedication(id: string) {
  const { error } = await supabase
    .from('medications')
    .update({ is_active: false })
    .eq('id', id)
    .select('id')
    .single()
  if (error) throw error
}

export const recordPurchase = (id: string, quantity: number, operationId: string) =>
  call('record_stock_event', {
    p_medication_id: id,
    p_kind: 'purchase',
    p_quantity: quantity,
    p_operation_id: operationId,
  })

export const recordAsNeeded = (id: string, quantity: number, operationId: string) =>
  call('record_as_needed_intake', { p_medication_id: id, p_quantity: quantity, p_operation_id: operationId })

export interface DoseToConfirm {
  planned_at: string
  local_time: string
}

export const doseToConfirm = async (id: string) =>
  ((await call('get_dose_to_confirm', { p_medication_id: id })) as DoseToConfirm[])[0] ?? null

export const recordCount = (
  id: string, quantity: number, operationId: string, dose: DoseToConfirm | null, taken: boolean | null,
) =>
  call('record_stock_count', {
    p_medication_id: id,
    p_quantity: quantity,
    p_operation_id: operationId,
    p_dose_at: dose?.planned_at ?? null,
    p_dose_taken: dose ? taken : null,
  })
