import 'package:supabase_flutter/supabase_flutter.dart';

import 'recipient.dart';

/// Everything the screens need from the server. Tests use a fake one.
abstract class Backend {
  /// Current user id, or null when signed out. Emits the current value first.
  Stream<String?> get userId;

  /// Returns false when the email address still has to be confirmed.
  Future<bool> signIn(String email, String password);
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
}

class SupabaseBackend implements Backend {
  SupabaseBackend(this._client);

  final SupabaseClient _client;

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
  Future<void> signUp(String name, String email, String password) =>
      _client.auth.signUp(
        email: email,
        password: password,
        data: {'display_name': name},
      );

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
}
