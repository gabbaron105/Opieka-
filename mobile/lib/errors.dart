import 'package:supabase_flutter/supabase_flutter.dart';

const _messages = {
  'invalid_credentials': 'Nieprawidłowy e-mail lub hasło.',
  'email_address_invalid': 'Ten adres e-mail jest nieprawidłowy.',
  'validation_failed': 'Sprawdź, czy adres e-mail jest poprawny.',
  'weak_password': 'Hasło jest za słabe. Użyj co najmniej 8 znaków.',
  'same_password': 'Nowe hasło musi być inne niż poprzednie.',
  'user_already_exists': 'Konto z tym adresem już istnieje. Zaloguj się.',
  'otp_expired': 'Kod jest nieprawidłowy lub wygasł.',
  'over_email_send_rate_limit':
      'Wysłano za dużo wiadomości. Spróbuj ponownie później.',
  'over_request_rate_limit':
      'Za dużo prób. Odczekaj chwilę i spróbuj ponownie.',
};

String errorMessage(Object error) {
  if (error is AuthException && _messages.containsKey(error.code)) {
    return _messages[error.code]!;
  }
  final text = '${error.runtimeType} $error';
  if (RegExp(
    'socket|fetch|network|ClientException',
    caseSensitive: false,
  ).hasMatch(text)) {
    return 'Brak połączenia. Sprawdź internet i spróbuj ponownie.';
  }
  return 'Coś poszło nie tak. Spróbuj ponownie.';
}
