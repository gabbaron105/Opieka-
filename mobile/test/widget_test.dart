import 'dart:async';

import 'package:family_care/app.dart';
import 'package:family_care/backend.dart';
import 'package:family_care/errors.dart';
import 'package:family_care/medication.dart';
import 'package:family_care/recipient.dart';
import 'package:family_care/reminders.dart';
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
  int googleCalls = 0;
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
  Future<void> signInWithGoogle() async {
    googleCalls++;
    _setUser('g');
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
    saved.add(
      Recipient(
        id: 'r$saveCalls',
        fullName: recipient.fullName,
        birthDate: recipient.birthDate,
        allergies: recipient.allergies,
      ),
    );
  }

  @override
  Future<void> deleteRecipient(String id) async =>
      saved.removeWhere((r) => r.id == id);

  final List<Medication> medications = [];
  List<Dose> doses = [];
  DoseToConfirm? toConfirm;
  num? initialQuantity;
  List<ScheduleEntry>? changedEntries;
  final List<String> calls = [];
  int failures = 0;

  @override
  Future<List<Dose>> todaysDoses(String recipientId) async => doses;

  @override
  Future<void> markDose(Dose dose, String? status) async {
    calls.add('mark $status');
    doses = [
      Dose(
        medicationName: dose.medicationName,
        unit: dose.unit,
        scheduleId: dose.scheduleId,
        localDate: dose.localDate,
        localTime: dose.localTime,
        quantity: dose.quantity,
        status: status,
      ),
    ];
  }

  @override
  Future<List<Medication>> listMedications(String recipientId) async =>
      List.of(medications);

  @override
  Future<void> createMedication(
    String recipientId,
    Medication medication,
    num? initialQuantity,
  ) async {
    medications.add(medication);
    this.initialQuantity = initialQuantity;
  }

  @override
  Future<void> updateMedication(
    Medication medication,
    List<ScheduleEntry>? entries, {
    required bool fromTomorrow,
  }) async {
    calls.add('update tomorrow=$fromTomorrow');
    changedEntries = entries;
  }

  @override
  Future<void> stopMedication(String id) async => calls.add('stop');

  @override
  Future<void> recordPurchase(String id, num quantity, String op) async {
    calls.add('purchase $quantity $op');
    if (failures-- > 0) throw Exception('SocketException');
  }

  @override
  Future<void> recordAsNeeded(String id, num quantity, String op) async =>
      calls.add('intake $quantity');

  @override
  Future<DoseToConfirm?> doseToConfirm(String id) async => toConfirm;

  @override
  Future<void> recordCount(
    String id,
    num quantity,
    String operationId, {
    DoseToConfirm? dose,
    bool? doseTaken,
  }) async => calls.add('count $quantity $doseTaken');
}

class FakeReminders implements Reminders {
  bool enabled = false;
  bool names = false;
  bool allowed = true;
  bool exact = false;
  final List<String> calls = [];
  final _marked = StreamController<void>.broadcast();

  @override
  Future<ReminderSettings> settings() async =>
      (enabled: enabled, showNames: names, allowed: allowed, exact: exact);
  @override
  Future<bool> setEnabled(bool on) async {
    if (on && !allowed) return false;
    enabled = on;
    return true;
  }

  @override
  Future<void> setShowNames(bool show) async => names = show;
  @override
  Future<void> requestExact() async => exact = true;
  @override
  Future<void> sendPending() async => calls.add('send');
  @override
  Future<void> refresh() async => calls.add('refresh');
  @override
  Future<void> clear() async => calls.add('clear');
  @override
  Stream<void> get marked => _marked.stream;
}

const _mum = Recipient(id: '1', fullName: 'Mama');
const _med = Medication(
  id: 'm',
  name: 'Lek',
  entries: [ScheduleEntry(time: '08:00', quantity: 0.5)],
  stock: Stock(
    status: StockStatus.low,
    quantity: 2.5,
    daysLeft: 5,
    runsOutOn: '2027-01-02',
  ),
);

