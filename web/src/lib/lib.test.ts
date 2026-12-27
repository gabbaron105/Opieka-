import { describe, expect, it, vi } from 'vitest'
import { errorMessage } from './errors'
import { emptyRecipient, formatDate, localToday, toRow, validateRecipient } from './recipients'

vi.mock('./supabase', () => ({ supabase: {} }))

describe('recipient form', () => {
  const mum = { ...emptyRecipient, full_name: ' Mama ' }
  it('requires only a name', () => {
    expect(validateRecipient(emptyRecipient)).toBe('Wpisz imię.')
    expect(validateRecipient({ ...mum, full_name: '   ' })).toBe('Wpisz imię.')
    expect(validateRecipient(mum)).toBeNull()
  })
  it('rejects impossible birth dates', () => {
    expect(validateRecipient({ ...mum, birth_date: '2026-12-28' }, '2026-12-27')).not.toBeNull()
    expect(validateRecipient({ ...mum, birth_date: '1899-12-31' }, '2026-12-27')).not.toBeNull()
    expect(validateRecipient({ ...mum, birth_date: '1948-05-01' }, '2026-12-27')).toBeNull()
  })
  it('trims text and stores empty fields as null', () => {
    expect(toRow({ ...mum, allergies: ' ' })).toMatchObject({ full_name: 'Mama', allergies: null, birth_date: null })
  })
  it('keeps the calendar day', () => {
    expect(formatDate('1948-05-01')).toBe('01.05.1948')
    expect(localToday(new Date(2026, 0, 5, 0, 10))).toBe('2026-01-05')
  })
})

describe('error messages', () => {
  it('never shows raw technical errors', () => {
    expect(errorMessage({ code: 'invalid_credentials' })).toBe('Nieprawidłowy e-mail lub hasło.')
    expect(errorMessage(new TypeError('Failed to fetch'))).toMatch('Brak połączenia')
    expect(errorMessage(new Error('duplicate key value'))).toBe('Coś poszło nie tak. Spróbuj ponownie.')
  })
})
