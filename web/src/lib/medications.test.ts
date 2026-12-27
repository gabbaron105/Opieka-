import { describe, expect, it, vi } from 'vitest'
import {
  ALL_DAYS, formatDays, formatQuantity, parseQuantity, supplyMessage, toEntries, validateMedication,
  type MedicationInput, type Stock,
} from './medications'

vi.mock('./supabase', () => ({ supabase: {} }))

const input: MedicationInput = {
  name: 'Lek', strength: '', unit: 'tabl.', instructions: '', end_date: '', warning_days: '7',
  is_as_needed: false, entries: [{ time: '08:00', quantity: '0,5', days: ALL_DAYS }], initial_quantity: '30',
}

describe('quantities', () => {
  it('reads halves with a comma or a dot', () => {
    expect(parseQuantity('0,5')).toBe(0.5)
    expect(parseQuantity(' 1.25 ')).toBe(1.25)
    for (const bad of ['', '-1', '1,2,3', 'dwie', '1e3', '0,1234']) expect(parseQuantity(bad)).toBeNull()
    expect(formatQuantity(5.5)).toBe('5,5')
  })
})

describe('medication form', () => {
  it('accepts a normal medication', () => {
    expect(validateMedication(input, true)).toBeNull()
    expect(toEntries(input)).toEqual([{ time: '08:00', days: ALL_DAYS, quantity: 0.5 }])
  })
  it('explains what is missing', () => {
    const entry = input.entries[0]
    const check = (change: Partial<MedicationInput>) => validateMedication({ ...input, ...change }, true)
    expect(check({ name: ' ' })).toMatch('nazwę')
    expect(check({ entries: [] })).toMatch('godzinę')
    expect(check({ entries: [{ ...entry, quantity: '0' }] })).toMatch('ilość')
    expect(check({ entries: [{ ...entry, days: [] }] })).toMatch('dni')
    expect(check({ entries: [entry, { ...entry, days: [3] }] })).toMatch('dwa razy')
    expect(check({ initial_quantity: 'dużo' })).toMatch('ile leku')
    expect(check({ is_as_needed: true, entries: [] })).toBeNull()
  })
  it('names the days', () => {
    expect(formatDays(ALL_DAYS)).toBe('codziennie')
    expect(formatDays([4, 1])).toBe('pn, czw')
  })
})

describe('supply message', () => {
  const stock = (change: Partial<Stock>): Stock => ({ quantity: 1, runs_out_on: '2027-01-05', days_left: 9, status: 'ok', ...change })
  it('says when the medication runs out', () => {
    expect(supplyMessage(stock({}))).toBe('Zabraknie za 9 dni (05.01.2027).')
    expect(supplyMessage(stock({ days_left: 1, status: 'low' }))).toBe('Zabraknie jutro.')
    expect(supplyMessage(stock({ days_left: 0, status: 'low' }))).toBe('Zabraknie dzisiaj.')
    expect(supplyMessage(stock({ status: 'out' }))).toBe('Zapas się skończył.')
    expect(supplyMessage(stock({ status: 'as_needed', runs_out_on: null, days_left: null }))).toBeNull()
  })
})
