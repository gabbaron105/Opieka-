import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/timezone.dart' as tz;

import 'reminder.dart';
import 'supabase_setup.dart';

typedef ReminderSettings = ({
  bool enabled,
  bool showNames,

  /// False when notifications are blocked in the phone settings.
  bool allowed,

  /// False when Android may deliver them late.
  bool exact,
});

/// Medication reminders on this phone. Null in the web preview.
abstract class Reminders {
  Future<ReminderSettings> settings();

  /// Asks for permission when turning on. Returns false when it was refused.
  Future<bool> setEnabled(bool enabled);
  Future<void> setShowNames(bool show);
  Future<void> requestExact();

  /// Sends button presses that could not be sent before.
  Future<void> sendPending();

  /// Sets reminders again from the current plan. Never throws: without internet
  /// the reminders set before stay as they are.
  Future<void> refresh();

  /// Removes everything from the phone after signing out.
  Future<void> clear();

  /// A dose was marked from a notification.
  Stream<void> get marked;
}

const _portName = 'reminder_marked';
const _days = 30;

class LocalReminders implements Reminders {
  LocalReminders(this._client);

  final SupabaseClient _client;
  final _plugin = FlutterLocalNotificationsPlugin();
  final _prefs = SharedPreferencesAsync();
  final _marked = StreamController<void>.broadcast();
  final _port = ReceivePort();

  // One change of the phone's reminders at a time.
  Future<void> _queue = Future.value();

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  String get _userKey => 'reminders|${_client.auth.currentUser?.id}';

  Future<void> start() async {
    IsolateNameServer.removePortNameMapping(_portName);
    IsolateNameServer.registerPortWithName(_port.sendPort, _portName);
    _port.listen((_) => _marked.add(null));
    await _plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('ic_notification'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
          notificationCategories: [
            for (final many in [false, true])
              DarwinNotificationCategory(
                _category(many),
                actions: [
                  DarwinNotificationAction.plain('taken', _taken(many)),
                  DarwinNotificationAction.plain('skipped', _skipped(many)),
                ],
              ),
          ],
        ),
      ),
      onDidReceiveNotificationResponse: onReminderAction,
      onDidReceiveBackgroundNotificationResponse: onReminderAction,
    );
  }

  @override
  Stream<void> get marked => _marked.stream;

  @override
  Future<ReminderSettings> settings() async => (
    enabled: await _prefs.getBool('$_userKey|enabled') ?? false,
    showNames: await _prefs.getBool('$_userKey|names') ?? false,
    allowed:
        await _android?.areNotificationsEnabled() ??
        (await _ios?.checkPermissions())?.isEnabled ??
        false,
    exact: await _android?.canScheduleExactNotifications() ?? true,
  );

  @override
  Future<bool> setEnabled(bool enabled) async {
    if (enabled) {
      final allowed =
          await _android?.requestNotificationsPermission() ??
          await _ios?.requestPermissions(alert: true, sound: true) ??
          false;
      if (!allowed) return false;
    }
    await _prefs.setBool('$_userKey|enabled', enabled);
    await (enabled ? refresh() : clear());
    return true;
  }

  @override
  Future<void> setShowNames(bool show) async {
    await _prefs.setBool('$_userKey|names', show);
    await refresh();
  }

  @override
  Future<void> requestExact() async {
    await _android?.requestExactAlarmsPermission();
    await refresh();
  }

  @override
  Future<void> sendPending() => _sendPending(_client, _prefs);

  @override
  Future<void> clear() => _enqueue(_plugin.cancelAll);

  @override
  Future<void> refresh() => _enqueue(_refresh);

  Future<void> _enqueue(Future<void> Function() job) =>
      _queue = _queue.then((_) => job()).catchError((Object e) {
        debugPrint('Reminders: $e');
      });

  Future<void> _refresh() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return;
    await sendPending();
    final current = await settings();
    if (!current.enabled) return;

    final rows = await _client.rpc<List<dynamic>>(
      'get_reminder_doses',
      params: {'p_days': _days},
    );
    final (:upcoming, :handled) = buildReminders(
      [for (final r in rows) ReminderDose.fromRow(r as Map<String, dynamic>)],
      userId: userId,
      now: DateTime.now(),
      showNames: current.showNames,
      // iPhone keeps at most 64.
      limit: defaultTargetPlatform == TargetPlatform.iOS ? 60 : 150,
      days: _days,
    );
    // Signed out while waiting for the server.
    if (_client.auth.currentUser?.id != userId) return;

    for (final id in handled) {
      await _plugin.cancel(id: id);
    }
    await _plugin.cancelAllPendingNotifications();
    for (final r in upcoming) {
      if (!r.at.isAfter(DateTime.now())) continue;
      await _plugin.zonedSchedule(
        id: r.id,
        scheduledDate: tz.TZDateTime.from(r.at, tz.UTC),
        title: r.title,
        body: r.body,
        payload: r.payload,
        notificationDetails: _details(r),
        androidScheduleMode: current.exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  static String _category(bool many) => many ? 'doses' : 'dose';
  static String _taken(bool many) => many ? 'Wszystkie wzięte' : 'Wzięty';
  static String _skipped(bool many) => many ? 'Pominięte' : 'Pominięty';

  static NotificationDetails _details(Reminder r) => NotificationDetails(
    android: AndroidNotificationDetails(
      'medication_reminders',
      'Przypomnienia o lekach',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
      styleInformation: BigTextStyleInformation(r.body),
      actions: [
        if (r.payload != null) ...[
          AndroidNotificationAction('taken', _taken(r.isMany)),
          AndroidNotificationAction('skipped', _skipped(r.isMany)),
        ],
      ],
    ),
    iOS: DarwinNotificationDetails(
      categoryIdentifier: r.payload == null ? null : _category(r.isMany),
    ),
  );
}

/// Runs without the app being open, usually in a separate isolate.
@pragma('vm:entry-point')
Future<void> onReminderAction(NotificationResponse response) async {
  final marks = PendingMark.fromAction(response.payload, response.actionId);
  if (marks.isEmpty) return;
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();

  // Saved on the phone first, so a press without internet is not lost.
  final prefs = SharedPreferencesAsync();
  for (final m in marks) {
    await prefs.setString(m.key, m.status);
  }
  try {
    await _sendPending(await supabaseInBackground(), prefs);
  } catch (e) {
    debugPrint('Reminders: $e'); // sent when the app is opened
  }
  IsolateNameServer.lookupPortByName(_portName)?.send(null);
}

Future<void> _sendPending(
  SupabaseClient client,
  SharedPreferencesAsync prefs,
) async {
  final userId = client.auth.currentUser?.id;
  if (userId == null) return;
  final saved = await prefs.getAll();
  for (final MapEntry(:key, :value) in saved.entries) {
    final mark = PendingMark.fromEntry(key, value);
    if (mark == null || mark.userId != userId) continue;
    try {
      await client.rpc<void>(
        'mark_scheduled_dose',
        params: {
          'p_schedule_id': mark.scheduleId,
          'p_local_date': mark.localDate,
          'p_status': mark.status,
        },
      );
    } on PostgrestException catch (e) {
      // Will never succeed: the plan changed or access was taken away.
      const final_ = {'dose_not_planned', 'dose_too_far_ahead'};
      if (!final_.contains(e.message) && e.code != '42501') rethrow;
    }
    // Pressed again in the meantime: keep the newer answer.
    if (await prefs.getString(key) == value) await prefs.remove(key);
  }
}
