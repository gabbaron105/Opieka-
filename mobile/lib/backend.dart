import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'medication.dart';
import 'recipient.dart';

/// Everything the screens need from the server. Tests use a fake one.
abstract class Backend {
  /// Current user id, or null when signed out. Emits the current value first.
  Stream<String?> get userId;

  /// Returns false when the email address still has to be confirmed.
  Future<bool> signIn(String email, String password);

  /// Opens the browser; [userId] changes after coming back to the app.
  Future<void> signInWithGoogle();
  Future<void> signUp(String name, String email, String password);
  Future<void> confirmEmail(String email, String code);
  Future<void> resendConfirmation(String email);
  Future<void> requestPasswordReset(String email);
  Future<void> verifyPasswordReset(String email, String code);
  Future<void> updatePassword(String password);
  Future<void> signOut();

  Future<List<Recipient>> listRecipients();
  Future<void> saveRecipient(Recipient recipient);
  Future<void> deleteRecipient(String id);

  Future<List<Dose>> todaysDoses(String recipientId);
  Future<void> markDose(Dose dose, String? status);
  Future<List<Medication>> listMedications(String recipientId);
  Future<void> createMedication(
    String recipientId,
    Medication medication,
    num? initialQuantity,
  );

  /// [entries] is null when the schedule did not change.
  Future<void> updateMedication(
    Medication medication,
    List<ScheduleEntry>? entries, {
    required bool fromTomorrow,
  });
  Future<void> stopMedication(String id);

  // Repeating a call with the same operation id saves it only once.
  Future<void> recordPurchase(String id, num quantity, String operationId);
  Future<void> recordAsNeeded(String id, num quantity, String operationId);
  Future<DoseToConfirm?> doseToConfirm(String id);
  Future<void> recordCount(
    String id,
    num quantity,
    String operationId, {
    DoseToConfirm? dose,
    bool? doseTaken,
  });
}

/// Also set in AndroidManifest.xml, Info.plist and supabase/config.jsonc.
const _signInCallback = 'pl.projektstarsi.familycare://login-callback';

class SupabaseBackend implements Backend {
  SupabaseBackend(this._client, {this.onPlanChanged});

  final SupabaseClient _client;

  /// Called after a medication changed, to set reminders again.
  final void Function()? onPlanChanged;

  Future<void> _changePlan(Future<Object?> change) async {
    await change;
    onPlanChanged?.call();
  }

  @override
  Stream<String?> get userId => _client.auth.onAuthStateChange
      .map((state) => state.session?.user.id)
      // A failed token refresh (no internet) must not look like signing out.
      .handleError((Object _) {})
      .distinct();

  @override
  Future<bool> signIn(String email, String password) async {
    try {
      await _client.auth.signInWithPassword(email: email, password: password);
      return true;
    } on AuthException catch (e) {
      if (e.code != 'email_not_confirmed') rethrow;
      await resendConfirmation(email);
      return false;
    }
  }

  @override
  Future<void> signInWithGoogle() => _client.auth.signInWithOAuth(
    OAuthProvider.google,
    redirectTo: kIsWeb ? Uri.base.origin : _signInCallback,
  );

  @override
  Future<void> signUp(String name, String email, String password) => _client
      .auth
      .signUp(email: email, password: password, data: {'display_name': name});

  @override
  Future<void> confirmEmail(String email, String code) =>
      _client.auth.verifyOTP(email: email, token: code, type: OtpType.signup);

  @override
  Future<void> resendConfirmation(String email) =>
      _client.auth.resend(email: email, type: OtpType.signup);

  @override
  Future<void> requestPasswordReset(String email) =>
      _client.auth.resetPasswordForEmail(email);

  @override
  Future<void> verifyPasswordReset(String email, String code) =>
      _client.auth.verifyOTP(email: email, token: code, type: OtpType.recovery);

  @override
  Future<void> updatePassword(String password) =>
      _client.auth.updateUser(UserAttributes(password: password));

  @override
  Future<void> signOut() => _client.auth.signOut();

  @override
  Future<List<Recipient>> listRecipients() async {
    final rows = await _client
        .from('care_recipients')
        .select()
        .order('created_at', ascending: true);
    return rows.map(Recipient.fromRow).toList();
  }

