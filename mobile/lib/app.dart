import 'package:material_ui/material_ui.dart';

import 'backend.dart';
import 'reminders.dart';
import 'screens/auth_screens.dart';
import 'screens/home_screen.dart';

class CareApp extends StatefulWidget {
  const CareApp({super.key, required this.backend, this.reminders});

  final Backend backend;
  final Reminders? reminders;

  @override
  State<CareApp> createState() => _CareAppState();
}

class _CareAppState extends State<CareApp> {
  late final Stream<String?> _userId = widget.backend.userId.map((id) {
    if (id == null) widget.reminders?.clear();
    return id;
  });

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Opieka',
    debugShowCheckedModeBanner: false,
    locale: const Locale('pl'),
    supportedLocales: const [Locale('pl')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: _theme(),
    home: StreamBuilder<String?>(
      stream: _userId,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: Text('Wczytuję…')));
        }
        final userId = snapshot.data;
        if (userId == null) return LoginScreen(backend: widget.backend);
        // The key drops one user's data when another signs in.
        return HomeScreen(
          key: ValueKey(userId),
          backend: widget.backend,
          reminders: widget.reminders,
        );
      },
    ),
  );
}

ThemeData _theme() {
  const accent = Color(0xFF0F5C56);
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    primary: accent,
    error: const Color(0xFFA3221B),
  );
  const buttonText = TextStyle(fontSize: 18, fontWeight: FontWeight.w600);
  final base = ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: const Color(0xFFF1F5F4),
  );
  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: 18),
      bodyLarge: base.textTheme.bodyLarge?.copyWith(fontSize: 18),
      bodySmall: base.textTheme.bodySmall?.copyWith(fontSize: 16),
      labelLarge: base.textTheme.labelLarge?.copyWith(fontSize: 16),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
      filled: true,
      fillColor: Colors.white,
    ),
    cardTheme: const CardThemeData(color: Colors.white, elevation: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: buttonText,
      ),
    ),
  );
}
