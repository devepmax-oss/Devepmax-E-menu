import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format.dart';
import '../core/i18n.dart';
import '../data/cart.dart';
import '../data/models.dart';
import '../data/providers.dart';
import '../data/suggest.dart';
import '../ui/widgets.dart';
import 'checkout_screen.dart';
import 'product_sheet.dart';

/// El modo de entrega que vale: el elegido si el restaurante lo ofrece, si no el primero que ofrezca.
Fulfillment effectiveMode(CartState cart, RestaurantConfig? config) {
  final modes = config?.modes ?? const [];
  if (cart.mode != null && modes.contains(cart.mode)) return cart.mode!;
  return modes.isNotEmpty ? modes.first : Fulfillment.pickup;
}

/// Agrega una sugerencia: directo si no hay que elegir nada, si no abre su ficha.
Future<void> takeOffer(BuildContext context, WidgetRef ref, Offer o) async {
  if (o.product.quickAdd) {
    HapticFeedback.selectionClick();
    ref.read(cartProvider.notifier).add(o.product, suggestion: offerRef(o));
    return;
  }
  await showProductSheet(context, o.product, suggestion: offerRef(o));
}

Future<void> showCartSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _CartSheet(),
    );

class _CartSheet extends ConsumerWidget {
  const _CartSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final cart = ref.watch(cartProvider);
    final config = ref.watch(configProvider).value;
    final menu = ref.watch(menuProvider).value;
    final mode = effectiveMode(cart, config);
    final quoteAsync = ref.watch(cartQuoteProvider(mode));
    final quote = quoteAsync.value;
    final controller = ref.read(cartProvider.notifier);
    final dismissed = ref.watch(suggestionsDismissedProvider);

    final offers = menu == null ? null : cartOffers(cart, menu, quote);
    final pairs = dismissed ? const <Offer>[] : offers?.pairs ?? const <Offer>[];
    final combo = offers?.combo ?? const <Offer>[];
    final shown = [...combo, ...pairs];
    if (shown.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(seenProvider).report(shown));
    final pairBase = pairs.isNotEmpty && pairs.every((o) => o.from == pairs.first.from) ? menu?.byId[pairs.first.from] : null;

