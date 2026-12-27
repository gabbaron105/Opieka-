import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'errors.dart';

/// Scrollable page with a readable maximum width.
class FormPage extends StatelessWidget {
  const FormPage({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: children,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class AppField extends StatelessWidget {
  const AppField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.help,
    this.validator,
    this.keyboardType,
    this.autofillHints,
    this.obscure = false,
    this.lines = 1,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? help;
  final String? Function(String)? validator;
  final TextInputType? keyboardType;
  final List<String>? autofillHints;
  final bool obscure;
  final int lines;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: help,
      helperMaxLines: 3,
      errorMaxLines: 3,
    ),
    validator: (value) => validator?.call((value ?? '').trim()),
    keyboardType: keyboardType,
    autofillHints: autofillHints,
    obscureText: obscure,
    autocorrect: !obscure && keyboardType != TextInputType.emailAddress,
    enableSuggestions: !obscure,
    minLines: lines,
    maxLines: obscure ? 1 : (lines > 1 ? 8 : 1),
  );
}

class EmailField extends StatelessWidget {
  const EmailField({super.key, required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => AppField(
    controller: controller,
    label: 'E-mail',
    keyboardType: TextInputType.emailAddress,
    autofillHints: const [AutofillHints.email],
    validator: (v) => RegExp(r'^\S+@\S+\.\S+$').hasMatch(v)
        ? null
        : 'Wpisz poprawny adres e-mail.',
  );
}

class NewPasswordField extends StatelessWidget {
  const NewPasswordField({
    super.key,
    required this.controller,
    this.label = 'Hasło',
  });

  final TextEditingController controller;
  final String label;

  @override
  Widget build(BuildContext context) => AppField(
    controller: controller,
    label: label,
    help: 'Co najmniej 8 znaków.',
    obscure: true,
    autofillHints: const [AutofillHints.newPassword],
    // Not the trimmed value: spaces are part of the password.
    validator: (_) =>
        controller.text.length >= 8 ? null : 'Użyj co najmniej 8 znaków.',
  );
}

class CodeField extends StatelessWidget {
  const CodeField({super.key, required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    decoration: const InputDecoration(
      labelText: 'Kod z e-maila',
      helperText: '6 cyfr. Sprawdź też folder ze spamem.',
    ),
    keyboardType: TextInputType.number,
    autofillHints: const [AutofillHints.oneTimeCode],
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(6),
    ],
    validator: (v) => (v ?? '').length == 6 ? null : 'Wpisz 6 cyfr.',
  );
}

class ErrorText extends StatelessWidget {
  const ErrorText(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      style: TextStyle(
        color: Theme.of(context).colorScheme.error,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// Runs one server action at a time and keeps its error message.
mixin ActionState<T extends StatefulWidget> on State<T> {
  bool busy = false;
  String? error;

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
