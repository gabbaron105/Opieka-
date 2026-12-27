import 'package:family_care/reminder.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 28, 10);

ReminderDose dose(
  String schedule,
  DateTime at, {
  String? status,
  String person = 'r',
}) => ReminderDose(
  recipientId: person,
  recipientName: 'Mama',
  medicationName: 'Lek $schedule',
  unit: 'tabl.',
  scheduleId: schedule,
  localDate: '2026-12-28',
  localTime: '18:00',
  plannedAt: at,
  quantity: 0.5,
  status: status,
);

({List<Reminder> upcoming, List<int> handled}) build(
  List<ReminderDose> doses, {
  bool showNames = false,
  int limit = 60,
}) => buildReminders(
  doses,
  userId: 'u',
  now: now,
  showNames: showNames,
  limit: limit,
  days: 30,
);

void main() {
  final evening = DateTime.utc(2026, 12, 28, 17);

  test('one reminder per person and time, without medication names', () {
    final r = build([
      dose('a', evening),
      dose('b', evening),
      dose('c', evening, person: 'other'),
    ]).upcoming;
    expect(r, hasLength(2));
    expect(r.first.title, 'Pora na leki (18:00)');
    expect(r.first.body, 'Mama: leki: 2');
    expect(r.first.isMany, isTrue);
    expect(r.last.body, 'Mama: 1 lek');
    expect(r.map((x) => x.id).toSet(), hasLength(2));
  });

  test('names are shown only on request', () {
    final doses = [dose('a', evening)];
    expect(
      build(doses, showNames: true).upcoming.single.body,
      'Mama: Lek a, 0,5 tabl.',
    );
  });

  test('marked doses are left out and their reminder is removed', () {
    final id = build([dose('a', evening)]).upcoming.single.id;
    final marked = build([dose('a', evening, status: 'taken')]);
    expect(marked.upcoming, isEmpty);
    expect(marked.handled, [id]);
    final half = build([
      dose('a', evening, status: 'taken'),
      dose('b', evening),
    ]);
    expect(half.handled, isEmpty);
    expect(PendingMark.fromAction(half.upcoming.single.payload, 'taken'), [
      isA<PendingMark>().having((m) => m.scheduleId, 'schedule', 'b'),
    ]);
  });

  test('past doses are not scheduled', () {
    expect(build([dose('a', now)]).upcoming, isEmpty);
  });

  test('asks to open the app before reminders run out', () {
    final r = build([
      for (var i = 1; i <= 20; i++) dose('a', now.add(Duration(hours: i))),
    ], limit: 10).upcoming;
    expect(r, hasLength(10));
    expect(r.last.id, openAppReminderId);
    expect(r.last.payload, isNull);
    final long = build([dose('a', now.add(const Duration(days: 29)))]).upcoming;
    expect(long.last.id, openAppReminderId);
  });

  test('a press survives being saved on the phone', () {
    final payload = build([dose('a', evening), dose('b', evening)])
        .upcoming
        .single
        .payload;
    final marks = PendingMark.fromAction(payload, 'skipped');
    expect(marks, hasLength(2));
    final read = PendingMark.fromEntry(marks.first.key, marks.first.status)!;
    expect(read.userId, 'u');
    expect(read.scheduleId, 'a');
    expect(read.localDate, '2026-12-28');
    expect(read.status, 'skipped');
    // Opening the notification is not an answer.
    expect(PendingMark.fromAction(payload, null), isEmpty);
    expect(PendingMark.fromEntry('reminders|u|enabled', true), isNull);
  });
}
