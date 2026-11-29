import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/widgets.dart';
import '../table/service_actions.dart';
import '../table/table_data.dart';
import 'cart.dart';
import 'menu_data.dart' show MenuData, MenuProduct, menuProvider;
import 'product_sheet.dart';
import '../../core/i18n.dart';

/// Panel de la derecha: el pedido que están armando, o el estado de lo ya pedido.
class CartPanel extends ConsumerWidget {
  const CartPanel({super.key, this.inSheet = false});
  final bool inSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines = ref.watch(cartProvider);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: lines.isEmpty ? const OrdersTracker(key: ValueKey('orders')) : _Cart(key: const ValueKey('cart'), inSheet: inSheet),
    );
  }
}

class _Cart extends ConsumerWidget {
  const _Cart({super.key, required this.inSheet});
  final bool inSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final lines = ref.watch(cartProvider);
    final quote = ref.watch(quoteProvider);
    final sending = ref.watch(orderSenderProvider);
    final cart = ref.read(cartProvider.notifier);
    final estimate = lines.fold<double>(0, (s, l) => s + l.total);
    final q = quote.value;

    Widget row(String label, double value, {Color? color, bool bold = false}) => Padding(
          padding: EdgeInsets.only(top: bold ? 0 : 6),
          child: Row(children: [
            Expanded(
              child: Text(label,
                  style: bold ? text.titleMedium?.copyWith(fontWeight: FontWeight.w800) : TextStyle(color: color ?? t.muted, fontSize: 14.5)),
            ),
            Text(formatMoney(value),
                style: bold
                    ? text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)
                    : TextStyle(color: color ?? t.text, fontSize: 15, fontWeight: FontWeight.w600)),
          ]),
        );

    Future<void> send() async {
      try {
        final status = await ref.read(orderSenderProvider.notifier).send();
        if (!context.mounted) return;
        if (inSheet) Navigator.pop(context);
        await showOrderSent(context, pending: status == 'PENDING_APPROVAL');
      } catch (error) {
        if (context.mounted) showMessage(context, '$error', error: true);
      }
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 12, 8),
        child: Row(children: [
          Expanded(child: Text(context.tr('Tu pedido', 'Your order'), style: text.headlineSmall)),
          TextButton(onPressed: sending ? null : cart.clear, child: Text(context.tr('Vaciar', 'Clear'))),
        ]),
      ),
      Expanded(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          // Las líneas del pedido y, al final, "Hazlo combo" y "Complétalo con".
          itemCount: lines.length + 1,
          itemBuilder: (context, i) {
            if (i == lines.length) return _Offers(quote: q, enabled: !sending);
            final l = lines[i];
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (i > 0) Divider(color: t.line, height: 20),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Text(l.product.name, style: text.titleMedium)),
                Text(formatMoney(l.total), style: text.titleMedium),
              ]),
              if (l.optionNames.isNotEmpty) Text(l.optionNames.join(' · '), style: TextStyle(color: t.muted)),
              if (l.notes != null) Text('“${l.notes}”', style: TextStyle(color: t.muted, fontStyle: FontStyle.italic)),
              const SizedBox(height: 8),
              QuantityStepper(
                value: l.quantity,
                min: 0,
                compact: true,
                onChanged: sending ? (_) {} : (v) => cart.setQuantity(l.key, v),
              ),
            ]);
          },
        ),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: t.line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Resumen de la cuenta en una tarjeta.
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(color: t.surface2, borderRadius: BorderRadius.circular(20)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(context.tr('Resumen', 'Summary'), style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              if (q != null) ...[
                const SizedBox(height: 4),
                row('Subtotal', q.subtotal),
                for (final p in q.promotions) row(p.name, -p.amount, color: t.success),
                row(context.tr('Impuestos', 'Tax'), q.taxTotal),
                Divider(color: t.line, height: 22),
                row('Total', q.total, bold: true),
              ] else ...[
                Divider(color: t.line, height: 22),
                row(quote.isLoading ? context.tr('Calculando…', 'Calculating…') : context.tr('Total aprox.', 'Estimated total'), estimate, bold: true),
              ],
            ]),
          ),
          const SizedBox(height: 14),
          SwipeToConfirm(
            label: context.tr('Desliza para enviar a cocina', 'Slide to send to the kitchen'),
            busyLabel: context.tr('Enviando…', 'Sending…'),
            hint: context.tr('Desliza la flecha hasta el final para enviar tu pedido', 'Slide the arrow all the way to send your order'),
            busy: sending,
            height: 68,
            onConfirm: send,
          ),
        ]),
      ),
    ]);
  }
}

