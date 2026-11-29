import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../data/cart.dart';
import '../data/models.dart';
import '../data/providers.dart';
import '../data/suggest.dart';
import '../ui/widgets.dart';

/// Abre la ficha de un plato. Devuelve true si se agregó al pedido.
Future<bool?> showProductSheet(BuildContext context, MenuProduct product, {Json? suggestion}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    builder: (_) => _ProductSheet(product: product, suggestion: suggestion),
  );
}

class _ProductSheet extends ConsumerStatefulWidget {
  const _ProductSheet({required this.product, this.suggestion});
  final MenuProduct product;
  final Json? suggestion;

  @override
  ConsumerState<_ProductSheet> createState() => _ProductSheetState();
}

class _ProductSheetState extends ConsumerState<_ProductSheet> {
  late final Map<String, List<String>> _selected = {
    for (final g in widget.product.groups)
      g.id: g.options.where((o) => o.isDefault && o.isAvailable).map((o) => o.id).take(g.max ?? 99).toList(),
  };
  final _notes = TextEditingController();
  int _quantity = 1;
  bool _showErrors = false;

  /// "Complétalo con" elegidos: id del plato → de dónde salió.
  final Map<String, Json> _picked = {};

  MenuProduct get p => widget.product;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  List<MenuOption> get _chosen => [
        for (final g in p.groups)
          for (final o in g.options)
            if (_selected[g.id]!.contains(o.id)) o,
      ];
  bool _ok(ModifierGroup g) => _selected[g.id]!.length >= g.minSelect;
  bool get _valid => p.groups.every(_ok);
  double get _unit => p.price + _chosen.fold<double>(0, (s, o) => s + o.price);

  void _toggle(ModifierGroup g, MenuOption o) => setState(() {
        final current = _selected[g.id]!;
        if (g.single) {
          _selected[g.id] = current.contains(o.id) && g.minSelect == 0 ? [] : [o.id];
        } else if (current.contains(o.id)) {
          _selected[g.id] = [...current]..remove(o.id);
        } else if (g.max == null || current.length < g.max!) {
          _selected[g.id] = [...current, o.id];
        }
      });

  void _add(MenuData menu) {
    if (!_valid) {
      setState(() => _showErrors = true);
      return;
    }
    final cart = ref.read(cartProvider.notifier);
    cart.add(p, options: _chosen, quantity: _quantity, notes: _notes.text, suggestion: widget.suggestion);
    for (final e in _picked.entries) {
      final extra = menu.byId[e.key];
      if (extra != null) cart.add(extra, suggestion: e.value);
    }
    HapticFeedback.lightImpact();
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final lang = context.lang;
    final menu = ref.watch(menuProvider).value;
    final config = ref.watch(configProvider).value;
    final cart = ref.watch(cartProvider);
    final canOrder = config?.canOrder ?? false;
    final mode = cart.mode != null && (config?.modes.contains(cart.mode) ?? false)
        ? cart.mode!
        : (config?.modes.isNotEmpty ?? false)
            ? config!.modes.first
            : Fulfillment.pickup;

    // "Complétalo con": solo lo que se agrega sin elegir opciones (lo demás se ofrece en el carrito).
    final inCart = {for (final l in cart.lines) l.productId};
    final pairs = menu == null ? <Offer>[] : pairsOf(p, menu, exclude: inCart).where((o) => o.product.quickAdd).toList();
    if (pairs.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(seenProvider).report(pairs));
    }

