import 'package:material_ui/material_ui.dart';

import '../backend.dart';
import '../date_input_formatter.dart';
import '../recipient.dart';
import '../widgets.dart';

class RecipientFormScreen extends StatefulWidget {
  const RecipientFormScreen({super.key, required this.backend, this.recipient});

  final Backend backend;

  /// Null when adding a new person.
  final Recipient? recipient;

  @override
  State<RecipientFormScreen> createState() => _RecipientFormScreenState();
}

class _RecipientFormScreenState extends State<RecipientFormScreen>
    with ActionState {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.recipient?.fullName);
  late final _birthDate = TextEditingController(
    text: widget.recipient?.birthDate == null
        ? null
        : formatDate(widget.recipient!.birthDate!),
  );
  late final _allergies = TextEditingController(
    text: widget.recipient?.allergies,
  );
  late final _notes = TextEditingController(text: widget.recipient?.notes);
  late final _contactName = TextEditingController(
    text: widget.recipient?.emergencyContactName,
  );
  late final _contactPhone = TextEditingController(
    text: widget.recipient?.emergencyContactPhone,
  );

  @override
  void dispose() {
    for (final c in [
      _name,
      _birthDate,
      _allergies,
      _notes,
      _contactName,
      _contactPhone,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  static String? _optional(TextEditingController c) {
    final text = c.text.trim();
    return text.isEmpty ? null : text;
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    run(() async {
      await widget.backend.saveRecipient(
        Recipient(
          id: widget.recipient?.id,
          fullName: _name.text.trim(),
          birthDate: parsePolishDate(_birthDate.text),
          allergies: _optional(_allergies),
          notes: _optional(_notes),
          emergencyContactName: _optional(_contactName),
          emergencyContactPhone: _optional(_contactPhone),
        ),
      );
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _delete() async {
    final recipient = widget.recipient!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Usunąć profil „${recipient.fullName}”?'),
        content: const Text(
          'Znikną też wszystkie dane tej osoby. Tego nie da się cofnąć.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Nie usuwaj'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Tak, usuń na zawsze'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await run(() async {
      await widget.backend.deleteRecipient(recipient.id!);
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: FormPage(
      title: widget.recipient == null ? 'Dodaj osobę' : 'Edytuj profil',
      children: [
        AppField(
          controller: _name,
          label: 'Imię lub jak ją/jego nazywasz',
          hint: 'np. Mama',
          validator: (v) => v.isEmpty
              ? 'Wpisz imię.'
              : v.length > 120
              ? 'To imię jest za długie.'
              : null,
        ),
        AppField(
          controller: _birthDate,
          label: 'Data urodzenia',
          hint: 'dd.mm.rrrr',
          help: 'Wpisz same cyfry, kropki dodadzą się same.',
          keyboardType: TextInputType.number,
          inputFormatters: [PolishDateInputFormatter()],
          validator: (v) => v.isEmpty || parsePolishDate(v) != null
              ? null
              : 'Wpisz datę w formacie dd.mm.rrrr.',
        ),
        AppField(
          controller: _allergies,
          label: 'Alergie',
          hint: 'np. penicylina',
          lines: 2,
        ),
        AppField(controller: _notes, label: 'Notatki', lines: 3),
        AppField(controller: _contactName, label: 'Kontakt alarmowy: imię'),
        AppField(
          controller: _contactPhone,
          label: 'Kontakt alarmowy: telefon',
          keyboardType: TextInputType.phone,
        ),
        if (error != null) ErrorText(error!),
        FilledButton(
          onPressed: busy ? null : _save,
          child: Text(busy ? 'Zapisuję…' : 'Zapisz'),
        ),
        if (widget.recipient != null)
          TextButton(
            onPressed: busy ? null : _delete,
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Usuń tę osobę'),
          ),
      ],
    ),
  );
}