typedef _Offer = ({MenuProduct product, String kind, String from, double? saving});

/// Lo que se le ofrece a la mesa con su pedido: primero lo que completa un combo (con su ahorro)
/// y luego "Va bien con" de lo último que agregó. Nada que ya esté en el pedido ni agotado; hasta 3.
({List<_Offer> offers, ComboHint? combo}) _offersFor(List<CartLine> lines, MenuData menu, Quote? quote) {
  final byId = menu.byId;
  final inCart = {for (final l in lines) l.product.id};
  final out = <_Offer>[];
  void add(String id, String kind, String from, double? saving) {
    if (out.length >= 3 || inCart.contains(id) || out.any((o) => o.product.id == id)) return;
    final p = byId[id];
    if (p == null || !p.isAvailable) return;
    out.add((product: p, kind: kind, from: from, saving: saving));
  }

  final combo = quote != null && quote.comboHints.isNotEmpty ? quote.comboHints.first : null;
  if (combo != null) {
    for (final c in combo.candidates.take(2)) {
      add(c.productId, 'combo', combo.promotionId, c.saving);
    }
  }
  for (final line in lines.reversed) {
    for (final pair in line.product.pairs) {
      add(pair.productId, pair.kind, line.product.id, null);
    }
  }
  return (offers: out, combo: out.any((o) => o.kind == 'combo') ? combo : null);
}

class _Offers extends ConsumerWidget {
  const _Offers({required this.quote, required this.enabled});
  final Quote? quote;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final menu = ref.watch(menuProvider).value;
    final lines = ref.watch(cartProvider);
    if (menu == null || lines.isEmpty) return const SizedBox.shrink();
    final result = _offersFor(lines, menu, quote);
    if (result.offers.isEmpty) return const SizedBox.shrink();
    final cart = ref.read(cartProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) => cart.reportSeen([
          for (final o in result.offers) <String, dynamic>{'kind': o.kind, 'from': o.from, 'productId': o.product.id},
        ]));

    Future<void> take(_Offer o) async {
      final suggestion = <String, dynamic>{'kind': o.kind, 'from': o.from};
      if (o.product.quickAdd && o.product.groups.isEmpty) {
        cart.add(o.product, const [], 1, null, suggestion: suggestion);
        return;
      }
      final category = menu.categories.firstWhere((c) => c.products.any((p) => p.id == o.product.id));
      await showProductSheet(context, o.product, menu.promotionsFor(category, o.product), suggestion: suggestion);
    }

    final combo = result.combo;
    final pairs = [for (final o in result.offers) if (o.kind != 'combo') o];
    final comboOffers = [for (final o in result.offers) if (o.kind == 'combo') o];

    Widget tile(_Offer o) => Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: t.surface2, borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 56,
                height: 56,
                child: o.product.imageUrl == null
                    ? ColoredBox(color: t.surface3)
                    : Image.network(o.product.imageUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => ColoredBox(color: t.surface3)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(o.product.name, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                Text(formatMoney(o.product.price), style: TextStyle(color: t.muted)),
              ]),
            ),
            SizedBox(
              width: 52,
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(padding: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                onPressed: enabled ? () => take(o) : null,
                child: Semantics(
                  label: context.tr('Agregar ${o.product.name}', 'Add ${o.product.name}'),
                  child: const Icon(Icons.add_rounded, size: 28),
                ),
              ),
            ),
          ]),
        );

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (combo != null) ...[
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: t.accent.withValues(alpha: 0.7)),
              color: t.accentSoft,
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr('Hazlo ${combo.name}', 'Make it a ${combo.name}'), style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(
                context.tr(
                  'Agrega ${combo.slotName.isEmpty ? 'lo que falta' : combo.slotName.toLowerCase()} y ahorras hasta ${formatMoney(combo.saving)}.',
                  'Add ${combo.slotName.isEmpty ? 'the missing item' : combo.slotName.toLowerCase()} and save up to ${formatMoney(combo.saving)}.',
                ),
                style: TextStyle(color: t.muted),
              ),
            ]),
          ),
          for (final o in comboOffers) tile(o),
          const SizedBox(height: 12),
        ],
        if (pairs.isNotEmpty) ...[
          Text(context.tr('Complétalo con', 'Make it a meal'), style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          for (final o in pairs) tile(o),
        ],
      ]),
    );
  }
}

