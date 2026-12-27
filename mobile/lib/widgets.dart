import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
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
    this.inputFormatters,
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
  final List<TextInputFormatter>? inputFormatters;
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
    inputFormatters: inputFormatters,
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

/// Colors follow Google's branding rules for the light button.
class GoogleButton extends StatelessWidget {
  const GoogleButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      backgroundColor: Colors.white,
      foregroundColor: const Color(0xFF1F1F1F),
      side: const BorderSide(color: Color(0xFF747775)),
    ),
    icon: SvgPicture.asset(
      'assets/google.svg',
      width: 22,
      height: 22,
      excludeFromSemantics: true,
    ),
    label: const Text('Zaloguj się przez Google'),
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

/// Highlighted information about a supply that is ending.
class WarningBox extends StatelessWidget {
  const WarningBox({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.symmetric(vertical: 8),
    padding: const EdgeInsets.all(12),
    decoration: const BoxDecoration(
      color: Color(0xFFFFF1D6),
      border: Border(left: BorderSide(color: Color(0xFFB86E00), width: 6)),
    ),
    child: DefaultTextStyle.merge(
      style: const TextStyle(color: Color(0xFF5C3A00)),
      child: child,
    ),
  );
}

/// Shows loading, an error with a retry button, or the loaded content.
/// Loads again when the app comes back to the foreground.
mixin LoadState<W extends StatefulWidget, T> on State<W> {
  T? data;
  String? loadError;
  int _run = 0;
  late final AppLifecycleListener _lifecycle;

  Future<T> fetch();

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: load);
    load();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final run = ++_run;
    try {
      final next = await fetch();
      // A newer request is already on its way.
      if (!mounted || run != _run) return;
      setState(() {
        data = next;
        loadError = null;
      });
    } catch (e) {
      if (mounted && run == _run) setState(() => loadError = errorMessage(e));
    }
  }

  Widget buildPage({
    required String title,
    required List<Widget> Function(T data) content,
    List<Widget>? actions,
  }) {
    final current = data;
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: actions),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: RefreshIndicator(
              onRefresh: load,
              child: SingleChildScrollView(
                // Pull to refresh has to work on short pages too.
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (loadError != null) ...[
                      ErrorText(loadError!),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: load,
                        child: const Text('Spróbuj ponownie'),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (current == null && loadError == null)
                      const Text('Wczytuję…'),
                    if (current != null) ...content(current),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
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
