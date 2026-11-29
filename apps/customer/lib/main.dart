import 'dart:ui' show PointerDeviceKind;

import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/i18n.dart';
import 'data/providers.dart';
import 'screens/shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: CustomerApp()));
}

class CustomerApp extends ConsumerWidget {
  const CustomerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Marca del restaurante (Ajustes): nombre, logo, colores, fondo y tipografía.
    final config = ref.watch(configProvider).value;
    final lang = ref.watch(langProvider);
    return MaterialApp(
      title: config?.name ?? 'Pedidos',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const _AppScrollBehavior(),
      theme: buildBrandTheme(BrandConfig.fromJson(config?.raw)),
      builder: (context, child) => LangScope(lang: lang, child: child ?? const SizedBox.shrink()),
      home: const AppShell(),
    );
  }
}

/// Las listas de lado (promociones, categorías, sugerencias) también se arrastran con el mouse
/// (al probar en Chrome) y no solo con el dedo.
class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };
}
