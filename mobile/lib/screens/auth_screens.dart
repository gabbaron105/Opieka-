import 'package:material_ui/material_ui.dart';

import '../backend.dart';
import '../widgets.dart';

void _open(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

/// The first route switches between login and home by itself.
void _backToStart(BuildContext context) =>
    Navigator.of(context).popUntil((route) => route.isFirst);

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.backend});

  final Backend backend;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with ActionState {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    final email = _email.text.trim();
    run(() async {
      final confirmed = await widget.backend.signIn(email, _password.text);
      if (!confirmed && mounted) {
        _open(
          context,
          ConfirmEmailScreen(backend: widget.backend, email: email),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: FormPage(
      title: 'Zaloguj się',
      children: [
        EmailField(controller: _email),
        AppField(
          controller: _password,
          label: 'Hasło',
          obscure: true,
          autofillHints: const [AutofillHints.password],
          validator: (_) => _password.text.isEmpty ? 'Wpisz hasło.' : null,
        ),
        if (error != null) ErrorText(error!),
        FilledButton(
          onPressed: busy ? null : _submit,
          child: Text(busy ? 'Loguję…' : 'Zaloguj się'),
        ),
        const Text('lub', textAlign: TextAlign.center),
        GoogleButton(
          onPressed: busy ? null : () => run(widget.backend.signInWithGoogle),
        ),
        OutlinedButton(
          onPressed: () =>
              _open(context, SignUpScreen(backend: widget.backend)),
          child: const Text('Załóż konto'),
        ),
        TextButton(
          onPressed: () =>
              _open(context, ResetPasswordScreen(backend: widget.backend)),
          child: const Text('Nie pamiętam hasła'),
        ),
      ],
    ),
  );
}

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key, required this.backend});

  final Backend backend;

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> with ActionState {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    final email = _email.text.trim();
    run(() async {
      await widget.backend.signUp(_name.text.trim(), email, _password.text);
      if (mounted) {
        _open(
          context,
          ConfirmEmailScreen(backend: widget.backend, email: email),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: FormPage(
      title: 'Załóż konto',
      children: [
        AppField(
          controller: _name,
          label: 'Twoje imię',
          autofillHints: const [AutofillHints.givenName],
          validator: (v) => v.isEmpty ? 'Wpisz imię.' : null,
        ),
        EmailField(controller: _email),
        NewPasswordField(controller: _password),
        if (error != null) ErrorText(error!),
        FilledButton(
          onPressed: busy ? null : _submit,
          child: Text(busy ? 'Zakładam konto…' : 'Załóż konto'),
        ),
      ],
    ),
  );
}

class ConfirmEmailScreen extends StatefulWidget {
  const ConfirmEmailScreen({
    super.key,
    required this.backend,
    required this.email,
  });

  final Backend backend;
  final String email;

  @override
  State<ConfirmEmailScreen> createState() => _ConfirmEmailScreenState();
}

class _ConfirmEmailScreenState extends State<ConfirmEmailScreen>
    with ActionState {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();
  bool _resent = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    run(() async {
      await widget.backend.confirmEmail(widget.email, _code.text);
      if (mounted) _backToStart(context);
    });
  }

  void _resend() => run(() async {
    _resent = false;
    await widget.backend.resendConfirmation(widget.email);
    _resent = true;
  });

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: FormPage(
      title: 'Sprawdź pocztę',
      children: [
        Text('Wysłaliśmy kod na adres ${widget.email}.'),
        CodeField(controller: _code),
        if (error != null) ErrorText(error!),
        FilledButton(
          onPressed: busy ? null : _submit,
          child: const Text('Potwierdź'),
        ),
        OutlinedButton(
          onPressed: busy ? null : _resend,
          child: const Text('Wyślij kod ponownie'),
        ),
        if (_resent) const Text('Wysłaliśmy nowy kod.'),
        const Text('Kod nie przychodzi? Możliwe, że masz już konto.'),
        TextButton(
          onPressed: () => _backToStart(context),
          child: const Text('Wróć do logowania'),
        ),
      ],
    ),
  );
}

enum _ResetStep { email, code, password }

class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key, required this.backend});

  final Backend backend;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen>
    with ActionState {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  _ResetStep _step = _ResetStep.email;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    final email = _email.text.trim();
    run(() async {
      switch (_step) {
        case _ResetStep.email:
          await widget.backend.requestPasswordReset(email);
          _step = _ResetStep.code;
        case _ResetStep.code:
          await widget.backend.verifyPasswordReset(email, _code.text);
          _step = _ResetStep.password;
        case _ResetStep.password:
          await widget.backend.updatePassword(_password.text);
          if (mounted) _backToStart(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: FormPage(
      title: 'Ustaw nowe hasło',
      children: [
        ...switch (_step) {
          _ResetStep.email => [EmailField(controller: _email)],
          _ResetStep.code => [
            Text(
              'Jeśli konto ${_email.text.trim()} istnieje, wysłaliśmy na nie kod.',
            ),
            CodeField(controller: _code),
          ],
          _ResetStep.password => [
            NewPasswordField(controller: _password, label: 'Nowe hasło'),
          ],
        },
        if (error != null) ErrorText(error!),
        FilledButton(
          onPressed: busy ? null : _submit,
          child: Text(switch (_step) {
            _ResetStep.email => 'Wyślij kod',
            _ResetStep.code => 'Dalej',
            _ResetStep.password => 'Zapisz hasło',
          }),
        ),
      ],
    ),
  );
}
