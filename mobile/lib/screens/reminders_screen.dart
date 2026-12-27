import 'package:material_ui/material_ui.dart';

import '../reminders.dart';
import '../widgets.dart';

class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key, required this.reminders});

  final Reminders reminders;

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen>
    with LoadState<RemindersScreen, ReminderSettings>, ActionState {
  bool _refused = false;

  @override
  Future<ReminderSettings> fetch() => widget.reminders.settings();

  void _change(Future<void> Function() action) => run(() async {
    await action();
    await load();
  });

  @override
  Widget build(BuildContext context) => buildPage(
    title: 'Przypomnienia o lekach',
    content: (s) => [
      const Text(
        'O godzinie dawki ten telefon pokaże powiadomienie. '
        'Od razu zaznaczysz w nim, czy lek został wzięty.',
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Przypominaj na tym telefonie'),
        value: s.enabled,
        onChanged: busy
            ? null
            : (on) => _change(
                () async => _refused = !await widget.reminders.setEnabled(on),
              ),
      ),
      if (_refused || (s.enabled && !s.allowed))
        const WarningBox(
          child: Text(
            'Telefon blokuje powiadomienia tej aplikacji. '
            'Włącz je w ustawieniach telefonu.',
          ),
        ),
      if (s.enabled) ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Pokazuj nazwy leków'),
          subtitle: const Text('Mogą być widoczne na zablokowanym ekranie.'),
          value: s.showNames,
          onChanged: busy
              ? null
              : (on) => _change(() => widget.reminders.setShowNames(on)),
        ),
        if (!s.exact) ...[
          const WarningBox(
            child: Text(
              'Telefon może opóźniać przypomnienia. '
              'Zezwól na alarmy, żeby przychodziły o czasie.',
            ),
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () => _change(widget.reminders.requestExact),
            child: const Text('Zezwól na dokładną godzinę'),
          ),
        ],
      ],
      if (error != null) ErrorText(error!),
    ],
  );
}
