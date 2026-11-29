import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/i18n.dart';
import '../data/models.dart';
import '../data/providers.dart';
import 'menu_screen.dart';
import 'shell.dart';

void openAbout(BuildContext context) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AboutScreen()));
}

const _dayNames = ['Domingo', 'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado'];
const _dayNamesEn = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const _socialNames = {'instagram': 'Instagram', 'facebook': 'Facebook', 'tiktok': 'TikTok', 'youtube': 'YouTube', 'x': 'X'};

int _minutes(String hhmm) {
  final parts = hhmm.split(':');
  return (int.tryParse(parts.first) ?? 0) * 60 + (parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0);
}

/// "22:30" → "10:30 p. m." (o "10:30 PM").
String prettyTime(String hhmm, String lang) {
  final m = _minutes(hhmm);
  final h = m ~/ 60 % 24;
  final min = m % 60;
  final suffix = lang == 'en' ? (h < 12 ? 'AM' : 'PM') : (h < 12 ? 'a. m.' : 'p. m.');
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12${min > 0 ? ':${min.toString().padLeft(2, '0')}' : ''} $suffix';
}

/// Hoy en el teléfono del cliente (0 = domingo). El cliente está cerca del restaurante.
int get _today => DateTime.now().weekday % 7;

/// "Abierto ahora · cierra 10 p. m." o "Cerrado ahora".
String openLabel(RestaurantConfig config, String lang) {
  String t(String es, String en) => lang == 'en' ? en : es;
  if (!config.isOpenNow) return t('Cerrado ahora', 'Closed now');
  final now = DateTime.now();
  final minute = now.hour * 60 + now.minute;
  final today = _today;
  for (final w in config.openingHours) {
    final o = _minutes(w.opensAt);
    final c = _minutes(w.closesAt);
    final inside = c > o
        ? w.dayOfWeek == today && minute >= o && minute < c
        : (w.dayOfWeek == today && minute >= o) || ((w.dayOfWeek + 1) % 7 == today && minute < c);
    if (inside) return t('Abierto ahora · cierra ${prettyTime(w.closesAt, lang)}', 'Open now · closes ${prettyTime(w.closesAt, lang)}');
  }
  return t('Abierto ahora', 'Open now');
}

