import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/i18n.dart';

/// Pestaña Cuenta. (Bloque A4: entrar, puntos, premios, direcciones y cupones.) Por ahora, el idioma.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final lang = ref.watch(langProvider);
    return SafeArea(
      child: ListView(padding: const EdgeInsets.all(18), children: [
        Text(context.tr('Cuenta', 'Account'), style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text(
          context.tr('Pronto podrás entrar con tu teléfono o email para ver tus puntos y repetir pedidos.',
              'Soon you will be able to sign in to see your points and reorder.'),
          style: TextStyle(color: t.muted),
        ),
        const SizedBox(height: 20),
        Text(context.tr('Idioma', 'Language'), style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [ButtonSegment(value: 'es', label: Text('Español')), ButtonSegment(value: 'en', label: Text('English'))],
          selected: {lang},
          onSelectionChanged: (s) => ref.read(langProvider.notifier).set(s.first),
        ),
      ]),
    );
  }
}
