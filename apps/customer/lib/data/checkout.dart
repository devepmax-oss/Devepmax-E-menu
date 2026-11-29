import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api.dart';
import 'models.dart';

/// Datos del cliente para no escribirlos cada vez. Es su propio teléfono: se guardan en él.
class CustomerInfo {
  const CustomerInfo({
    this.name = '',
    this.phone = '',
    this.email = '',
    this.street = '',
    this.city = '',
    this.state = '',
    this.zipCode = '',
    this.instructions = '',
  });
  final String name, phone, email, street, city, state, zipCode, instructions;

  Json toJson() => {
        'name': name,
        'phone': phone,
        'email': email,
        'street': street,
        'city': city,
        'state': state,
        'zipCode': zipCode,
        'instructions': instructions,
      };

  factory CustomerInfo.fromJson(Json j) => CustomerInfo(
        name: j['name'] as String? ?? '',
        phone: j['phone'] as String? ?? '',
        email: j['email'] as String? ?? '',
        street: j['street'] as String? ?? '',
        city: j['city'] as String? ?? '',
        state: j['state'] as String? ?? '',
        zipCode: j['zipCode'] as String? ?? '',
        instructions: j['instructions'] as String? ?? '',
      );
}

const _customerKey = 'dm-customer-v1';

Future<CustomerInfo> loadCustomerInfo() async {
  try {
    final raw = (await SharedPreferences.getInstance()).getString(_customerKey);
    return raw == null ? const CustomerInfo() : CustomerInfo.fromJson(jsonDecode(raw) as Json);
  } catch (_) {
    return const CustomerInfo();
  }
}

Future<void> saveCustomerInfo(CustomerInfo info) async =>
    (await SharedPreferences.getInstance()).setString(_customerKey, jsonEncode(info.toJson()));

/// Una hora para programar el pedido.
typedef Slot = ({String time, String at});

class ScheduleSlots {
  const ScheduleSlots({required this.enabled, required this.asap, required this.days});
  final bool enabled;
  final bool asap;
  final List<({String day, List<Slot> times})> days;

  factory ScheduleSlots.fromJson(Json j) => ScheduleSlots(
        enabled: j['enabled'] as bool? ?? false,
        asap: j['asap'] as bool? ?? true,
        days: [
          for (final d in j['days'] as List? ?? const [])
            (
              day: (d as Json)['day'] as String? ?? '',
              times: [for (final s in d['times'] as List? ?? const []) (time: (s as Json)['time'] as String, at: s['at'] as String)],
            ),
        ],
      );
}

final slotsProvider = FutureProvider.autoDispose.family<ScheduleSlots, Fulfillment>((ref, mode) async {
  final dio = ref.watch(dioProvider);
  return ScheduleSlots.fromJson(await apiCall(() async => (await dio.get<Json>('/online/slots', queryParameters: {'fulfillmentType': mode.api})).data!));
});

/// Un pedido creado: lo que se ve en el seguimiento y, si se paga con tarjeta, el cobro de Stripe.
class PlacedOrder {
  const PlacedOrder({required this.code, required this.number, required this.order, this.clientSecret, this.publishableKey});
  final String code;
  final int number;
  final Json order;
  final String? clientSecret;
  final String? publishableKey;

  bool get needsPayment => clientSecret != null;
}

String newRequestId() {
  final r = Random.secure();
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  return List.generate(24, (_) => chars[r.nextInt(chars.length)]).join();
}

Future<PlacedOrder> placeOrder(Dio dio, Json body) async {
  final data = await apiCall(() async => (await dio.post<Json>('/online/orders', data: body)).data!);
  final order = data['order'] as Json;
  final payment = data['payment'] as Json?;
  return PlacedOrder(
    code: order['publicCode'] as String,
    number: (order['number'] as num).toInt(),
    order: order,
    clientSecret: payment?['clientSecret'] as String?,
    publishableKey: payment?['publishableKey'] as String?,
  );
}

/// Después de pagar: el servidor consulta el cobro y, si está pagado, el pedido pasa a cocina.
Future<Json> confirmPayment(Dio dio, String code) async {
  return apiCall(() async => (await dio.post<Json>('/online/orders/$code/confirm-payment')).data!);
}

/// Los pedidos hechos desde este teléfono (solo el código, para seguirlos). El más nuevo primero.
final myOrdersProvider = NotifierProvider<MyOrders, List<({String code, int number, DateTime at})>>(MyOrders.new);

class MyOrders extends Notifier<List<({String code, int number, DateTime at})>> {
  static const _key = 'dm-my-orders-v1';
  static const _max = 20;

  @override
  List<({String code, int number, DateTime at})> build() {
    _restore();
    return const [];
  }

  Future<void> _restore() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return;
      state = [
        for (final e in jsonDecode(raw) as List)
          (code: (e as Json)['code'] as String, number: (e['number'] as num).toInt(), at: DateTime.parse(e['at'] as String)),
      ];
    } catch (_) {
      // se descarta lo que no se entiende
    }
  }

  Future<void> add(String code, int number) async {
    state = [(code: code, number: number, at: DateTime.now()), ...state.where((o) => o.code != code)].take(_max).toList();
    await (await SharedPreferences.getInstance())
        .setString(_key, jsonEncode([for (final o in state) {'code': o.code, 'number': o.number, 'at': o.at.toIso8601String()}]));
  }
}

/// Cotización del pago (con propina y cupón). La clave es el JSON de lo que se pregunta.
final checkoutQuoteProvider = FutureProvider.autoDispose.family<Quote, String>((ref, key) async {
  final j = jsonDecode(key) as Json;
  var cancelled = false;
  ref.onDispose(() => cancelled = true);
  await Future<void>.delayed(const Duration(milliseconds: 300));
  if (cancelled) throw StateError('cancelado');
  final dio = ref.read(dioProvider);
  return Quote.fromJson(await apiCall(() async => (await dio.post<Json>('/online/quote', data: j)).data!));
});