/// Lo que ya pidió la mesa y en qué va cada pedido.
class OrdersTracker extends ConsumerWidget {
  const OrdersTracker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final session = ref.watch(tableProvider).value?.session;
    final orders = (session?.orders ?? const <GuestOrder>[]).where((o) => o.status != 'CANCELLED').toList().reversed.toList();

    if (orders.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.restaurant_menu_rounded, size: 64, color: t.faint),
          const SizedBox(height: 16),
          Text(context.tr('Elige tus platos', 'Choose your dishes'), style: text.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(context.tr('Toca un plato para verlo y agregarlo. Cuando estés listo, envía tu pedido a la cocina.', 'Tap a dish to see it and add it. When you are ready, send your order to the kitchen.'),
              style: TextStyle(color: t.muted), textAlign: TextAlign.center),
        ]),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        child: Text(context.tr('Tus pedidos', 'Your orders'), style: text.headlineSmall),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), children: [
          for (final o in orders) _OrderCard(order: o),
        ]),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: t.line))),
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54)),
          onPressed: () => showBillSheet(context),
          icon: const Icon(Icons.receipt_long_rounded),
          label: Text('${context.tr('Ver la cuenta', 'View the check')} · ${formatMoney(session!.bill.total)}'),
        ),
      ),
    ]);
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order});
  final GuestOrder order;

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final (tone, icon) = switch (order.status) {
      'READY' => (DmTone.success, Icons.room_service_rounded),
      'COMPLETED' => (DmTone.neutral, Icons.check_rounded),
      'PENDING_APPROVAL' => (DmTone.warning, Icons.hourglass_top_rounded),
      'PREPARING' => (DmTone.accent, Icons.local_fire_department_rounded),
      _ => (DmTone.primary, Icons.soup_kitchen_rounded),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: order.status == 'READY' ? t.successSoft : t.surface2,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('${context.tr('Pedido', 'Order')} ${order.number}', style: text.titleMedium)),
          Text(_ago(context, order.createdAt), style: TextStyle(color: t.muted, fontSize: 12.5)),
        ]),
        const SizedBox(height: 6),
        DmPill(guestOrderStatus(order.status, context.lang), tone: tone, icon: icon),
        const SizedBox(height: 8),
        for (final i in order.items)
          Text('${i.quantity}× ${i.name}', style: TextStyle(color: t.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
    );
  }
}

String _ago(BuildContext context, DateTime since) {
  final minutes = DateTime.now().difference(since).inMinutes;
  if (minutes < 1) return context.tr('Recién', 'Just now');
  if (minutes < 60) return context.tr('hace $minutes min', '$minutes min ago');
  return context.tr('hace ${minutes ~/ 60} h', '${minutes ~/ 60} h ago');
}

/// "¡Pedido enviado!" — se cierra solo a los pocos segundos.
Future<void> showOrderSent(BuildContext context, {required bool pending}) {
  return showDialog<void>(
    context: context,
    builder: (context) {
      Future.delayed(const Duration(seconds: 4), () {
        if (context.mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
      });
      final t = BrandTokens.of(context);
      return Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 36, 32, 28),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Center(child: DmSuccessMark(size: 128)),
              const SizedBox(height: 22),
              Text(
                pending ? context.tr('¡Pedido enviado!', 'Order sent!') : context.tr('¡Pedido confirmado!', 'Order confirmed!'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                pending ? context.tr('Un mesero lo confirmará en un momento.', 'A server will confirm it in a moment.') : context.tr('La cocina ya lo tiene y lo está preparando. Aquí verás cuándo esté listo.', 'The kitchen has it and is preparing it. You will see here when it is ready.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: t.muted, fontSize: 16),
              ),
              const SizedBox(height: 24),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(60), shape: const StadiumBorder(), textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.tr('Ver mi pedido', 'See my order')),
              ),
            ]),
          ),
        ),
      );
    },
  );
}
