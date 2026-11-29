import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/i18n.dart';
import '../data/account.dart';
import '../ui/widgets.dart';

Future<bool?> openLogin(BuildContext context) =>
    Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const LoginScreen(), fullscreenDialog: true));

/// Entrar sin contraseña: teléfono o email → código de 6 dígitos.
/// La respuesta nunca dice si la cuenta existe (si no existe, se crea al entrar).
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _target = TextEditingController();
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _sentTo;
  String? _devCode;

  @override
  void dispose() {
    _target.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final lang = context.lang;
    if (_target.text.trim().length < 5) {
      setState(() => _error = context.tr('Escribe tu teléfono o email', 'Enter your phone or email'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ref.read(accountProvider.notifier).requestCode(_target.text, lang);
      if (!mounted) return;
      setState(() {
        _sentTo = r['sentTo'] as String? ?? _target.text.trim();
        _devCode = r['devCode'] as String?;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    if (!RegExp(r'^\d{6}$').hasMatch(_code.text.trim())) {
      setState(() => _error = context.tr('El código tiene 6 dígitos', 'The code has 6 digits'));
      return;
    }
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(accountProvider.notifier).verify(_target.text, _code.text);
      navigator.pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final codeStep = _sentTo != null;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Entrar', 'Sign in'))),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text(codeStep ? context.tr('Escribe el código', 'Enter the code') : context.tr('Entra con tu teléfono o email', 'Sign in with your phone or email'),
            style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text(
          codeStep
              ? context.tr('Te lo enviamos a $_sentTo. Vence en 10 minutos.', 'We sent it to $_sentTo. It expires in 10 minutes.')
              : context.tr('Te enviamos un código de 6 dígitos. Sin contraseñas.', 'We will send you a 6-digit code. No passwords.'),
          style: TextStyle(color: t.muted),
        ),
        const SizedBox(height: 20),
        if (!codeStep)
          TextField(
            controller: _target,
            autofocus: true,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.telephoneNumber, AutofillHints.email],
            onSubmitted: (_) => _send(),
            decoration: InputDecoration(labelText: context.tr('Teléfono o email', 'Phone or email'), hintText: '(305) 555-0123'),
          )
        else ...[
          TextField(
            controller: _code,
            autofocus: true,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            onSubmitted: (_) => _verify(),
            style: const TextStyle(fontSize: 24, letterSpacing: 8, fontWeight: FontWeight.w800),
            decoration: InputDecoration(labelText: context.tr('Código', 'Code')),
          ),
          if (_devCode != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: NoticeBar(context.tr('Modo de prueba: el código es $_devCode', 'Test mode: the code is $_devCode'), icon: Icons.science_rounded),
            ),
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                      _sentTo = null;
                      _code.clear();
                      _devCode = null;
                    }),
            child: Text(context.tr('Usar otro teléfono o email', 'Use another phone or email')),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          NoticeBar(_error!, icon: Icons.error_outline_rounded, tone: DmTone.danger),
        ],
        const SizedBox(height: 20),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56), textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
          onPressed: _busy ? null : (codeStep ? _verify : _send),
          child: Text(_busy ? context.tr('Un momento…', 'One moment…') : (codeStep ? context.tr('Entrar', 'Sign in') : context.tr('Enviar código', 'Send code'))),
        ),
      ]),
    );
  }
}
