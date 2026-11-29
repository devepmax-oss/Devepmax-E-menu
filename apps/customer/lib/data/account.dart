import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/api.dart';
import 'cart.dart';
import 'models.dart';

class Address {
  const Address({required this.id, this.label, required this.street, required this.city, required this.state, required this.zipCode, this.instructions});
  final String id;
  final String? label;
  final String street, city, state, zipCode;
  final String? instructions;

  String get oneLine => '$street, $city, $state $zipCode';

  factory Address.fromJson(Json j) => Address(
        id: j['id'] as String,
        label: j['label'] as String?,
        street: j['street'] as String? ?? '',
        city: j['city'] as String? ?? '',
        state: j['state'] as String? ?? '',
        zipCode: j['zipCode'] as String? ?? '',
        instructions: j['instructions'] as String?,
      );
}

class Profile {
  const Profile(this.raw);
  final Json raw;

  String get name => raw['name'] as String? ?? '';
  bool get needsName => raw['needsName'] as bool? ?? false;
  String? get phone => raw['phone'] as String?;
  String? get email => raw['email'] as String?;
  bool get marketingOptIn => raw['marketingOptIn'] as bool? ?? false;
  ({int month, int day})? get birthday {
    final b = raw['birthday'] as Json?;
    return b == null ? null : (month: (b['month'] as num).toInt(), day: (b['day'] as num).toInt());
  }

  List<Address> get addresses => [for (final a in raw['addresses'] as List? ?? const []) Address.fromJson(a as Json)];
  String get firstName => name.trim().split(RegExp(r'\s+')).first;
}

/// La sesión del cliente (token de 180 días; solo el servidor guarda su huella).
/// El token va en el almacenamiento seguro del teléfono, no en texto plano.
class AccountState {
  const AccountState({this.token, this.profile, this.restoring = false});
  final String? token;
  final Profile? profile;
  final bool restoring;
  bool get signedIn => token != null && profile != null;
}

final accountProvider = NotifierProvider<AccountController, AccountState>(AccountController.new);

class AccountController extends Notifier<AccountState> {
  static const _key = 'dm-customer-token';
  static const _storage = FlutterSecureStorage();

  @override
  AccountState build() {
    Future.microtask(_restore);
    return const AccountState(restoring: true);
  }

  Future<void> _restore() async {
    String? token;
    try {
      token = await _storage.read(key: _key);
    } catch (_) {}
    if (token == null) {
      state = const AccountState();
      return;
    }
    CustomerToken.value = token;
    state = AccountState(token: token, restoring: true);
    await refresh();
  }

  Future<void> _signIn(Json result) async {
    final token = result['token'] as String;
    CustomerToken.value = token;
    try {
      await _storage.write(key: _key, value: token);
    } catch (_) {}
    state = AccountState(token: token, profile: Profile(result['customer'] as Json));
  }

  Future<void> _signOutLocal() async {
    CustomerToken.value = null;
    try {
      await _storage.delete(key: _key);
    } catch (_) {}
    state = const AccountState();
  }

  Dio get _dio => ref.read(dioProvider);

  /// Envía el código por SMS o email. En desarrollo (sin Twilio/Resend) el servidor lo devuelve en devCode.
  Future<Json> requestCode(String target, String lang) =>
      apiCall(() async => (await _dio.post<Json>('/customer-auth/request', data: {'target': target.trim(), 'lang': lang})).data!);

  Future<void> verify(String target, String code) async {
    final result = await apiCall(() async => (await _dio.post<Json>('/customer-auth/verify', data: {'target': target.trim(), 'code': code.trim()})).data!);
    await _signIn(result);
  }

  Future<void> refresh() async {
    if (state.token == null) return;
    try {
      final profile = await apiCall(() async => (await _dio.get<Json>('/me')).data!);
      state = AccountState(token: state.token, profile: Profile(profile));
    } on ApiException catch (e) {
      if (e.statusCode == 401) return _signOutLocal();
      state = AccountState(token: state.token, profile: state.profile);
    }
  }

  Future<void> update(Json body) async {
    final profile = await apiCall(() async => (await _dio.patch<Json>('/me', data: body)).data!);
    state = AccountState(token: state.token, profile: Profile(profile));
  }

  Future<void> addAddress(Json body) async {
    final profile = await apiCall(() async => (await _dio.post<Json>('/me/addresses', data: body)).data!);
    state = AccountState(token: state.token, profile: Profile(profile));
  }

  Future<void> removeAddress(String id) async {
    final profile = await apiCall(() async => (await _dio.delete<Json>('/me/addresses/$id')).data!);
    state = AccountState(token: state.token, profile: Profile(profile));
  }

  Future<void> logout() async {
    final token = state.token;
    await _signOutLocal();
    if (token != null) {
      try {
        await _dio.post<void>('/customer-auth/logout', options: Options(headers: {'x-customer-token': token}));
      } catch (_) {}
    }
  }
}

/// Puntos, premios y movimientos del club.
final loyaltyProvider = FutureProvider.autoDispose<Json?>((ref) async {
  final signedIn = ref.watch(accountProvider.select((a) => a.signedIn));
  if (!signedIn) return null;
  final dio = ref.read(dioProvider);
  return apiCall(() async => (await dio.get<Json>('/me/loyalty')).data!);
});

/// Pedidos de la cuenta (web, app, caja y mesa), el más nuevo primero.
final historyProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final signedIn = ref.watch(accountProvider.select((a) => a.signedIn));
  if (!signedIn) return const [];
  final dio = ref.read(dioProvider);
  return apiCall(() async => [for (final e in (await dio.get<List<dynamic>>('/me/orders')).data ?? const []) e as Json]);
});

/// Premio elegido en Cuenta ("Usar en mi pedido") para aplicarlo al pagar.
final pendingCouponProvider = NotifierProvider<_PendingCoupon, String?>(_PendingCoupon.new);

class _PendingCoupon extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? code) => state = code;
}

/// Lo de un pedido anterior que se puede volver a pedir hoy, con el menú y los precios de hoy.
/// Lo agotado, lo que ya no está o lo que ya no cumple sus opciones se deja fuera.
({int added, int skipped}) reorder(Json entry, MenuData menu, CartController cart) {
  var added = 0;
  var skipped = 0;
  for (final raw in entry['items'] as List? ?? const []) {
    final item = raw as Json;
    final product = menu.byId[item['productId']];
    if (product == null || !product.isAvailable) {
      skipped++;
      continue;
    }
    final options = {for (final g in product.groups) for (final o in g.options) o.id: o};
    final chosen = [for (final o in item['options'] as List? ?? const []) options[(o as Json)['id']]];
    if (chosen.any((o) => o == null || !o.isAvailable)) {
      skipped++;
      continue;
    }
    final picked = chosen.whereType<MenuOption>().toList();
    final ok = product.groups.every((g) {
      final n = picked.where((o) => g.options.any((x) => x.id == o.id)).length;
      return n >= g.minSelect && (g.max == null || n <= g.max!);
    });
    if (!ok) {
      skipped++;
      continue;
    }
    cart.add(product, options: picked, quantity: (item['quantity'] as num? ?? 1).toInt().clamp(1, 99), notes: item['notes'] as String? ?? '');
    added++;
  }
  return (added: added, skipped: skipped);
}

