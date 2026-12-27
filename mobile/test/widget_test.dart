import 'dart:async';

import 'package:family_care/app.dart';
import 'package:family_care/backend.dart';
import 'package:family_care/errors.dart';
import 'package:family_care/recipient.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

class FakeBackend implements Backend {
  FakeBackend({this._user});

  String? _user;
  final _changes = StreamController<String?>.broadcast();
  final List<Recipient> saved = [];
  bool confirmed = true;
  int saveCalls = 0;
  String? newPassword;

  void _setUser(String? id) => _changes.add(_user = id);

  @override
  Stream<String?> get userId async* {
    yield _user;
    yield* _changes.stream;
  }

  @override
  Future<bool> signIn(String email, String password) async {
    if (password != 'dobre-haslo') {
      throw const AuthException('bad', code: 'invalid_credentials');
    }
    if (confirmed) _setUser('a');
    return confirmed;
  }

  @override
  Future<void> signUp(String name, String email, String password) async {}

  @override
  Future<void> confirmEmail(String email, String code) async {
    if (code != '123456') {
      throw const AuthException('bad', code: 'otp_expired');
    }
    _setUser('a');
  }

  @override
  Future<void> resendConfirmation(String email) async {}
  @override
  Future<void> requestPasswordReset(String email) async {}
  @override
  Future<void> verifyPasswordReset(String email, String code) async =>
      _setUser('a');
  @override
  Future<void> updatePassword(String password) async => newPassword = password;
  @override
  Future<void> signOut() async => _setUser(null);

  @override
  Future<List<Recipient>> listRecipients() async => List.of(saved);

  @override
  Future<void> saveRecipient(Recipient recipient) async {
    saveCalls++;
    saved.add(recipient);
  }

  @override
  Future<void> deleteRecipient(String id) async =>
      saved.removeWhere((r) => r.id == id);
}

Future<void> open(WidgetTester tester, Backend backend) async {
  // A small phone with enlarged system text must not overflow.
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = 1.5;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(CareApp(backend: backend));
  await tester.pumpAndSettle();
}

Future<void> fill(WidgetTester tester, String label, String text) async {
  final field = find.widgetWithText(TextFormField, label);
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
  // The focused field scrolls itself into view; let that finish.
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder filled(String text) => find.widgetWithText(FilledButton, text);

void main() {
  testWidgets('login explains a wrong password, then opens home', (t) async {
    await open(t, FakeBackend());
    await fill(t, 'E-mail', 'a@test.local');
    await fill(t, 'Hasło', 'zle');
    await tap(t, filled('Zaloguj się'));
    expect(find.text('Nieprawidłowy e-mail lub hasło.'), findsOneWidget);
    await fill(t, 'Hasło', 'dobre-haslo');
    await tap(t, filled('Zaloguj się'));
    expect(find.text('Kim się opiekujesz?'), findsOneWidget);
    await tap(t, find.text('Wyloguj się'));
    expect(filled('Zaloguj się'), findsOneWidget);
  });

  testWidgets('sign-up validates input and finishes with a code', (t) async {
    await open(t, FakeBackend());
    await tap(t, find.text('Załóż konto'));
    await fill(t, 'Twoje imię', 'Ania');
    await fill(t, 'E-mail', 'a@test.local');
    await fill(t, 'Hasło', 'krotkie');
    await tap(t, filled('Załóż konto'));
    expect(find.text('Użyj co najmniej 8 znaków.'), findsOneWidget);
    await fill(t, 'Hasło', 'dobre-haslo');
    await tap(t, filled('Załóż konto'));
    await fill(t, 'Kod z e-maila', '000000');
    await tap(t, filled('Potwierdź'));
    expect(find.text('Kod jest nieprawidłowy lub wygasł.'), findsOneWidget);
    await fill(t, 'Kod z e-maila', '123456');
    await tap(t, filled('Potwierdź'));
    expect(find.text('Kim się opiekujesz?'), findsOneWidget);
  });

  testWidgets('unconfirmed account is asked for the code', (t) async {
    await open(t, FakeBackend()..confirmed = false);
    await fill(t, 'E-mail', 'a@test.local');
    await fill(t, 'Hasło', 'dobre-haslo');
    await tap(t, filled('Zaloguj się'));
    expect(find.text('Sprawdź pocztę'), findsOneWidget);
  });

  testWidgets('password reset asks for the new password last', (t) async {
    final backend = FakeBackend();
    await open(t, backend);
    await tap(t, find.text('Nie pamiętam hasła'));
    await fill(t, 'E-mail', 'a@test.local');
    await tap(t, filled('Wyślij kod'));
    await fill(t, 'Kod z e-maila', '123456');
    await tap(t, filled('Dalej'));
    expect(backend.newPassword, isNull);
    await fill(t, 'Nowe hasło', 'nowe-haslo-1');
    await tap(t, filled('Zapisz hasło'));
    expect(backend.newPassword, 'nowe-haslo-1');
    expect(find.text('Kim się opiekujesz?'), findsOneWidget);
  });

  testWidgets('a person can be added with only a name', (t) async {
    final backend = FakeBackend(user: 'a');
    await open(t, backend);
    await tap(t, filled('Dodaj osobę'));
    await tap(t, filled('Zapisz'));
    expect(find.text('Wpisz imię.'), findsOneWidget);
    await fill(t, 'Imię lub jak ją/jego nazywasz', ' Mama ');
    await fill(t, 'Data urodzenia', '31.02.1948');
    await tap(t, filled('Zapisz'));
    expect(backend.saveCalls, 0);
    await fill(t, 'Data urodzenia', '1.5.1948');
    await tap(t, filled('Zapisz'));
    expect(backend.saveCalls, 1);
    expect(backend.saved.single.fullName, 'Mama');
    expect(backend.saved.single.birthDate, '1948-05-01');
    expect(backend.saved.single.allergies, isNull);
    expect(find.text('01.05.1948'), findsOneWidget);
  });

  testWidgets('deleting needs confirmation', (t) async {
    final backend = FakeBackend(user: 'a')
      ..saved.add(const Recipient(id: '1', fullName: 'Tata'));
    await open(t, backend);
    await tap(t, find.text('Edytuj'));
    await tap(t, find.text('Usuń tę osobę'));
    await tap(t, find.text('Nie usuwaj'));
    expect(backend.saved, hasLength(1));
    await tap(t, find.text('Usuń tę osobę'));
    await tap(t, find.text('Tak, usuń na zawsze'));
    expect(backend.saved, isEmpty);
    expect(find.text('Kim się opiekujesz?'), findsOneWidget);
  });

  test('dates', () {
    final today = DateTime(2026, 12, 27);
    expect(parsePolishDate('01.05.1948', today: today), '1948-05-01');
    expect(parsePolishDate('29.02.2025', today: today), isNull);
    expect(parsePolishDate('28.12.2026', today: today), isNull);
    expect(parsePolishDate('1948', today: today), isNull);
    expect(formatDate('1948-05-01'), '01.05.1948');
  });

  test('technical errors are never shown', () {
    expect(
      errorMessage(Exception('duplicate key')),
      'Coś poszło nie tak. Spróbuj ponownie.',
    );
  });
}
