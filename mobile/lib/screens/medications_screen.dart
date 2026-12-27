import 'package:material_ui/material_ui.dart';

import '../backend.dart';
import '../medication.dart';
import '../recipient.dart';
import '../widgets.dart';
import 'medication_form_screen.dart';
import 'medication_screen.dart';

class MedicationsScreen extends StatefulWidget {
  const MedicationsScreen({
    super.key,
    required this.backend,
    required this.recipient,
  });

  final Backend backend;
  final Recipient recipient;

  @override
  State<MedicationsScreen> createState() => _MedicationsScreenState();
}

class _MedicationsScreenState extends State<MedicationsScreen>
    with LoadState<MedicationsScreen, List<Medication>> {
  @override
  Future<List<Medication>> fetch() =>
      widget.backend.listMedications(widget.recipient.id!);

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    await load();
  }

  @override
  Widget build(BuildContext context) => buildPage(
    title: 'Leki: ${widget.recipient.fullName}',
    content: (all) {
      final active = all.where((m) => m.isActive);
      final stopped = all.where((m) => !m.isActive);
      final titles = Theme.of(context).textTheme;
      return [
        if (active.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: Text('Nie ma tu jeszcze leków.'),
          ),
        for (final m in active)
          Card(
            margin: const EdgeInsets.only(bottom: 16),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(m.fullName, style: titles.titleLarge),
                  SupplyInfo(medication: m),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () => _open(
                      MedicationScreen(
                        backend: widget.backend,
                        recipientId: widget.recipient.id!,
                        medicationId: m.id,
                      ),
                    ),
                    child: const Text('Zapas i szczegóły'),
                  ),
                ],
              ),
            ),
          ),
        FilledButton(
          onPressed: () => _open(
            MedicationFormScreen(
              backend: widget.backend,
              recipientId: widget.recipient.id!,
            ),
          ),
          child: const Text('Dodaj lek'),
        ),
        if (stopped.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text('Zakończone', style: titles.titleMedium),
          for (final m in stopped) Text(m.fullName),
        ],
      ];
    },
  );
}

class SupplyInfo extends StatelessWidget {
  const SupplyInfo({super.key, required this.medication});

  final Medication medication;

  @override
  Widget build(BuildContext context) {
    final m = medication;
    final message = m.stock.message;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (m.isAsNeeded) const Text('Doraźnie, w razie potrzeby'),
        for (final e in m.entries) Text(e.describe(m.unit)),
        if (m.stock.quantity != null)
          Text(
            'Zapas: ${formatQuantity(m.stock.quantity!)} ${m.unit}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        if (message != null)
          m.stock.isEnding ? WarningBox(child: Text(message)) : Text(message),
      ],
    );
  }
}
