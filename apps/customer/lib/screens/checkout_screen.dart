import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';

import '../core/i18n.dart';

/// Pago del pedido. (Bloque A2: datos, entrega, propina y pago con Apple Pay / Google Pay / tarjeta.)
Future<void> openCheckout(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CheckoutScreen()));

class CheckoutScreen extends StatelessWidget {
  const CheckoutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Pagar', 'Checkout'))),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            context.tr('El pago se agrega en el siguiente bloque de la app.', 'Checkout comes in the next build of the app.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: t.muted),
          ),
        ),
      ),
    );
  }
}
