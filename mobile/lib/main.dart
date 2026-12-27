import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'backend.dart';
import 'reminders.dart';
import 'supabase_setup.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final client = await startSupabase();
  LocalReminders? reminders;
  if (!kIsWeb) {
    reminders = LocalReminders(client);
    await reminders.start();
  }
  runApp(
    CareApp(
      backend: SupabaseBackend(
        client,
        onPlanChanged: () => unawaited(reminders?.refresh()),
      ),
      reminders: reminders,
    ),
  );
}
