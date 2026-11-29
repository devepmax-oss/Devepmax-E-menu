import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api.dart';
import 'cart.dart';
import 'models.dart';

/// Una sugerencia lista para mostrar: el plato y de dónde salió ({kind, from}).
typedef Offer = ({MenuProduct product, String kind, String from, double? saving});

Json offerRef(Offer o) => {'kind': o.kind, 'from': o.from};

/// "Va bien con" de un plato, resueltos contra el menú (nada agotado ni repetido).
List<Offer> pairsOf(MenuProduct product, MenuData menu, {Set<String> exclude = const {}}) {
  final out = <Offer>[];
  for (final pair in product.pairs) {
    final p = menu.byId[pair.productId];
    if (p == null || !p.isAvailable || exclude.contains(p.id) || out.any((o) => o.product.id == p.id)) continue;
    out.add((product: p, kind: pair.kind, from: product.id, saving: null));
  }
  return out;
}

/// Lo que se ofrece en el carrito: primero lo que completa un combo (con lo que ahorra) y luego
/// "Va bien con" de lo último agregado. Nada que ya esté en el carrito; hasta 3.
({List<Offer> combo, ComboHint? hint, List<Offer> pairs}) cartOffers(CartState cart, MenuData menu, Quote? quote) {
  final inCart = {for (final l in cart.lines) l.productId};
  final hint = quote?.comboHints.isNotEmpty == true ? quote!.comboHints.first : null;
  final combo = <Offer>[];
  if (hint != null) {
    for (final c in hint.candidates) {
      final p = menu.byId[c.productId];
      if (p == null || !p.isAvailable || combo.length >= 3) continue;
      combo.add((product: p, kind: 'combo', from: hint.promotionId, saving: c.saving));
    }
  }
  final taken = {...inCart, for (final o in combo) o.product.id};
  final pairs = <Offer>[];
  for (final line in cart.lines.reversed) {
    final product = menu.byId[line.productId];
    if (product == null) continue;
    for (final o in pairsOf(product, menu, exclude: taken)) {
      if (pairs.length >= 3) break;
      taken.add(o.product.id);
      pairs.add(o);
    }
  }
  return (combo: combo, hint: combo.isEmpty ? null : hint, pairs: pairs);
}

/// Cotización de un carrito hipotético (la ficha del plato con lo elegido), para "Hazlo combo".
/// La clave es el JSON de {mode, items}: misma pregunta, misma respuesta.
final hypotheticalQuoteProvider = FutureProvider.autoDispose.family<Quote?, String>((ref, key) async {
  final j = jsonDecode(key) as Json;
  final items = [for (final i in j['items'] as List) i as Json];
  if (items.isEmpty) return null;
  var cancelled = false;
  ref.onDispose(() => cancelled = true);
  await Future<void>.delayed(const Duration(milliseconds: 300));
  if (cancelled) return null;
  return fetchQuote(ref, j['mode'] == 'DELIVERY' ? Fulfillment.delivery : Fulfillment.pickup, items);
});

String quoteKey(Fulfillment mode, List<Json> items) => jsonEncode({'mode': mode.api, 'items': items});

/// Avisa al servidor qué sugerencias vio el cliente (una vez por sesión de la app; si falla, no importa).
final seenProvider = Provider<SeenReporter>((ref) => SeenReporter(ref));

class SeenReporter {
  SeenReporter(this._ref);
  final Ref _ref;
  final _seen = <String>{};

  void report(List<Offer> offers) {
    final fresh = [
      for (final o in offers)
        if (_seen.add('${o.kind}|${o.from}|${o.product.id}')) {'kind': o.kind, 'from': o.from, 'productId': o.product.id},
    ];
    if (fresh.isEmpty) return;
    _ref.read(dioProvider).post<void>('/suggestions/seen', data: {'items': fresh}).ignore();
  }
}

/// "No, gracias" en el carrito: no se vuelve a ofrecer mientras la app siga abierta.
final suggestionsDismissedProvider = NotifierProvider<_Dismissed, bool>(_Dismissed.new);

class _Dismissed extends Notifier<bool> {
  @override
  bool build() => false;
  void dismiss() => state = true;
}
