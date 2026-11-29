import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../app/config.dart';
import '../core/api.dart';

/// Lo que se ve de un pedido en vivo: el pedido público y, en camino, dónde va el repartidor.
class TrackState {
  const TrackState({this.order, this.driver, this.live = false});
  final Json? order;
  final ({double lat, double lng})? driver;
  final bool live;

  TrackState copyWith({Json? order, ({double lat, double lng})? driver, bool? live}) =>
      TrackState(order: order ?? this.order, driver: driver ?? this.driver, live: live ?? this.live);
}

String get _origin {
  final uri = Uri.parse(AppConfig.apiBaseUrl);
  return uri.replace(path: '', query: null).toString().replaceAll(RegExp(r'/$'), '');
}

double? _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v');

/// Seguimiento en vivo por código: primero se pide el pedido y luego llegan los cambios por
/// Socket.IO (entra solo a la sala de su pedido; sin datos privados).
final trackProvider = NotifierProvider.autoDispose.family<TrackController, TrackState, String>(TrackController.new);

class TrackController extends Notifier<TrackState> {
  TrackController(this.code);
  final String code;
  io.Socket? _socket;

  @override
  TrackState build() {
    ref.onDispose(() {
      _socket?.dispose();
      _socket = null;
    });
    Future.microtask(_start);
    return const TrackState();
  }

  void _apply(Json order) {
    final loc = order['driverLocation'] as Json?;
    final lat = _num(loc?['lat']);
    final lng = _num(loc?['lng']);
    state = TrackState(order: order, driver: lat != null && lng != null ? (lat: lat, lng: lng) : (order['stage'] == 'on_the_way' ? state.driver : null), live: state.live);
  }

  Future<void> refresh() async {
    try {
      final dio = ref.read(dioProvider);
      _apply(await apiCall(() async => (await dio.get<Json>('/online/orders/$code')).data!));
    } catch (_) {
      // sin red: se queda lo último que se vio
    }
  }

  Future<void> _start() async {
    await refresh();
    final socket = io.io(
      _origin,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .setPath('/socket.io')
          .setAuth({'track': code})
          .enableReconnection()
          .setReconnectionDelay(1000)
          .setReconnectionDelayMax(8000)
          .disableAutoConnect()
          .enableForceNew()
          .build(),
    );
    _socket = socket;
    socket.onConnect((_) {
      state = state.copyWith(live: true);
      // Al reconectar se vuelve a pedir: pudo haber cambios mientras no había red.
      unawaited(refresh());
    });
    socket.onDisconnect((_) => state = state.copyWith(live: false));
    socket.onConnectError((_) => state = state.copyWith(live: false));
    socket.on('order.public', (data) {
      if (data is Map) _apply(Map<String, dynamic>.from(data));
    });
    socket.on('driver.location', (data) {
      if (data is! Map) return;
      final lat = _num(data['lat']);
      final lng = _num(data['lng']);
      if (lat != null && lng != null) state = state.copyWith(driver: (lat: lat, lng: lng));
    });
    socket.connect();
  }
}