    final subtotal = quote?.subtotal ?? cart.estimate;
    final discounts = quote?.discountTotal ?? 0;
    final belowMin = mode == Fulfillment.delivery && quote != null && !quote.meetsMinimum;
    final canOrder = config?.canOrder ?? false;

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.94),
      decoration: BoxDecoration(color: t.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 8, 6),
          child: Row(children: [
            Expanded(child: Text(context.tr('Tu pedido', 'Your order'), style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800))),
            IconButton(tooltip: context.tr('Cerrar', 'Close'), onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
          ]),
        ),
        Flexible(
          child: cart.lines.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.shopping_bag_outlined, size: 44, color: t.faint),
                    const SizedBox(height: 10),
                    Text(context.tr('Tu pedido está vacío. Agrega platos del menú.', 'Your order is empty. Add dishes from the menu.'),
                        textAlign: TextAlign.center, style: TextStyle(color: t.muted)),
                  ]),
                )
              : ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 12), children: [
                  for (final l in cart.lines)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(width: 56, height: 56, child: ProductImage(url: l.imageUrl, name: l.name, radius: 14)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(l.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                            if (l.optionLabels.isNotEmpty) Text(l.optionLabels.join(' · '), style: TextStyle(color: t.muted, fontSize: 13)),
                            if (l.notes.isNotEmpty) Text('“${l.notes}”', style: TextStyle(color: t.muted, fontSize: 13, fontStyle: FontStyle.italic)),
                            const SizedBox(height: 6),
                            QuantityStepper(value: l.quantity, min: 0, compact: true, label: l.name, onChanged: (v) => controller.setQuantity(l.key, v)),
                          ]),
                        ),
                        Text(formatMoney(l.total), style: const TextStyle(fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  if (combo.isNotEmpty && offers?.hint != null) _ComboCard(hint: offers!.hint!, options: combo, enabled: canOrder),
                  if (pairs.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Row(children: [
                      Expanded(
                        child: Text(
                          pairBase != null ? context.tr('Va bien con tu ${pairBase.name.toLowerCase()}', 'Goes well with your ${pairBase.name}') : context.tr('¿Algo más?', 'Anything else?'),
                          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      TextButton(onPressed: () => ref.read(suggestionsDismissedProvider.notifier).dismiss(), child: Text(context.tr('No, gracias', 'No, thanks'))),
                    ]),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 176,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: pairs.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
                        itemBuilder: (context, i) => _OfferCard(offer: pairs[i], enabled: canOrder),
                      ),
                    ),
                  ],
                ]),
        ),
        if (cart.lines.isNotEmpty)
          Container(
            padding: EdgeInsets.fromLTRB(20, 14, 20, 14 + MediaQuery.paddingOf(context).bottom),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: t.line))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _row(context, 'Subtotal', subtotal),
              if (quote != null)
                for (final p in quote.promotions) _row(context, p.name, -p.amount, color: t.success),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(context.tr('Impuestos, envío y propina se calculan al pagar.', 'Tax, delivery and tip are calculated at checkout.'),
                    style: TextStyle(color: t.muted, fontSize: 12.5)),
              ),
              if (quoteAsync.hasError)
                Padding(padding: const EdgeInsets.only(top: 6), child: Text('${quoteAsync.error}', style: TextStyle(color: t.danger))),
              if (belowMin)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    context.tr('Te faltan ${formatMoney(quote!.minOrder - (subtotal - discounts))} para el mínimo de delivery.',
                        'Add ${formatMoney(quote!.minOrder - (subtotal - discounts))} more to reach the delivery minimum.'),
                    style: TextStyle(color: t.danger, fontWeight: FontWeight.w700),
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(58), textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                onPressed: !canOrder || belowMin || quote == null
                    ? null
                    : () {
                        Navigator.pop(context);
                        openCheckout(context);
                      },
                child: Text('${context.tr('Ir a pagar', 'Go to checkout')} · ${formatMoney(subtotal - discounts)}'),
              ),
            ]),
          ),
      ]),
    );
  }

  Widget _row(BuildContext context, String label, double value, {Color? color}) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: color ?? BrandTokens.of(context).muted, fontWeight: color != null ? FontWeight.w700 : null))),
          Text(value < 0 ? '−${formatMoney(-value)}' : formatMoney(value), style: TextStyle(color: color, fontWeight: FontWeight.w700)),
        ]),
      );
}

class _ComboCard extends ConsumerWidget {
  const _ComboCard({required this.hint, required this.options, required this.enabled});
  final ComboHint hint;
  final List<Offer> options;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final slot = hint.slotName.isEmpty ? context.tr('poco', 'one more item') : hint.slotName.toLowerCase();
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: t.accentSoft, borderRadius: BorderRadius.circular(18), border: Border.all(color: t.accent.withValues(alpha: 0.6))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(context.tr('Te falta $slot para el ${hint.name}', 'Add $slot for the ${hint.name}'), style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(context.tr('Agrega uno y ahorras hasta ${formatMoney(hint.saving)}.', 'Add one and save up to ${formatMoney(hint.saving)}.'), style: TextStyle(color: t.muted)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final o in options)
            ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 18),
              label: Text('${o.product.name} ${formatMoney(o.product.price)}'),
              onPressed: enabled ? () => takeOffer(context, ref, o) : null,
            ),
        ]),
      ]),
    );
  }
}

class _OfferCard extends ConsumerWidget {
  const _OfferCard({required this.offer, required this.enabled});
  final Offer offer;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final p = offer.product;
    return Container(
      width: 132,
      decoration: BoxDecoration(color: t.surface2, borderRadius: BorderRadius.circular(18)),
      padding: const EdgeInsets.all(8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 72, child: ProductImage(url: p.imageUrl, name: p.name, radius: 12)),
        const SizedBox(height: 6),
        Expanded(child: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, height: 1.2))),
        FilledButton.tonal(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(38), padding: EdgeInsets.zero),
          onPressed: enabled ? () => takeOffer(context, ref, offer) : null,
          child: Text('+ ${formatMoney(p.price)}', semanticsLabel: context.tr('Agregar ${p.name}', 'Add ${p.name}')),
        ),
      ]),
    );
  }
}
