import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/push.dart';
import '../data/providers.dart';
import '../data/tracking.dart';
import 'orders_screen.dart';

Future<void> openTracking(BuildContext context, String code) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TrackScreen(code: code)));

/// Pedido en vivo: pasos, mapa con el repartidor (en camino), lo que pediste y el total.
class TrackScreen extends ConsumerStatefulWidget {
  const TrackScreen({super.key, required this.code});
  final String code;

  @override
  ConsumerState<TrackScreen> createState() => _TrackScreenState();
}

class _TrackScreenState extends ConsumerState<TrackScreen> {
  final _map = MapController();
  bool _fitted = false;

  @override
  void initState() {
    super.initState();
    // Si el cliente todavía no dio permiso, se le pide aquí (una sola vez lo pregunta el teléfono).
    WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(pushProvider).watch(widget.code));
  }

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final track = ref.watch(trackProvider(widget.code));
    final config = ref.watch(configProvider).value;
    final o = track.order;

    if (o == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    }

    final stage = o['stage'] as String? ?? 'received';
    final delivery = o['fulfillmentType'] == 'DELIVERY';
    final number = o['number'];
    final dest = o['destination'] as Json?;
    final destPoint = dest == null ? null : LatLng((dest['lat'] as num).toDouble(), (dest['lng'] as num).toDouble());
    final driverPoint = track.driver == null ? null : LatLng(track.driver!.lat, track.driver!.lng);
    final showMap = delivery && (destPoint != null || driverPoint != null) && stage != 'completed' && stage != 'cancelled';
    final driver = o['driver'] as Json?;
    final totals = o['totals'] as Json? ?? const {};

    final steps = delivery
        ? [('received', context.tr('Recibido', 'Received')), ('preparing', context.tr('En cocina', 'Cooking')), ('on_the_way', context.tr('En camino', 'On the way')), ('completed', context.tr('Entregado', 'Delivered'))]
        : [('received', context.tr('Recibido', 'Received')), ('preparing', context.tr('En cocina', 'Cooking')), ('ready', context.tr('Listo', 'Ready')), ('completed', context.tr('Recogido', 'Picked up'))];
    const order = ['scheduled', 'awaiting_payment', 'received', 'preparing', 'ready', 'on_the_way', 'completed'];
    final at = order.indexOf(stage);
    bool reached(String s) => at >= order.indexOf(s) || (s == 'on_the_way' && stage == 'completed');

    final title = switch (stage) {
      'scheduled' => context.tr('Pedido programado', 'Scheduled order'),
      'awaiting_payment' => context.tr('Esperando el pago', 'Awaiting payment'),
      'received' => context.tr('Recibimos tu pedido', 'We got your order'),
      'preparing' => context.tr('Lo estamos preparando', 'We are preparing it'),
      'ready' => delivery ? context.tr('Listo, sale en un momento', 'Ready, leaving shortly') : context.tr('¡Listo para recoger!', 'Ready for pickup!'),
      'on_the_way' => context.tr('Va en camino', 'On the way'),
      'completed' => delivery ? context.tr('¡Entregado!', 'Delivered!') : context.tr('¡Recogido!', 'Picked up!'),
      _ => context.tr('Pedido cancelado', 'Order cancelled'),
    };
    final eta = _eta(context, o);

    // Encuadra el mapa una vez con el repartidor y el destino.
    if (showMap && !_fitted && destPoint != null && driverPoint != null) {
      _fitted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          _map.fitCamera(CameraFit.coordinates(coordinates: [destPoint, driverPoint], padding: const EdgeInsets.all(56)));
        } catch (_) {}
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Pedido #$number', 'Order #$number')),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: DmPill(track.live ? context.tr('En vivo', 'Live') : context.tr('Conectando…', 'Connecting…'), tone: track.live ? DmTone.success : DmTone.neutral),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(trackProvider(widget.code).notifier).refresh(),
        child: ListView(padding: EdgeInsets.zero, children: [
          if (showMap)
            SizedBox(
              height: 300,
              child: FlutterMap(
                mapController: _map,
                options: MapOptions(initialCenter: driverPoint ?? destPoint!, initialZoom: 14.5, interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate)),
                children: [
                  TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.devepmax.emenu.customer'),
                  MarkerLayer(markers: [
                    if (destPoint != null)
                      Marker(point: destPoint, width: 40, height: 40, child: Icon(Icons.home_rounded, color: t.primary, size: 34)),
                    if (driverPoint != null)
                      Marker(
                        point: driverPoint,
                        width: 44,
                        height: 44,
                        child: Container(
                          decoration: BoxDecoration(color: t.primary, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
                          child: Icon(Icons.delivery_dining_rounded, color: t.onPrimary, size: 24),
                        ),
                      ),
                  ]),
                  const RichAttributionWidget(attributions: [TextSourceAttribution('OpenStreetMap')]),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              if (eta != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(eta, style: TextStyle(color: t.muted))),
              if (stage != 'cancelled') ...[
                const SizedBox(height: 16),
                Semantics(
                  label: context.tr('Estado: $title', 'Status: $title'),
                  child: Row(children: [
                    for (var i = 0; i < steps.length; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Container(height: 6, decoration: BoxDecoration(color: reached(steps[i].$1) ? t.primary : t.surface3, borderRadius: BorderRadius.circular(3))),
                          const SizedBox(height: 6),
                          Text(steps[i].$2, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: reached(steps[i].$1) ? t.text : t.faint)),
                        ]),
                      ),
                    ],
                  ]),
                ),
              ],
              if (driver != null) ...[
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: t.surface2, borderRadius: BorderRadius.circular(18)),
                  child: Row(children: [
                    CircleAvatar(backgroundColor: t.surface3, child: Text('${driver['firstName'] ?? '?'}'.characters.first, style: TextStyle(color: t.text, fontWeight: FontWeight.w800))),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${driver['firstName'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text([context.tr('Tu repartidor', 'Your driver'), if (driver['vehicle'] != null) '${driver['vehicle']}'].join(' · '), style: TextStyle(color: t.muted, fontSize: 13)),
                      ]),
                    ),
                    if (driver['phone'] != null)
                      FilledButton.tonalIcon(
                        onPressed: () => launchUrl(Uri(scheme: 'tel', path: '${driver['phone']}')),
                        icon: const Icon(Icons.call_rounded),
                        label: Text(context.tr('Llamar', 'Call')),
                      ),
                  ]),
                ),
              ],
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(border: Border.all(color: t.line), borderRadius: BorderRadius.circular(18)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final i in o['items'] as List? ?? const [])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: [
                        Expanded(child: Text('${(i as Json)['quantity']}× ${i['name']}')),
                        Text(formatMoney(parseMoney(i['lineTotal']))),
                      ]),
                    ),
                  Divider(color: t.line, height: 18),
                  Row(children: [
                    Expanded(child: Text('Total', style: TextStyle(fontWeight: FontWeight.w800, color: t.text))),
                    Text(formatMoney(parseMoney(totals['total'])), style: const TextStyle(fontWeight: FontWeight.w800)),
                  ]),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(totals['paid'] == true ? context.tr('Pagado', 'Paid') : context.tr('Pagas al recoger', 'Pay at pickup'),
                        style: TextStyle(color: totals['paid'] == true ? t.success : t.muted, fontSize: 13, fontWeight: FontWeight.w700)),
                  ),
                ]),
              ),
              if (config?.phone != null) ...[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: () => launchUrl(Uri(scheme: 'tel', path: config!.phone)),
                  icon: const Icon(Icons.storefront_rounded),
                  label: Text(context.tr('Llamar al restaurante', 'Call the restaurant')),
                ),
              ],
              const SizedBox(height: 8),
              Text(stageLabel(stage, context.lang), textAlign: TextAlign.center, style: TextStyle(color: t.faint, fontSize: 12)),
            ]),
          ),
        ]),
      ),
    );
  }

  String? _eta(BuildContext context, Json o) {
    DateTime? parse(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
    String hm(DateTime d) => '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'a. m.' : 'p. m.'}';
    final stage = o['stage'];
    if (stage == 'scheduled') {
      final s = parse(o['scheduledFor']);
      return s == null ? null : context.tr('Para el ${s.day}/${s.month} a las ${hm(s)}', 'For ${s.month}/${s.day} at ${hm(s)}');
    }
    if (stage == 'completed' || stage == 'cancelled') return null;
    final ready = parse(o['estimatedReadyAt']);
    if (ready == null) return null;
    return o['fulfillmentType'] == 'DELIVERY'
        ? context.tr('Sale de la cocina cerca de las ${hm(ready)}', 'Leaves the kitchen around ${hm(ready)}')
        : context.tr('Listo cerca de las ${hm(ready)}', 'Ready around ${hm(ready)}');
  }
}
