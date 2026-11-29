import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';

import '../core/i18n.dart';

/// Pestaña Pedidos. (Bloque A3: pedido en curso con mapa y avisos; A4: historial con Repetir.)
class OrdersScreen extends StatelessWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.receipt_long_rounded, size: 48, color: t.faint),
            const SizedBox(height: 12),
            Text(
              context.tr('Aquí verás tu pedido en camino y tus pedidos anteriores.', 'Your current and past orders will show up here.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: t.muted),
            ),
          ]),
        ),
      ),
    );
  }
}
