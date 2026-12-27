import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../backend.dart';
import '../date_input_formatter.dart';
import '../medication.dart';
import '../recipient.dart';
import '../widgets.dart';

class _EntryDraft {
  _EntryDraft({required this.time, String quantity = '1', List<int>? days})
    : quantity = TextEditingController(text: quantity),
      days = {...days ?? allDays};

  String time;
  final TextEditingController quantity;
  final Set<int> days;
}

class MedicationFormScreen extends StatefulWidget {
  const MedicationFormScreen({
    super.key,
    required this.backend,
    required this.recipientId,
    this.medication,
  });

  final Backend backend;
  final String recipientId;

  /// Null when adding a new one.
  final Medication? medication;

  @override
  State<MedicationFormScreen> createState() => _MedicationFormScreenState();
}

class _MedicationFormScreenState extends State<MedicationFormScreen>
    with ActionState {
  final _form = GlobalKey<FormState>();
  late final Medication? _before = widget.medication;
  late final String _id = _before?.id ?? const Uuid().v4();
  late final _name = TextEditingController(text: _before?.name);
  late final _strength = TextEditingController(text: _before?.strength);
  late final _instructions = TextEditingController(text: _before?.instructions);
  late final _warningDays = TextEditingController(
    text: '${_before?.warningDays ?? 7}',
  );
  late final _endDate = TextEditingController(
    text: _before?.endDate == null ? null : formatDate(_before!.endDate!),
  );
  final _initial = TextEditingController();
  late String _unit = _before?.unit ?? units.first;
  late bool _asNeeded = _before?.isAsNeeded ?? false;
  bool _fromTomorrow = true;
  late final List<_EntryDraft> _entries = _before == null
      ? [_EntryDraft(time: '08:00')]
      : [
          for (final e in _before.entries)
            _EntryDraft(
              time: e.time,
              quantity: formatQuantity(e.quantity),
              days: e.days,
            ),
        ];

  @override
  void dispose() {
    for (final c in [
      _name,
      _strength,
      _instructions,
      _warningDays,
      _endDate,
      _initial,
      for (final e in _entries) e.quantity,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  static String? _optional(TextEditingController c) {
    final text = c.text.trim();
    return text.isEmpty ? null : text;
  }

  String? _scheduleProblem() {
    if (_asNeeded) return null;
    if (_entries.isEmpty) return 'Dodaj przynajmniej jedną godzinę.';
    if (_entries.any((e) => e.days.isEmpty)) {
      return 'Wybierz dni dla każdej dawki.';
    }
    final slots = [
      for (final e in _entries)
        for (final d in e.days) '$d ${e.time}',
    ];
    if (slots.toSet().length != slots.length) {
      return 'Ta sama godzina jest wpisana dwa razy.';
    }
    return null;
  }

  void _save() {
    final valid = _form.currentState!.validate();
    final problem = _scheduleProblem();
    if (!valid || problem != null) {
      setState(() => error = problem ?? 'Popraw zaznaczone pola.');
      return;
    }
    final entries = [
      if (!_asNeeded)
        for (final e in _entries)
          ScheduleEntry(
            time: e.time,
            quantity: parseQuantity(e.quantity.text)!,
            days: e.days.toList()..sort(),
          ),
    ];
    final medication = Medication(
      id: _id,
      name: _name.text.trim(),
      strength: _optional(_strength),
      unit: _unit,
      instructions: _optional(_instructions),
      endDate: parseFutureDate(_endDate.text),
      warningDays: int.parse(_warningDays.text.trim()),
      isAsNeeded: _asNeeded,
      entries: entries,
    );
    final before = _before;
    run(() async {
      if (before == null) {
        await widget.backend.createMedication(
          widget.recipientId,
          medication,
          parseQuantity(_initial.text),
        );
      } else {
        // Unchanged hours are not sent, so the schedule history stays clean.
        String key(List<ScheduleEntry> list) => jsonEncode([
          for (final e in list)
            [e.time, formatQuantity(e.quantity), e.days.join()],
        ]);
        await widget.backend.updateMedication(
          medication,
          _asNeeded || key(entries) == key(before.entries) ? null : entries,
          fromTomorrow: _fromTomorrow,
        );
      }
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _pickTime(_EntryDraft entry) async {
    final parts = entry.time.split(':').map(int.parse).toList();
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: parts[0], minute: parts[1]),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    String pad(int n) => n.toString().padLeft(2, '0');
    setState(() => entry.time = '${pad(picked.hour)}:${pad(picked.minute)}');
  }

  @override
  Widget build(BuildContext context) {
    const decimal = TextInputType.numberWithOptions(decimal: true);
    return Form(
      key: _form,
      child: FormPage(
        title: _before == null ? 'Dodaj lek' : 'Zmień lek',
        children: [
          AppField(
            controller: _name,
            label: 'Nazwa leku',
            validator: (v) => v.isEmpty
                ? 'Wpisz nazwę leku.'
                : v.length > 160
                ? 'Ta nazwa jest za długa.'
                : null,
          ),
          AppField(controller: _strength, label: 'Moc', hint: 'np. 5 mg'),
          const Text('Jednostka'),
          Wrap(
            spacing: 8,
            children: [
              for (final u in {...units, _unit})
                ChoiceChip(
                  label: Text(u),
                  selected: _unit == u,
                  onSelected: (_) => setState(() => _unit = u),
                ),
            ],
          ),
          if (_before == null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Lek doraźny, tylko w razie potrzeby'),
              value: _asNeeded,
              onChanged: (v) => setState(() => _asNeeded = v),
            ),
          if (!_asNeeded) ...[
            Text('Kiedy i ile', style: Theme.of(context).textTheme.titleMedium),
            for (final e in _entries) _entryCard(e),
            OutlinedButton(
              onPressed: () =>
                  setState(() => _entries.add(_EntryDraft(time: '20:00'))),
              child: const Text('Dodaj kolejną godzinę'),
            ),
            if (_before != null) ...[
              const Text('Nowe godziny i dawki obowiązują:'),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('od jutra'),
                    selected: _fromTomorrow,
                    onSelected: (_) => setState(() => _fromTomorrow = true),
                  ),
                  ChoiceChip(
                    label: const Text('od teraz'),
                    selected: !_fromTomorrow,
                    onSelected: (_) => setState(() => _fromTomorrow = false),
                  ),
                ],
              ),
            ],
          ],
          if (_before == null)
            AppField(
              controller: _initial,
              label: 'Ile masz teraz? ($_unit)',
              help: 'Możesz wpisać później.',
              keyboardType: decimal,
              validator: (v) => v.isEmpty || parseQuantity(v) != null
                  ? null
                  : 'Wpisz liczbę, np. 30.',
            ),
          if (!_asNeeded) ...[
            AppField(
              controller: _warningDays,
              label: 'Ile dni wcześniej ostrzegać?',
              keyboardType: TextInputType.number,
              validator: (v) {
                final n = int.tryParse(v);
                return n == null || n < 0 || n > 90
                    ? 'Wpisz od 0 do 90 dni.'
                    : null;
              },
            ),
            AppField(
              controller: _endDate,
              label: 'Przyjmować do',
              hint: 'dd.mm.rrrr',
              help: 'Zostaw puste, jeśli na stałe.',
              keyboardType: TextInputType.number,
              inputFormatters: [PolishDateInputFormatter()],
              validator: (v) => v.isEmpty || parseFutureDate(v) != null
                  ? null
                  : 'Wpisz datę w formacie dd.mm.rrrr.',
            ),
          ],
          AppField(
            controller: _instructions,
            label: 'Wskazówki',
            hint: 'np. po jedzeniu',
            lines: 2,
          ),
          if (error != null) ErrorText(error!),
          FilledButton(
            onPressed: busy ? null : _save,
            child: Text(busy ? 'Zapisuję…' : 'Zapisz'),
          ),
        ],
      ),
    );
  }

  Widget _entryCard(_EntryDraft e) => Card(
    key: ObjectKey(e),
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          OutlinedButton.icon(
            onPressed: () => _pickTime(e),
            icon: const Icon(Icons.schedule),
            label: Text('Godzina: ${e.time}'),
          ),
          AppField(
            controller: e.quantity,
            label: 'Ilość ($_unit)',
            help: 'Połówka to 0,5.',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: (v) => (parseQuantity(v) ?? 0) > 0
                ? null
                : 'Wpisz ilość, np. 1 albo 0,5.',
          ),
          Wrap(
            spacing: 6,
            children: [
              for (final d in allDays)
                FilterChip(
                  label: Text(dayNames[d - 1]),
                  selected: e.days.contains(d),
                  onSelected: (on) =>
                      setState(() => on ? e.days.add(d) : e.days.remove(d)),
                ),
            ],
          ),
          if (_entries.length > 1)
            TextButton(
              onPressed: () => setState(() => _entries.remove(e)),
              child: const Text('Usuń tę dawkę'),
            ),
        ],
      ),
    ),
  );
}