/// Conócenos: historia, galería, horario, ubicación y redes (Staff → Página web y Ajustes).
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final lang = context.lang;
    final config = ref.watch(configProvider).value;
    if (config == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final about = config.about(lang);
    final hours = config.openingHours;
    final lat = config.lat;
    final lng = config.lng;
    final address = config.addressText;
    final open = config.isOpenNow;

    Widget heading(String label) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 10),
          child: Semantics(header: true, child: Text(label, style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
        );

    Future<void> directions() async {
      final Uri uri;
      if (lat != null && lng != null) {
        uri = defaultTargetPlatform == TargetPlatform.iOS
            ? Uri.parse('https://maps.apple.com/?daddr=$lat,$lng')
            : Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng');
      } else {
        uri = Uri.parse('https://www.google.com/maps/dir/?api=1&destination=${Uri.encodeComponent('${config.name} ${address ?? ''}')}');
      }
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }

    return Scaffold(
      body: CustomScrollView(slivers: [
        SliverAppBar(
          pinned: true,
          expandedHeight: 280,
          backgroundColor: t.bg,
          foregroundColor: Colors.white,
          leading: Padding(
            padding: const EdgeInsets.all(6),
            child: IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: Colors.black45, foregroundColor: Colors.white),
              tooltip: context.tr('Volver', 'Back'),
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          flexibleSpace: FlexibleSpaceBar(
            background: Stack(fit: StackFit.expand, children: [
              if (about.heroImageUrl != null)
                Image.network(about.heroImageUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => ColoredBox(color: t.surface3))
              else
                ColoredBox(color: t.surface3),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.center, colors: [t.bg, t.bg.withValues(alpha: 0)]),
                ),
              ),
              Positioned(
                left: 20,
                right: 20,
                bottom: 16,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(context.tr('CONÓCENOS', 'ABOUT US'), style: TextStyle(color: t.accentText, fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 4),
                  Text(
                    about.heroTitle ?? config.name,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: t.text, height: 1.05),
                  ),
                ]),
              ),
            ]),
          ),
        ),
        SliverList.list(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: DmPill(openLabel(config, lang), tone: open ? DmTone.success : DmTone.neutral, icon: Icons.schedule_rounded),
            ),
          ),

          // Nuestra historia
          if (about.aboutText != null || about.quote != null) ...[
            heading(about.aboutTitle ?? context.tr('Nuestra historia', 'Our story')),
            if (about.aboutText != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(about.aboutText!, style: TextStyle(color: t.muted, fontSize: 15, height: 1.55)),
              ),
            if (about.quote != null)
              Container(
                margin: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(16)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('“${about.quote}”', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.35)),
                  if (about.quoteAuthor != null) ...[
                    const SizedBox(height: 6),
                    Text('— ${about.quoteAuthor}', style: TextStyle(color: t.muted, fontSize: 13)),
                  ],
                ]),
              ),
          ],

          // Galería
          if (about.gallery.isNotEmpty) ...[
            heading(context.tr('Galería', 'Gallery')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 4 / 3),
                itemCount: about.gallery.length,
                itemBuilder: (context, i) => Semantics(
                  button: true,
                  label: context.tr('Ver foto ${i + 1} de ${about.gallery.length}', 'View photo ${i + 1} of ${about.gallery.length}'),
                  excludeSemantics: true,
                  child: Material(
                    color: t.surface3,
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _openPhotos(context, about.gallery, i),
                      child: Image.network(about.gallery[i], fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                    ),
                  ),
                ),
              ),
            ),
          ],

          // Horario
          if (hours.isNotEmpty) ...[
            heading(context.tr('Horario', 'Hours')),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 20),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(18)),
              child: Column(children: [
                // Lunes primero, domingo al final.
                for (final d in const [1, 2, 3, 4, 5, 6, 0])
                  _HoursRow(
                    day: lang == 'en' ? _dayNamesEn[d] : _dayNames[d],
                    today: d == _today,
                    hours: () {
                      final list = hours.where((w) => w.dayOfWeek == d).toList()..sort((a, b) => _minutes(a.opensAt) - _minutes(b.opensAt));
                      if (list.isEmpty) return context.tr('Cerrado', 'Closed');
                      return list.map((w) => '${prettyTime(w.opensAt, lang)} – ${prettyTime(w.closesAt, lang)}').join('\n');
                    }(),
                    last: d == 0,
                  ),
              ]),
            ),
          ],

          // Ubicación
          if (address != null || (lat != null && lng != null) || config.phone != null) ...[
            heading(context.tr('Ubicación', 'Location')),
            if (lat != null && lng != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: SizedBox(
                    height: 180,
                    child: Semantics(
                      label: context.tr('Mapa con la ubicación del restaurante', 'Map with the restaurant location'),
                      child: FlutterMap(
                        options: MapOptions(
                          initialCenter: LatLng(lat, lng),
                          initialZoom: 15.5,
                          interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
                        ),
                        children: [
                          TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.devepmax.emenu.customer'),
                          MarkerLayer(markers: [
                            Marker(
                              point: LatLng(lat, lng),
                              width: 44,
                              height: 44,
                              child: Container(
                                decoration: BoxDecoration(color: t.primary, shape: BoxShape.circle, border: Border.all(color: t.bg, width: 4)),
                                child: Icon(Icons.storefront_rounded, color: t.onPrimary, size: 20),
                              ),
                            ),
                          ]),
                          const SimpleAttributionWidget(source: Text('OpenStreetMap')),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (address != null)
              Padding(padding: const EdgeInsets.fromLTRB(20, 10, 20, 0), child: Text(address, style: TextStyle(color: t.muted, fontSize: 14.5))),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Row(children: [
                if (address != null || (lat != null && lng != null))
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      onPressed: directions,
                      icon: const Icon(Icons.directions_rounded),
                      label: Text(context.tr('Cómo llegar', 'Directions')),
                    ),
                  ),
                if (config.phone != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      onPressed: () => launchUrl(Uri(scheme: 'tel', path: config.phone)),
                      icon: const Icon(Icons.call_rounded),
                      label: Text(context.tr('Llamar', 'Call')),
                    ),
                  ),
                ],
              ]),
            ),
          ],

          // Redes
          if (about.social.isNotEmpty) ...[
            heading(context.tr('Síguenos', 'Follow us')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final e in about.social.entries)
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: () => launchUrl(Uri.parse(e.value), mode: LaunchMode.externalApplication),
                    child: Text(_socialNames[e.key] ?? e.key),
                  ),
              ]),
            ),
          ],

          Padding(
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 40),
            child: FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), backgroundColor: t.text, foregroundColor: t.bg),
              onPressed: () {
                ref.read(menuCategoryProvider.notifier).select(null);
                ref.read(tabProvider.notifier).go(AppTab.menu);
                Navigator.pop(context);
              },
              child: Text(context.tr('Ver el menú', 'See the menu')),
            ),
          ),
        ]),
      ]),
    );
  }
}

class _HoursRow extends StatelessWidget {
  const _HoursRow({required this.day, required this.hours, required this.today, required this.last});
  final String day;
  final String hours;
  final bool today;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final style = TextStyle(color: today ? t.primaryText : t.muted, fontWeight: today ? FontWeight.w800 : FontWeight.w500, fontSize: 14.5);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: t.line))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Text(today ? '$day ${context.tr('(hoy)', '(today)')}' : day, style: style)),
        Text(hours, textAlign: TextAlign.right, style: style),
      ]),
    );
  }
}

/// Fotos de la galería en grande; se deslizan con el dedo.
void _openPhotos(BuildContext context, List<String> photos, int start) {
  Navigator.of(context).push(PageRouteBuilder<void>(
    opaque: false,
    barrierColor: Colors.black,
    pageBuilder: (context, _, __) => _PhotoViewer(photos: photos, start: start),
    transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: child),
  ));
}

class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({required this.photos, required this.start});
  final List<String> photos;
  final int start;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final _controller = PageController(initialPage: widget.start);
  late int _page = widget.start;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        PageView.builder(
          controller: _controller,
          itemCount: widget.photos.length,
          onPageChanged: (i) => setState(() => _page = i),
          itemBuilder: (context, i) => InteractiveViewer(
            child: Center(child: Image.network(widget.photos[i], fit: BoxFit.contain)),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: Colors.white24, foregroundColor: Colors.white),
                tooltip: context.tr('Cerrar', 'Close'),
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text('${_page + 1} / ${widget.photos.length}', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
            ),
          ),
        ),
      ]),
    );
  }
}
