import 'package:material_ui/material_ui.dart';

import '../backend.dart';
import '../errors.dart';
import '../recipient.dart';
import '../widgets.dart';
import 'recipient_form_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.backend});

  final Backend backend;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Recipient>? _recipients;
  String? _error;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Coming back to the app shows changes made on the web.
    _lifecycle = AppLifecycleListener(onResume: _load);
    _load();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await widget.backend.listRecipients();
      if (!mounted) return;
      setState(() {
        _recipients = list;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  Future<void> _edit(Recipient? recipient) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RecipientFormScreen(
          backend: widget.backend,
          recipient: recipient,
        ),
      ),
    );
    await _load();
  }

  Future<void> _signOut() async {
    try {
      await widget.backend.signOut();
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final recipients = _recipients;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Opieka'),
        actions: [
          TextButton(onPressed: _signOut, child: const Text('Wyloguj się')),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    'Kim się opiekujesz?',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  if (_error != null) ...[
                    ErrorText(_error!),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _load,
                      child: const Text('Spróbuj ponownie'),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (recipients == null && _error == null)
                    const Text('Wczytuję…'),
                  if (recipients != null && recipients.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 16),
                      child: Text(
                        'Dodaj mamę, tatę lub inną bliską osobę. '
                        'Wystarczy imię, resztę uzupełnisz później.',
                      ),
                    ),
                  for (final r in recipients ?? const <Recipient>[])
                    _RecipientCard(recipient: r, onEdit: () => _edit(r)),
                  if (recipients != null)
                    FilledButton(
                      onPressed: () => _edit(null),
                      child: const Text('Dodaj osobę'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RecipientCard extends StatelessWidget {
  const _RecipientCard({required this.recipient, required this.onEdit});

  final Recipient recipient;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final r = recipient;
    final contact = [
      r.emergencyContactName,
      r.emergencyContactPhone,
    ].nonNulls.join(' ');
    final details = {
      'Data urodzenia': r.birthDate == null ? null : formatDate(r.birthDate!),
      'Alergie': r.allergies,
      'Notatki': r.notes,
      'Kontakt alarmowy': contact.isEmpty ? null : contact,
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(r.fullName, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            for (final MapEntry(:key, :value) in details.entries)
              if (value != null) ...[
                Text(key, style: Theme.of(context).textTheme.labelLarge),
                Text(value),
                const SizedBox(height: 10),
              ],
            OutlinedButton(onPressed: onEdit, child: const Text('Edytuj')),
          ],
        ),
      ),
    );
  }
}
