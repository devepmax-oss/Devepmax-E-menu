import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api.dart';
import 'models.dart';

/// Una línea del pedido que el cliente está armando.
class CartLine {
  const CartLine({
    required this.key,
    required this.productId,
    required this.name,
    this.imageUrl,
    required this.unitPrice,
    required this.quantity,
    required this.optionIds,
    required this.optionLabels,
    this.notes = '',
    this.suggestion,
  });

  final String key;
  final String productId;
  final String name;
  final String? imageUrl;

  /// Precio mostrado (base + opciones). El servidor recalcula el real.
  final double unitPrice;
  final int quantity;
  final List<String> optionIds;
  final List<String> optionLabels;
  final String notes;

  /// De qué sugerencia salió ({kind, from}); solo para medirlas.
  final Json? suggestion;

  double get total => unitPrice * quantity;

  CartLine withQuantity(int q) => CartLine(
        key: key,
        productId: productId,
        name: name,
        imageUrl: imageUrl,
        unitPrice: unitPrice,
        quantity: q,
        optionIds: optionIds,
        optionLabels: optionLabels,
        notes: notes,
        suggestion: suggestion,
      );

  Json toOrderLine() => {
        'productId': productId,
        'quantity': quantity,
        'optionIds': optionIds,
        if (notes.isNotEmpty) 'notes': notes,
        if (suggestion != null) 'suggestion': suggestion,
      };

  Json toJson() => {
        'key': key,
        'productId': productId,
        'name': name,
        'imageUrl': imageUrl,
        'unitPrice': unitPrice,
        'quantity': quantity,
        'optionIds': optionIds,
        'optionLabels': optionLabels,
        'notes': notes,
        'suggestion': suggestion,
      };

  factory CartLine.fromJson(Json j) => CartLine(
        key: j['key'] as String,
        productId: j['productId'] as String,
        name: j['name'] as String,
        imageUrl: j['imageUrl'] as String?,
        unitPrice: (j['unitPrice'] as num).toDouble(),
        quantity: (j['quantity'] as num).toInt(),
        optionIds: [for (final o in j['optionIds'] as List? ?? const []) '$o'],
        optionLabels: [for (final o in j['optionLabels'] as List? ?? const []) '$o'],
        notes: j['notes'] as String? ?? '',
        suggestion: j['suggestion'] as Json?,
      );
}

class CartState {
  const CartState({this.mode, this.lines = const []});

  /// null = todavía no elige (se toma el primero que ofrezca el restaurante).
  final Fulfillment? mode;
  final List<CartLine> lines;

  int get count => lines.fold(0, (n, l) => n + l.quantity);
  double get estimate => lines.fold(0, (s, l) => s + l.total);
  List<Json> get orderLines => [for (final l in lines) l.toOrderLine()];

  CartState copyWith({Fulfillment? mode, List<CartLine>? lines}) => CartState(mode: mode ?? this.mode, lines: lines ?? this.lines);
}

String lineKey(String productId, List<String> optionIds, String notes) =>
    [productId, ([...optionIds]..sort()).join('.'), notes.trim().toLowerCase()].join('|');

/// El carrito se guarda en el teléfono: si el cliente cierra la app, sigue ahí.
final cartProvider = NotifierProvider<CartController, CartState>(CartController.new);

class CartController extends Notifier<CartState> {
  static const _key = 'dm-cart-v1';

  @override
  CartState build() {
    _restore();
    return const CartState();
  }

  Future<void> _restore() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return;
      final j = jsonDecode(raw) as Json;
      final mode = switch (j['mode']) { 'PICKUP' => Fulfillment.pickup, 'DELIVERY' => Fulfillment.delivery, _ => null };
      state = CartState(mode: mode, lines: [for (final l in j['lines'] as List? ?? const []) CartLine.fromJson(l as Json)]);
    } catch (_) {
      // Un carrito guardado que no se entiende se descarta.
    }
  }

  void _save() {
    final s = state;
    SharedPreferences.getInstance().then((p) => p.setString(_key, jsonEncode({'mode': s.mode?.api, 'lines': [for (final l in s.lines) l.toJson()]})));
  }

  void _set(CartState next) {
    state = next;
    _save();
  }

  void setMode(Fulfillment mode) => _set(state.copyWith(mode: mode));

  /// Si ya hay una línea igual (mismas opciones y nota), suma la cantidad.
  void add(MenuProduct product, {List<MenuOption> options = const [], int quantity = 1, String notes = '', Json? suggestion}) {
    final ids = [for (final o in options) o.id];
    final key = lineKey(product.id, ids, notes);
    final existing = state.lines.indexWhere((l) => l.key == key);
    if (existing >= 0) {
      final lines = [...state.lines];
      lines[existing] = lines[existing].withQuantity((lines[existing].quantity + quantity).clamp(1, 99));
      return _set(state.copyWith(lines: lines));
    }
    _set(state.copyWith(lines: [
      ...state.lines,
      CartLine(
        key: key,
        productId: product.id,
        name: product.name,
        imageUrl: product.imageUrl,
        unitPrice: product.price + options.fold<double>(0, (s, o) => s + o.price),
        quantity: quantity,
        optionIds: ids,
        optionLabels: [for (final o in options) o.name],
        notes: notes.trim(),
        suggestion: suggestion,
      ),
    ]));
  }

  void setQuantity(String key, int quantity) {
    if (quantity <= 0) return _set(state.copyWith(lines: state.lines.where((l) => l.key != key).toList()));
    _set(state.copyWith(lines: [for (final l in state.lines) l.key == key ? l.withQuantity(quantity.clamp(1, 99)) : l]));
  }

  void clear() => _set(state.copyWith(lines: const []));
}

/// Cotiza en el servidor el carrito (o un carrito hipotético, para "Hazlo combo" en la ficha).
Future<Quote> fetchQuote(Ref ref, Fulfillment mode, List<Json> items, {double tip = 0, String? coupon}) async {
  final dio = ref.read(dioProvider);
  return Quote.fromJson(await apiCall(() async => (await dio.post<Json>('/online/quote', data: {
        'fulfillmentType': mode.api,
        'items': items,
        if (tip > 0) 'tipAmount': tip,
        if (coupon != null && coupon.trim().isNotEmpty) 'couponCode': coupon.trim(),
      }))
          .data!));
}

/// Totales reales del carrito. Espera a que el cliente deje de tocar + / − antes de preguntar.
final cartQuoteProvider = FutureProvider.autoDispose.family<Quote?, Fulfillment>((ref, mode) async {
  final lines = ref.watch(cartProvider.select((c) => c.lines));
  if (lines.isEmpty) return null;
  var cancelled = false;
  ref.onDispose(() => cancelled = true);
  await Future<void>.delayed(const Duration(milliseconds: 300));
  if (cancelled) return null;
  return fetchQuote(ref, mode, [for (final l in lines) l.toOrderLine()]);
});
