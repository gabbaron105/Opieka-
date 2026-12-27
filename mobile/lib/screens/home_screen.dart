import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../backend.dart';
import '../medication.dart';
import '../recipient.dart';
import '../reminders.dart';
import '../widgets.dart';
import 'medication_screen.dart';
import 'medications_screen.dart';
import 'recipient_form_screen.dart';
import 'reminders_screen.dart';

typedef _Overview = ({
  Recipient recipient,
  List<Dose> doses,
  List<Medication> medications,
});

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.backend, this.reminders});

  final Backend backend;
  final Reminders? reminders;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with LoadState<HomeScreen, List<_Overview>>, ActionState {
  StreamSubscription<void>? _marked;

  @override
  void initState() {
    super.initState();
    _marked = widget.reminders?.marked.listen((_) => load());
  }

  @override
  void dispose() {
    _marked?.cancel();
    super.dispose();
  }

  @override
  Future<List<_Overview>> fetch() async {
    // Presses saved without internet go first, so today's doses include them.
    try {
      await widget.reminders?.sendPending();
    } catch (_) {
      // Still no internet; loading below reports it.
    }
    unawaited(widget.reminders?.refresh());
    final recipients = await widget.backend.listRecipients();
    return Future.wait([
      for (final r in recipients)
        () async {
          final (doses, medications) = await (
            widget.backend.todaysDoses(r.id!),
            widget.backend.listMedications(r.id!),
          ).wait;
          return (recipient: r, doses: doses, medications: medications);
        }(),
    ]);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    await load();
  }

  void _mark(Dose dose, String? status) => run(() async {
    await widget.backend.markDose(dose, status);
    await load();
  });

  @override
  Widget build(BuildContext context) => buildPage(
    title: 'Dzisiaj',
    actions: [
      TextButton(
        onPressed: () => run(widget.backend.signOut),
        child: const Text('Wyloguj się'),
      ),
    ],
    content: (overviews) => [
      if (error != null) ErrorText(error!),
      if (overviews.isEmpty)
        const Padding(
          padding: EdgeInsets.only(bottom: 16),
          child: Text(
            'Dodaj mamę, tatę lub inną bliską osobę. '
            'Wystarczy imię, resztę uzupełnisz później.',
          ),
        ),
      for (final o in overviews) _card(o),
      if (widget.reminders != null && overviews.isNotEmpty) ...[
        OutlinedButton.icon(
          onPressed: () => _open(RemindersScreen(reminders: widget.reminders!)),
          icon: const Icon(Icons.notifications_outlined),
          label: const Text('Przypomnienia o lekach'),
        ),
        const SizedBox(height: 12),
      ],
      OutlinedButton(
        onPressed: () => _open(RecipientFormScreen(backend: widget.backend)),
        child: const Text('Dodaj osobę'),
      ),
    ],
  );

  Widget _card(_Overview o) {
    final titles = Theme.of(context).textTheme;
    final ending = o.medications.where((m) => m.stock.isEnding);
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(o.recipient.fullName, style: titles.titleLarge),
            if (ending.isNotEmpty)
              WarningBox(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Kończy się',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    for (final m in ending)
                      InkWell(
                        onTap: () => _open(
                          MedicationScreen(
                            backend: widget.backend,
                            recipientId: o.recipient.id!,
                            medicationId: m.id,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text('${m.name}: ${m.stock.message}'),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Text('Leki na dziś', style: titles.titleMedium),
            if (o.doses.isEmpty)
              const Text('Dziś nie ma już zaplanowanych leków.'),
            for (final d in o.doses) _dose(d),
            if (o.recipient.allergies != null) ...[
              const SizedBox(height: 12),
              Text('Alergie: ${o.recipient.allergies}'),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => _open(
                MedicationsScreen(
                  backend: widget.backend,
                  recipient: o.recipient,
                ),
              ),
              child: const Text('Leki'),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () => _open(
                RecipientFormScreen(
                  backend: widget.backend,
                  recipient: o.recipient,
                ),
              ),
              child: const Text('Profil'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dose(Dose d) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Divider(),
      Text(
        '${d.localTime}  ${d.medicationName}, '
        '${formatQuantity(d.quantity)} ${d.unit}',
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: d.status == null
            ? [
                TextButton.icon(
                  onPressed: busy || !d.canMarkTaken
                      ? null
                      : () => _mark(d, 'taken'),
                  icon: const Icon(Icons.check),
                  label: const Text('Wzięty'),
                ),
                TextButton(
                  onPressed: busy ? null : () => _mark(d, 'skipped'),
                  child: const Text('Pominięty'),
                ),
              ]
            : [
                Text(d.status == 'taken' ? '✓ Wzięty' : 'Pominięty'),
                TextButton(
                  onPressed: busy ? null : () => _mark(d, null),
                  child: const Text('Cofnij'),
                ),
              ],
      ),
    ],
  );
}
