import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../data/checkout.dart';
import 'track_screen.dart';

/// Estado público de un pedido por su código.
final publicOrderProvider = FutureProvider.autoDispose.family<Json, String>((ref, code) async {
  final dio = ref.watch(dioProvider);
  return apiCall(() async => (await dio.get<Json>('/online/orders/$code')).data!);
});

String stageLabel(String? stage, String lang) {
  String t(String es, String en) => lang == 'en' ? en : es;
  return switch (stage) {
    'scheduled' => t('Programado', 'Scheduled'),
    'awaiting_payment' => t('Esperando el pago', 'Awaiting payment'),
    'received' => t('Recibido', 'Received'),
    'preparing' => t('En cocina', 'Being prepared'),
    'ready' => t('Listo', 'Ready'),
    'on_the_way' => t('En camino', 'On the way'),
    'completed' => t('Completado', 'Completed'),
    'cancelled' => t('Cancelado', 'Cancelled'),
    _ => t('Recibido', 'Received'),
  };
}

/// Pestaña Pedidos: los pedidos hechos desde este teléfono, con su estado.
/// (El seguimiento en vivo con mapa y los avisos llegan en el bloque A3.)
class OrdersScreen extends ConsumerWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final orders = ref.watch(myOrdersProvider);
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () async {
          for (final o in orders) {
            ref.invalidate(publicOrderProvider(o.code));
          }
        },
        child: ListView(padding: const EdgeInsets.fromLTRB(18, 12, 18, 24), children: [
          Text(context.tr('Pedidos', 'Orders'), style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          if (orders.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 60),
              child: Column(children: [
                Icon(Icons.receipt_long_rounded, size: 48, color: t.faint),
                const SizedBox(height: 12),
                Text(context.tr('Todavía no has hecho pedidos desde este teléfono.', 'You have not ordered from this phone yet.'),
                    textAlign: TextAlign.center, style: TextStyle(color: t.muted)),
              ]),
            ),
          for (final o in orders) _OrderTile(code: o.code, number: o.number, at: o.at),
        ]),
      ),
    );
  }
}

class _OrderTile extends ConsumerWidget {
  const _OrderTile({required this.code, required this.number, required this.at});
  final String code;
  final int number;
  final DateTime at;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final async = ref.watch(publicOrderProvider(code));
    final o = async.value;
    final stage = o?['stage'] as String?;
    final items = [for (final i in o?['items'] as List? ?? const []) '${(i as Json)['quantity']}× ${i['name']}'];
    final total = parseMoney((o?['totals'] as Json?)?['total']);
    final active = stage != null && !{'completed', 'cancelled'}.contains(stage);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: t.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: active ? t.primary : t.line, width: active ? 2 : 1)),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => openTracking(context, code),
          child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(context.tr('Pedido #$number', 'Order #$number'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          if (async.isLoading && o == null)
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          else
            DmPill(stageLabel(stage, context.lang), tone: active ? DmTone.primary : (stage == 'cancelled' ? DmTone.danger : DmTone.neutral)),
        ]),
        const SizedBox(height: 4),
        Text('${at.day}/${at.month}/${at.year}${o == null ? '' : ' · ${formatMoney(total)}'}', style: TextStyle(color: t.muted, fontSize: 13)),
        if (items.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(items.join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
        if (async.hasError) Text('${async.error}', style: TextStyle(color: t.danger, fontSize: 13)),
      ]),
          ),
        ),
      ),
    );
  }
}
