import 'dart:convert';

import 'medication.dart';

/// Turns doses from the server into notifications. Nothing here touches the phone,
/// so all of it can be tested.

class ReminderDose {
  const ReminderDose({
    required this.recipientId,
    required this.recipientName,
    required this.medicationName,
    required this.unit,
    required this.scheduleId,
    required this.localDate,
    required this.localTime,
    required this.plannedAt,
    required this.quantity,
    this.status,
  });

  factory ReminderDose.fromRow(Map<String, dynamic> row) => ReminderDose(
    recipientId: row['care_recipient_id'] as String,
    recipientName: row['recipient_name'] as String,
    medicationName: [
      row['medication_name'] as String?,
      row['medication_strength'] as String?,
    ].nonNulls.join(' '),
    unit: row['unit'] as String,
    scheduleId: row['schedule_id'] as String,
    localDate: row['local_date'] as String,
    localTime: row['local_time'] as String,
    plannedAt: DateTime.parse(row['planned_at'] as String).toUtc(),
    quantity: row['quantity'] as num,
    status: row['status'] as String?,
  );

  final String recipientId;
  final String recipientName;
  final String medicationName;
  final String unit;
  final String scheduleId;
  final String localDate;
  final String localTime;
  final DateTime plannedAt;
  final num quantity;
  final String? status;
}

class Reminder {
  const Reminder({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    this.payload,
    this.isMany = false,
  });

  final int id;
  final DateTime at;
  final String title;
  final String body;

  /// Null when there is nothing to mark, so no buttons are shown.
  final String? payload;
  final bool isMany;

  @override
  String toString() => '$id|$at|$title|$body|$payload';
}

const openAppReminderId = 1;

/// One reminder for all medications of one person at the same time.
({List<Reminder> upcoming, List<int> handled}) buildReminders(
  List<ReminderDose> doses, {
  required String userId,
  required DateTime now,
  required bool showNames,
  required int limit,
  required int days,
}) {
  final groups = <String, List<ReminderDose>>{};
  for (final d in doses) {
    final key = '${d.recipientId}|${d.plannedAt.toIso8601String()}';
    groups.putIfAbsent(key, () => []).add(d);
  }

  final all = <Reminder>[];
  final handled = <int>[];
  for (final MapEntry(:key, value: group) in groups.entries) {
    final id = _stableId(key);
    final open = group.where((d) => d.status == null).toList();
    if (open.isEmpty) {
      handled.add(id);
      continue;
    }
    final first = open.first;
    if (!first.plannedAt.isAfter(now)) continue;
    final what = showNames
        ? open
              .map(
                (d) =>
                    '${d.medicationName}, ${formatQuantity(d.quantity)} ${d.unit}',
              )
              .join('; ')
        : open.length == 1
        ? '1 lek'
        : 'leki: ${open.length}';
    all.add(
      Reminder(
        id: id,
        at: first.plannedAt,
        title: 'Pora na leki (${first.localTime})',
        body: '${first.recipientName}: $what',
        payload: encodePayload(userId, open),
        isMany: open.length > 1,
      ),
    );
  }
  all.sort((a, b) => a.at.compareTo(b.at));

  final upcoming = all.take(limit - 1).toList();
  // Phones keep a limited number of reminders. Before they run out, ask to open
  // the app, which sets the next ones. Silence would look like "nothing to take".
  if (upcoming.isNotEmpty) {
    final last = upcoming.last.at;
    if (all.length > upcoming.length ||
        last.isAfter(now.add(Duration(days: days - 8)))) {
      upcoming.add(
        Reminder(
          id: openAppReminderId,
          at: last.add(const Duration(minutes: 1)),
          title: 'Otwórz aplikację Opieka',
          body: 'Bez tego nie przyjdą kolejne przypomnienia o lekach.',
        ),
      );
    }
  }
  return (upcoming: upcoming, handled: handled);
}

/// The same between app starts, unlike [Object.hashCode].
int _stableId(String text) {
  var hash = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0x7fffffff;
  }
  return hash <= openAppReminderId ? hash + 2 : hash;
}

String encodePayload(String userId, List<ReminderDose> doses) => jsonEncode({
  'user': userId,
  'doses': [
    for (final d in doses) [d.scheduleId, d.localDate],
  ],
});

/// A press of a notification button that the server may not know about yet.
class PendingMark {
  const PendingMark(this.userId, this.scheduleId, this.localDate, this.status);

  static const prefix = 'pending_mark|';

  static List<PendingMark> fromAction(String? payload, String? actionId) {
    if (payload == null || (actionId != 'taken' && actionId != 'skipped')) {
      return const [];
    }
    final data = jsonDecode(payload) as Map<String, dynamic>;
    return [
      for (final d in (data['doses'] as List).cast<List<dynamic>>())
        PendingMark(
          data['user'] as String,
          d[0] as String,
          d[1] as String,
          actionId!,
        ),
    ];
  }

  static PendingMark? fromEntry(String key, Object? value) {
    final parts = key.split('|');
    if (!key.startsWith(prefix) || parts.length != 4 || value is! String) {
      return null;
    }
    return PendingMark(parts[1], parts[2], parts[3], value);
  }

  final String userId;
  final String scheduleId;
  final String localDate;
  final String status;

  String get key => '$prefix$userId|$scheduleId|$localDate';
}