    // "Hazlo combo": cotiza el carrito con este plato y lo elegido.
    Quote? quote;
    if (menu != null && canOrder && p.isAvailable && _valid) {
      final List<Json> items = [
        ...cart.orderLines,
        {'productId': p.id, 'quantity': _quantity, 'optionIds': [for (final o in _chosen) o.id]},
        for (final id in _picked.keys) {'productId': id, 'quantity': 1, 'optionIds': const <String>[]},
      ];
      quote = ref.watch(hypotheticalQuoteProvider(quoteKey(mode, items))).value;
    }
    final hint = quote?.comboHints.isNotEmpty == true ? quote!.comboHints.first : null;
    final hintOptions = hint == null || menu == null
        ? <MenuProduct>[]
        : [
            for (final c in hint.candidates)
              if (menu.byId[c.productId] case final x? when x.quickAdd && x.isAvailable && !_picked.containsKey(x.id)) x,
          ].take(3).toList();
    final applied = _picked.isNotEmpty && quote != null && quote.combosApplied.isNotEmpty ? quote.combosApplied.first : null;
    if (hint != null && hintOptions.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(seenProvider).report([
            for (final x in hintOptions) (product: x, kind: 'combo', from: hint.promotionId, saving: null),
          ]));
    }

    final pickedTotal = _picked.keys.fold<double>(0, (s, id) => s + (menu?.byId[id]?.price ?? 0));
    final total = _unit * _quantity + pickedTotal;
    final badges = menu?.promotionsFor(p).map((x) => x.badge).toList() ?? const <String>[];

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.94),
      decoration: BoxDecoration(color: t.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Flexible(
          child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
            Stack(children: [
              SizedBox(
                height: p.imageUrl == null ? 64 : 250,
                width: double.infinity,
                child: p.imageUrl == null
                    ? null
                    : ClipRRect(
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                        child: ProductImage(url: p.imageUrl, name: p.name, radius: 0),
                      ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: IconButton.filledTonal(
                  tooltip: context.tr('Cerrar', 'Close'),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (badges.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Wrap(spacing: 6, children: [for (final b in badges) DmPill(b, tone: DmTone.accent)]),
                  ),
                Text(p.name, style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                if (p.description != null) ...[
                  const SizedBox(height: 6),
                  Text(p.description!, style: TextStyle(color: t.muted, height: 1.4)),
                ],
                const SizedBox(height: 8),
                Text(formatMoney(p.price), style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                if (p.tags.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [for (final tag in p.tags) DmPill(tagLabel(tag, lang))]),
                ],
                if (p.allergens.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('${context.tr('Contiene', 'Contains')}: ${p.allergens.map((a) => allergenLabel(a, lang)).join(', ')}',
                      style: TextStyle(color: t.muted, fontSize: 13)),
                ],
                for (final g in p.groups) _group(context, g),
                if (pairs.isNotEmpty) _pairs(context, pairs),
                if (applied != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: NoticeBar(
                      context.tr('${applied.name} aplicado · ahorras ${formatMoney(applied.amount)}', '${applied.name} applied · you save ${formatMoney(applied.amount)}'),
                      icon: Icons.local_offer_rounded,
                      tone: DmTone.success,
                    ),
                  )
                else if (hint != null && hintOptions.isNotEmpty)
                  _comboHint(context, hint, hintOptions),
                const SizedBox(height: 18),
                Text(context.tr('Instrucciones especiales', 'Special instructions'), style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                TextField(
                  controller: _notes,
                  maxLength: 200,
                  maxLines: 2,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(hintText: context.tr('Ej.: sin cebolla, salsa aparte', 'E.g. no onions, sauce on the side')),
                ),
              ]),
            ),
          ]),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: t.line))),
          child: Row(children: [
            QuantityStepper(value: _quantity, onChanged: (v) => setState(() => _quantity = v), label: p.name),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56), textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                onPressed: menu == null || !canOrder || !p.isAvailable ? null : () => _add(menu),
                child: Text(
                  !p.isAvailable
                      ? context.tr('Agotado', 'Sold out')
                      : !canOrder
                          ? context.tr('Pedidos cerrados', 'Ordering closed')
                          : '${_picked.isEmpty ? context.tr('Agregar', 'Add') : context.tr('Agregar ${_picked.length + 1}', 'Add ${_picked.length + 1}')} · ${formatMoney(total)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _group(BuildContext context, ModifierGroup g) {
    final t = BrandTokens.of(context);
    final lang = context.lang;
    final count = _selected[g.id]!.length;
    final missing = _showErrors && !_ok(g);
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(g.name, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
          DmPill(
            g.required && count >= g.minSelect ? context.tr('Listo', 'Done') : g.rule(lang),
            tone: missing ? DmTone.danger : (g.required && count >= g.minSelect ? DmTone.success : DmTone.neutral),
          ),
        ]),
        const SizedBox(height: 8),
        for (final o in g.options)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Builder(builder: (context) {
              final on = _selected[g.id]!.contains(o.id);
              final full = !on && !g.single && g.max != null && count >= g.max!;
              final enabled = o.isAvailable && !full;
              return Material(
                color: on ? t.primarySoft : t.surface2,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: on ? t.primary : t.line, width: on ? 2 : 1)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: enabled ? () => _toggle(g, o) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    child: Row(children: [
                      Icon(
                        g.single ? (on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded) : (on ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded),
                        color: on ? t.primary : t.faint,
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(o.name, style: TextStyle(fontWeight: FontWeight.w600, color: enabled ? t.text : t.faint))),
                      Text(
                        !o.isAvailable ? context.tr('Agotado', 'Sold out') : (o.price != 0 ? '+${formatMoney(o.price)}' : ''),
                        style: TextStyle(color: t.muted),
                      ),
                    ]),
                  ),
                ),
              );
            }),
          ),
      ]),
    );
  }

  Widget _pairs(BuildContext context, List<Offer> pairs) {
    final t = BrandTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(context.tr('Complétalo con', 'Make it a meal'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
          Text(context.tr('Opcional', 'Optional'), style: TextStyle(color: t.muted, fontSize: 12.5)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: i < pairs.length ? _pairCard(context, pairs[i]) : const SizedBox.shrink()),
          ],
        ]),
      ]),
    );
  }

  Widget _pairCard(BuildContext context, Offer o) {
    final t = BrandTokens.of(context);
    final on = _picked.containsKey(o.product.id);
    return Semantics(
      button: true,
      selected: on,
      label: '${o.product.name}, ${formatMoney(o.product.price)}',
      child: Material(
        color: on ? t.primarySoft : t.surface2,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: on ? t.primary : t.line, width: on ? 2 : 1)),
        child: InkWell(
          onTap: () => setState(() {
            if (on) {
              _picked.remove(o.product.id);
            } else {
              _picked[o.product.id] = offerRef(o);
            }
          }),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Stack(children: [
              SizedBox(height: 74, child: ProductImage(url: o.product.imageUrl, name: o.product.name, radius: 0)),
              Positioned(
                top: 6,
                right: 6,
                child: CircleAvatar(
                  radius: 15,
                  backgroundColor: on ? t.primary : t.bg.withValues(alpha: 0.85),
                  child: Icon(on ? Icons.check_rounded : Icons.add_rounded, size: 18, color: on ? t.onPrimary : t.text),
                ),
              ),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(o.product.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, height: 1.2)),
                const SizedBox(height: 2),
                Text('+${formatMoney(o.product.price)}', style: TextStyle(color: t.muted, fontSize: 13)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _comboHint(BuildContext context, ComboHint hint, List<MenuProduct> options) {
    final t = BrandTokens.of(context);
    final slot = hint.slotName.isEmpty ? context.tr('lo que falta', 'the missing item') : hint.slotName.toLowerCase();
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: t.accentSoft, borderRadius: BorderRadius.circular(16), border: Border.all(color: t.accent.withValues(alpha: 0.6))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(context.tr('Te falta poco para el ${hint.name}', "You're close to the ${hint.name}"), style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(context.tr('Agrega $slot y ahorras hasta ${formatMoney(hint.saving)}.', 'Add $slot and save up to ${formatMoney(hint.saving)}.'), style: TextStyle(color: t.muted)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final x in options)
            ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 18),
              label: Text('${x.name} ${formatMoney(x.price)}'),
              onPressed: () => setState(() => _picked[x.id] = {'kind': 'combo', 'from': hint.promotionId}),
            ),
        ]),
      ]),
    );
  }
}