  @override
  Future<void> saveRecipient(Recipient recipient) async {
    final id = recipient.id;
    if (id != null) {
      await _client
          .from('care_recipients')
          .update(recipient.toRow())
          .eq('id', id)
          .select('id')
          .single();
      return;
    }
    // Choosing between several families comes with family groups (stage 6).
    final family = await _client
        .from('families')
        .select('id')
        .order('created_at', ascending: true)
        .limit(1)
        .single();
    await _client.from('care_recipients').insert({
      ...recipient.toRow(),
      'family_id': family['id'],
    });
  }

  @override
  Future<void> deleteRecipient(String id) => _client
      .from('care_recipients')
      .delete()
      .eq('id', id)
      .select('id')
      .single();

  @override
  Future<List<Dose>> todaysDoses(String recipientId) async {
    final rows = await _client.rpc<List<dynamic>>(
      'get_todays_doses',
      params: {'p_care_recipient_id': recipientId},
    );
    return rows.cast<Map<String, dynamic>>().map(Dose.fromRow).toList();
  }

  @override
  Future<void> markDose(Dose dose, String? status) => _client.rpc<void>(
    'mark_scheduled_dose',
    params: {
      'p_schedule_id': dose.scheduleId,
      'p_local_date': dose.localDate,
      'p_status': status,
    },
  );

  @override
  Future<List<Medication>> listMedications(String recipientId) async {
    final (rows, stockRows) = await (
      _client
          .from('medications')
          .select(
            'id, name, strength, unit, instructions, end_date, warning_days, '
            'is_as_needed, is_active, medication_schedules('
            'time_of_day, days_of_week, dose_quantity, valid_to)',
          )
          .eq('care_recipient_id', recipientId)
          .order('name', ascending: true),
      _client.rpc<List<dynamic>>(
        'get_medication_stock',
        params: {'p_care_recipient_id': recipientId},
      ),
    ).wait;
    final stock = {
      for (final s in stockRows.cast<Map<String, dynamic>>())
        s['medication_id'] as String: Stock.fromRow(s),
    };
    return [for (final r in rows) Medication.fromRow(r, stock[r['id']])];
  }

  @override
  Future<void> createMedication(
    String recipientId,
    Medication medication,
    num? initialQuantity,
  ) => _changePlan(
    _client.rpc<void>(
      'create_medication',
      params: {
        'p_id': medication.id,
        'p_care_recipient_id': recipientId,
        'p_details': medication.toDetails(),
        'p_entries': medication.isAsNeeded
            ? null
            : [for (final e in medication.entries) e.toJson()],
        'p_initial_quantity': initialQuantity,
      },
    ),
  );

  @override
  Future<void> updateMedication(
    Medication medication,
    List<ScheduleEntry>? entries, {
    required bool fromTomorrow,
  }) => _changePlan(
    _client.rpc<void>(
      'update_medication',
      params: {
        'p_medication_id': medication.id,
        'p_details': medication.toDetails(),
        'p_entries': entries == null
            ? null
            : [for (final e in entries) e.toJson()],
        'p_from_tomorrow': fromTomorrow,
      },
    ),
  );

  @override
  Future<void> stopMedication(String id) => _changePlan(
    _client
        .from('medications')
        .update({'is_active': false})
        .eq('id', id)
        .select('id')
        .single(),
  );

  @override
  Future<void> recordPurchase(String id, num quantity, String operationId) =>
      _client.rpc<void>(
        'record_stock_event',
        params: {
          'p_medication_id': id,
          'p_kind': 'purchase',
          'p_quantity': quantity,
          'p_operation_id': operationId,
        },
      );

  @override
  Future<void> recordAsNeeded(String id, num quantity, String operationId) =>
      _client.rpc<void>(
        'record_as_needed_intake',
        params: {
          'p_medication_id': id,
          'p_quantity': quantity,
          'p_operation_id': operationId,
        },
      );

  @override
  Future<DoseToConfirm?> doseToConfirm(String id) async {
    final rows = await _client.rpc<List<dynamic>>(
      'get_dose_to_confirm',
      params: {'p_medication_id': id},
    );
    if (rows.isEmpty) return null;
    final row = rows.first as Map<String, dynamic>;
    return DoseToConfirm(
      plannedAt: row['planned_at'] as String,
      localTime: row['local_time'] as String,
    );
  }

  @override
  Future<void> recordCount(
    String id,
    num quantity,
    String operationId, {
    DoseToConfirm? dose,
    bool? doseTaken,
  }) => _client.rpc<void>(
    'record_stock_count',
    params: {
      'p_medication_id': id,
      'p_quantity': quantity,
      'p_operation_id': operationId,
      'p_dose_at': dose?.plannedAt,
      'p_dose_taken': dose == null ? null : doseTaken,
    },
  );
}
