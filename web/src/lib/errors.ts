const MESSAGES: Record<string, string> = {
  invalid_credentials: 'Nieprawidłowy e-mail lub hasło.',
  email_address_invalid: 'Ten adres e-mail jest nieprawidłowy.',
  validation_failed: 'Sprawdź, czy adres e-mail jest poprawny.',
  weak_password: 'Hasło jest za słabe. Użyj co najmniej 8 znaków.',
  same_password: 'Nowe hasło musi być inne niż poprzednie.',
  user_already_exists: 'Konto z tym adresem już istnieje. Zaloguj się.',
  otp_expired: 'Kod jest nieprawidłowy lub wygasł.',
  over_email_send_rate_limit: 'Wysłano za dużo wiadomości. Spróbuj ponownie później.',
  over_request_rate_limit: 'Za dużo prób. Odczekaj chwilę i spróbuj ponownie.',
}

// Raised by our own database functions as the message, not the code.
const DATABASE_MESSAGES: Record<string, string> = {
  operation_id_conflict: 'Ta zmiana jest już zapisana z inną ilością. Wróć i sprawdź zapas.',
  dose_too_far_ahead: 'Na oznaczenie tej dawki jest jeszcze za wcześnie.',
  dose_not_planned: 'Tej dawki nie ma już w planie. Odśwież stronę.',
}

export function errorCode(error: unknown): string | undefined {
  if (typeof error !== 'object' || error === null || !('code' in error)) return undefined
  return typeof error.code === 'string' ? error.code : undefined
}

export function errorMessage(error: unknown): string {
  const known = MESSAGES[errorCode(error) ?? '']
  if (known) return known
  if (typeof error === 'object' && error !== null && 'message' in error) {
    const own = DATABASE_MESSAGES[String(error.message)]
    if (own) return own
  }
  const text = error instanceof Error ? `${error.name} ${error.message}` : ''
  if (/fetch|network/i.test(text)) return 'Brak połączenia. Sprawdź internet i spróbuj ponownie.'
  return 'Coś poszło nie tak. Spróbuj ponownie.'
}
