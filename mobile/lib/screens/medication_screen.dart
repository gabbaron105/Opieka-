import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../backend.dart';
import '../medication.dart';
import '../recipient.dart';
import '../widgets.dart';
import 'medication_form_screen.dart';
import 'medications_screen.dart';

class MedicationScreen extends StatefulWidget {
  const MedicationScreen({
    super.key,
    required this.backend,
    required this.recipientId,
    required this.medicationId,
  });

  final Backend backend;
  final String recipientId;
  final String medicationId;

  @override
  State<MedicationScreen> createState() => _MedicationScreenState();
}

class _MedicationScreenState extends State<MedicationScreen>
    with LoadState<MedicationScreen, List<Medication>>, ActionState {
  @override
  Future<List<Medication>> fetch() async {
    final all = await widget.backend.listMedications(widget.recipientId);
    return all.where((m) => m.id == widget.medicationId).toList();
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    await load();
  }

  void _quantity(Medication m, QuantityKind kind) => run(() async {
    final dose = kind == QuantityKind.count
        ? await widget.backend.doseToConfirm(m.id)
        : null;
    if (!mounted) return;
    await _open(
      QuantityScreen(
        backend: widget.backend,
        medication: m,
        kind: kind,
        dose: dose,
      ),
    );
  });

  Future<void> _stop(Medication m) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Zakończyć przyjmowanie „${m.name}”?'),
        content: const Text('Lek zniknie z planu dnia, a historia zostanie.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Nie'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Tak, zakończ'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await run(() async {
      await widget.backend.stopMedication(m.id);
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) => buildPage(
    title: data?.firstOrNull?.fullName ?? 'Lek',
    content: (found) {
      if (found.isEmpty) return const [Text('Nie znaleziono tego leku.')];
      final m = found.first;
      const gap = SizedBox(height: 12);
      return [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SupplyInfo(medication: m),
                if (m.instructions != null) Text(m.instructions!),
                if (m.endDate != null)
                  Text('Przyjmować do: ${formatDate(m.endDate!)}'),
              ],
            ),
          ),
        ),
        if (error != null) ErrorText(error!),
        if (m.isActive) ...[
          if (m.isAsNeeded) ...[
            gap,
            FilledButton(
              onPressed: busy ? null : () => _quantity(m, QuantityKind.intake),
              child: const Text('Zapisz wziętą dawkę'),
            ),
          ],
          gap,
          FilledButton(
            onPressed: busy ? null : () => _quantity(m, QuantityKind.purchase),
            child: const Text('Dodaj kupione opakowanie'),
          ),
          gap,
          OutlinedButton(
            onPressed: busy ? null : () => _quantity(m, QuantityKind.count),
            child: const Text('Przelicz zapas'),
          ),
          gap,
          OutlinedButton(
            onPressed: busy
                ? null
                : () => _open(
                    MedicationFormScreen(
                      backend: widget.backend,
                      recipientId: widget.recipientId,
                      medication: m,
                    ),
                  ),
            child: const Text('Zmień lek lub godziny'),
          ),
          gap,
          TextButton(
            onPressed: busy ? null : () => _stop(m),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Zakończ przyjmowanie'),
          ),
        ],
      ];
    },
  );
}

enum QuantityKind {
  purchase('Kupione opakowanie', 'Ile dokupiono?'),
  count('Przelicz zapas', 'Ile jest teraz w opakowaniu?'),
  intake('Wzięta dawka', 'Ile wzięto?');

  const QuantityKind(this.title, this.question);

  final String title;
  final String question;
}

class QuantityScreen extends StatefulWidget {
  const QuantityScreen({
    super.key,
    required this.backend,
    required this.medication,
    required this.kind,
    this.dose,
  });

  final Backend backend;
  final Medication medication;
  final QuantityKind kind;
  final DoseToConfirm? dose;

  @override
  State<QuantityScreen> createState() => _QuantityScreenState();
}

class _QuantityScreenState extends State<QuantityScreen> with ActionState {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController();

  // One id per opened screen: pressing again after a lost connection saves once.
  final _operationId = const Uuid().v4();
  bool? _taken;

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    if (widget.dose != null && _taken == null) {
      setState(() => error = 'Zaznacz, czy dawka została już wzięta.');
      return;
    }
    final id = widget.medication.id;
    final quantity = parseQuantity(_quantity.text)!;
    run(() async {
      switch (widget.kind) {
        case QuantityKind.purchase:
          await widget.backend.recordPurchase(id, quantity, _operationId);
        case QuantityKind.intake:
          await widget.backend.recordAsNeeded(id, quantity, _operationId);
        case QuantityKind.count:
          await widget.backend.recordCount(
            id,
            quantity,
            _operationId,
            dose: widget.dose,
            doseTaken: _taken,
          );
      }
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: FormPage(
      title: widget.kind.title,
      children: [
        Text(widget.medication.fullName),
        AppField(
          controller: _quantity,
          label: '${widget.kind.question} (${widget.medication.unit})',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) {
            final n = parseQuantity(v);
            final zeroAllowed = widget.kind == QuantityKind.count;
            return n == null || (n == 0 && !zeroAllowed)
                ? 'Wpisz liczbę, np. 30 albo 0,5.'
                : null;
          },
        ),
        if (widget.dose != null) ...[
          Text(
            'Czy dawka z godziny ${widget.dose!.localTime} została już wzięta?',
          ),
          Wrap(
            spacing: 12,
            children: [
              ChoiceChip(
                label: const Text('Tak'),
                selected: _taken == true,
                onSelected: (_) => setState(() => _taken = true),
              ),
              ChoiceChip(
                label: const Text('Nie, jest w opakowaniu'),
                selected: _taken == false,
                onSelected: (_) => setState(() => _taken = false),
              ),
            ],
          ),
        ],
        if (error != null) ErrorText(error!),
        FilledButton(
          onPressed: busy ? null : _save,
          child: Text(busy ? 'Zapisuję…' : 'Zapisz'),
        ),
      ],
    ),
  );
}