Future<void> open(
  WidgetTester tester,
  Backend backend, {
  Reminders? reminders,
}) async {
  // A small phone with enlarged system text must not overflow.
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = 1.5;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(CareApp(backend: backend, reminders: reminders));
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
    expect(find.text('Dzisiaj'), findsOneWidget);
    await tap(t, find.text('Wyloguj się'));
    expect(filled('Zaloguj się'), findsOneWidget);
  });

  testWidgets('Google sign-in opens home', (t) async {
    final backend = FakeBackend();
    await open(t, backend);
    await tap(t, find.text('Zaloguj się przez Google'));
    expect(backend.googleCalls, 1);
    expect(find.text('Dzisiaj'), findsOneWidget);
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
    expect(find.text('Dzisiaj'), findsOneWidget);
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
    expect(find.text('Dzisiaj'), findsOneWidget);
  });

  testWidgets('a person can be added with only a name', (t) async {
    final backend = FakeBackend(user: 'a');
    await open(t, backend);
    await tap(t, find.text('Dodaj osobę'));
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
    expect(find.text('Mama'), findsOneWidget);
  });

  testWidgets('deleting needs confirmation', (t) async {
    final backend = FakeBackend(user: 'a')
      ..saved.add(const Recipient(id: '1', fullName: 'Tata'));
    await open(t, backend);
    await tap(t, find.text('Profil'));
    await tap(t, find.text('Usuń tę osobę'));
    await tap(t, find.text('Nie usuwaj'));
    expect(backend.saved, hasLength(1));
    await tap(t, find.text('Usuń tę osobę'));
    await tap(t, find.text('Tak, usuń na zawsze'));
    expect(backend.saved, isEmpty);
    expect(find.text('Dzisiaj'), findsOneWidget);
  });

  testWidgets('home shows and marks doses, and warns', (t) async {
    final backend = FakeBackend(user: 'a')
      ..saved.add(_mum)
      ..medications.add(_med)
      ..doses = [
        const Dose(
          medicationName: 'Lek',
          unit: 'tabl.',
          scheduleId: 's',
          localDate: '2026-12-28',
          localTime: '08:00',
          quantity: 0.5,
        ),
      ];
    await open(t, backend);
    expect(find.text('Lek: Zabraknie za 5 dni (02.01.2027).'), findsOneWidget);
    expect(find.textContaining('0,5 tabl.'), findsOneWidget);
    await tap(t, find.text('Wzięty'));
    expect(find.text('✓ Wzięty'), findsOneWidget);
    await tap(t, find.text('Cofnij'));
    expect(backend.calls, ['mark taken', 'mark null']);
  });

  testWidgets('a medication with half a tablet can be added', (t) async {
    final backend = FakeBackend(user: 'a')..saved.add(_mum);
    await open(t, backend);
    await tap(t, filled('Leki'));
    await tap(t, filled('Dodaj lek'));
    await tap(t, filled('Zapisz'));
    expect(find.text('Wpisz nazwę leku.'), findsOneWidget);
    await fill(t, 'Nazwa leku', 'Lek');
    await fill(t, 'Ilość (tabl.)', '0,5');
    await fill(t, 'Ile masz teraz? (tabl.)', '30');
    await tap(t, find.text('nd'));
    await tap(t, filled('Zapisz'));
    final saved = backend.medications.single;
    expect(saved.entries.single.quantity, 0.5);
    expect(saved.entries.single.days, [1, 2, 3, 4, 5, 6]);
    expect(backend.initialQuantity, 30);
  });

  testWidgets('unchanged hours are not sent again', (t) async {
    final backend = FakeBackend(user: 'a')
      ..saved.add(_mum)
      ..medications.add(_med);
    await open(t, backend);
    await tap(t, filled('Leki'));
    await tap(t, find.text('Zapas i szczegóły'));
    await tap(t, find.text('Zmień lek lub godziny'));
    await fill(t, 'Nazwa leku', 'Nowa nazwa');
    await tap(t, filled('Zapisz'));
    expect(backend.changedEntries, isNull);
    await tap(t, find.text('Zmień lek lub godziny'));
    await fill(t, 'Ilość (tabl.)', '1');
    await tap(t, filled('Zapisz'));
    expect(backend.changedEntries!.single.quantity, 1);
    expect(backend.calls.last, 'update tomorrow=true');
  });

  testWidgets('retry after a lost connection is the same purchase', (t) async {
    final backend = FakeBackend(user: 'a')
      ..saved.add(_mum)
      ..medications.add(_med)
      ..failures = 1;
    await open(t, backend);
    await tap(t, filled('Leki'));
    await tap(t, find.text('Zapas i szczegóły'));
    await tap(t, find.text('Dodaj kupione opakowanie'));
    await fill(t, 'Ile dokupiono? (tabl.)', '30');
    await tap(t, filled('Zapisz'));
    expect(find.textContaining('Brak połączenia'), findsOneWidget);
    await tap(t, filled('Zapisz'));
    expect(backend.calls, hasLength(2));
    expect(backend.calls.first, backend.calls.last);
  });

  testWidgets('counting asks about a dose close to now', (t) async {
    final backend = FakeBackend(user: 'a')
      ..saved.add(_mum)
      ..medications.add(_med)
      ..toConfirm = const DoseToConfirm(plannedAt: 'x', localTime: '08:00');
    await open(t, backend);
    await tap(t, filled('Leki'));
    await tap(t, find.text('Zapas i szczegóły'));
    await tap(t, find.text('Przelicz zapas'));
    await fill(t, 'Ile jest teraz w opakowaniu? (tabl.)', '12,5');
    await tap(t, filled('Zapisz'));
    expect(backend.calls, isEmpty);
    await tap(t, find.text('Nie, jest w opakowaniu'));
    await tap(t, filled('Zapisz'));
    expect(backend.calls, ['count 12.5 false']);
  });

  testWidgets('reminders can be turned on, names stay hidden', (t) async {
    final reminders = FakeReminders();
    await open(
      t,
      FakeBackend(user: 'a')..saved.add(_mum),
      reminders: reminders,
    );
    await tap(t, find.text('Przypomnienia o lekach'));
    expect(find.text('Pokazuj nazwy leków'), findsNothing);
    await tap(t, find.text('Przypominaj na tym telefonie'));
    expect(reminders.enabled, isTrue);
    expect(reminders.names, isFalse);
    await tap(t, find.text('Zezwól na dokładną godzinę'));
    expect(find.text('Zezwól na dokładną godzinę'), findsNothing);
  });

  testWidgets('blocked notifications are explained', (t) async {
    final reminders = FakeReminders()..allowed = false;
    await open(
      t,
      FakeBackend(user: 'a')..saved.add(_mum),
      reminders: reminders,
    );
    await tap(t, find.text('Przypomnienia o lekach'));
    await tap(t, find.text('Przypominaj na tym telefonie'));
    expect(find.textContaining('Telefon blokuje'), findsOneWidget);
  });

  testWidgets('home follows reminders and signing out clears them', (t) async {
    final reminders = FakeReminders();
    final backend = FakeBackend(user: 'a')..saved.add(_mum);
    await open(t, backend, reminders: reminders);
    expect(reminders.calls, ['send', 'refresh']);
    backend.saved.add(const Recipient(id: '2', fullName: 'Tata'));
    reminders._marked.add(null);
    await t.pumpAndSettle();
    expect(find.text('Tata'), findsOneWidget);
    await tap(t, find.text('Wyloguj się'));
    expect(reminders.calls.last, 'clear');
  });

  test('quantities', () {
    expect(parseQuantity('0,5'), 0.5);
    expect(parseQuantity('dwie'), isNull);
    expect(parseQuantity('-1'), isNull);
    expect(formatQuantity(30.0), '30');
    expect(formatQuantity(5.5), '5,5');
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
