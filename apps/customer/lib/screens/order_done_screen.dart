import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api.dart';
import '../core/i18n.dart';
import 'shell.dart';
import 'track_screen.dart';

/// "¡Pedido confirmado!" después de pagar (o de pedir para pagar al recoger).
class OrderDoneScreen extends ConsumerWidget {
  const OrderDoneScreen({super.key, required this.order});
  final Json order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final number = order['number'];
    final paid = (order['totals'] as Json?)?['paid'] == true;
    final scheduled = order['scheduledFor'] as String?;
    final when = scheduled == null ? null : DateTime.tryParse(scheduled)?.toLocal();
    final whenText = when == null
        ? null
        : '${when.day}/${when.month} · ${when.hour % 12 == 0 ? 12 : when.hour % 12}:${when.minute.toString().padLeft(2, '0')} ${when.hour < 12 ? 'a. m.' : 'p. m.'}';

    void close(AppTab tab) {
      ref.read(tabProvider.notifier).go(tab);
      Navigator.of(context).popUntil((r) => r.isFirst);
    }

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: DmSuccessMark(size: 96, color: t.success)),
            const SizedBox(height: 20),
            Text(context.tr('¡Pedido confirmado!', 'Order confirmed!'), textAlign: TextAlign.center, style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              [
                context.tr('Pedido #$number', 'Order #$number'),
                if (whenText != null) context.tr('para el $whenText', 'for $whenText'),
                paid ? context.tr('pagado', 'paid') : context.tr('pagas al recoger', 'pay at pickup'),
              ].join(' · '),
              textAlign: TextAlign.center,
              style: TextStyle(color: t.muted, fontSize: 16),
            ),
            const SizedBox(height: 6),
            Text(
              context.tr('Te avisamos cuando cambie. También lo ves en la pestaña Pedidos.', 'We will let you know when it changes. You can also see it in the Orders tab.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: t.muted),
            ),
            const SizedBox(height: 28),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56), textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              onPressed: () {
                final navigator = Navigator.of(context);
                close(AppTab.orders);
                final code = order['publicCode'] as String?;
                if (code != null) navigator.push(MaterialPageRoute<void>(builder: (_) => TrackScreen(code: code)));
              },
              child: Text(context.tr('Seguir mi pedido', 'Track my order')),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: () => close(AppTab.home),
              child: Text(context.tr('Volver al inicio', 'Back to home')),
            ),
          ]),
        ),
      ),
    );
  }
}
