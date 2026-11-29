import 'dart:async';

import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/i18n.dart';
import '../data/cart.dart';
import '../data/models.dart';
import '../data/providers.dart';
import '../ui/widgets.dart';
import 'cart_sheet.dart';
import 'menu_screen.dart';
import 'shell.dart';
import 'table_pay_screen.dart';

/// Pestaña Inicio: el restaurante, cómo quieres tu pedido, promociones, categorías y lo más pedido.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final configAsync = ref.watch(configProvider);
    final menuAsync = ref.watch(menuProvider);
    final cart = ref.watch(cartProvider);

    return SafeArea(
      bottom: false,
      child: configAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LoadError(message: '$e', retryLabel: context.tr('Reintentar', 'Retry'), onRetry: () => refreshMenu(ref)),
        data: (config) {
          final mode = effectiveMode(cart, config);
          final menu = menuAsync.value;
          final reason = config.reason(context.lang);
          final lang = ref.watch(langProvider);
          return RefreshIndicator(
            onRefresh: () async => refreshMenu(ref),
            child: ListView(padding: const EdgeInsets.only(bottom: 120), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 12, 0),
                child: Row(children: [
                  BrandMark(name: config.name, logoUrl: config.logoUrl, height: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(config.name, style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800), maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(
                        config.isOpenNow ? context.tr('● Abierto ahora', '● Open now') : context.tr('● Cerrado ahora', '● Closed now'),
                        style: TextStyle(color: config.isOpenNow ? t.success : t.muted, fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                    ]),
                  ),
                  TextButton(
                    onPressed: () => ref.read(langProvider.notifier).set(lang == 'es' ? 'en' : 'es'),
                    child: Text(lang == 'es' ? 'EN' : 'ES', semanticsLabel: lang == 'es' ? 'English' : 'Español'),
                  ),
                ]),
              ),
              if (config.modes.length > 1)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
                  child: SegmentedButton<Fulfillment>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: Fulfillment.delivery, icon: const Icon(Icons.delivery_dining_rounded), label: Text(context.tr('Delivery', 'Delivery'))),
                      ButtonSegment(value: Fulfillment.pickup, icon: const Icon(Icons.storefront_rounded), label: Text(context.tr('Recoger', 'Pickup'))),
                    ],
                    selected: {mode},
                    onSelectionChanged: (s) => ref.read(cartProvider.notifier).setMode(s.first),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                child: Text(config.modeInfo(mode, context.lang), style: TextStyle(color: t.muted)),
              ),
              if (reason != null)
                Padding(padding: const EdgeInsets.fromLTRB(18, 12, 18, 0), child: NoticeBar(reason, icon: Icons.schedule_rounded, tone: DmTone.warning)),
              // ¿Estás comiendo aquí? Pagar la cuenta de la mesa con el QR de la tablet o del mesero.
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                child: Material(
                  color: t.surface2,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => openTableScanner(context),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(children: [
                        Icon(Icons.qr_code_scanner_rounded, color: t.primary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(context.tr('¿Estás en el restaurante?', 'Dining in?'), style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text(context.tr('Paga tu mesa escaneando el código QR', 'Pay your table by scanning the QR code'), style: TextStyle(color: t.muted, fontSize: 13)),
                          ]),
                        ),
                        Icon(Icons.chevron_right_rounded, color: t.faint),
                      ]),
                    ),
                  ),
                ),
              ),
              if (menu != null && menu.promotions.isNotEmpty) ...[
                const SizedBox(height: 16),
                PromoCarousel(promotions: menu.promotions),
              ],
              if (menu != null && menu.categories.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 22, 18, 10),
                  child: Text(context.tr('Categorías', 'Categories'), style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                ),
                SizedBox(
                  height: 44,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    itemCount: menu.categories.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, i) {
                      final c = menu.categories[i];
                      return ActionChip(
                        label: Text(c.name),
                        onPressed: () {
                          ref.read(menuCategoryProvider.notifier).select(c.id);
                          ref.read(tabProvider.notifier).go(AppTab.menu);
                        },
                      );
                    },
                  ),
                ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 22, 18, 10),
                child: Text(
                  menu != null && menu.popularIds.isNotEmpty ? context.tr('Lo más pedido', 'Most ordered') : context.tr('Recomendados', 'Recommended'),
                  style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              if (menuAsync.isLoading)
                const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
              else if (menuAsync.hasError)
                LoadError(message: '${menuAsync.error}', retryLabel: context.tr('Reintentar', 'Retry'), onRetry: () => refreshMenu(ref))
              else if (menu != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Column(children: [
                    for (final p in menu.popular)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: ProductRow(product: p, badges: [for (final x in menu.promotionsFor(p)) x.badge], canOrder: config.canOrder),
                      ),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      onPressed: () {
                        ref.read(menuCategoryProvider.notifier).select(null);
                        ref.read(tabProvider.notifier).go(AppTab.menu);
                      },
                      child: Text(context.tr('Ver todo el menú', 'See the full menu')),
                    ),
                  ]),
                ),
            ]),
          );
        },
      ),
    );
  }
}

/// Promociones que pasan solas de derecha a izquierda cada 5 s (y con el dedo o el mouse).
/// Al tocarlas se detienen un momento; los puntos dicen cuál se ve.
class PromoCarousel extends StatefulWidget {
  const PromoCarousel({super.key, required this.promotions});
  final List<Promotion> promotions;

  @override
  State<PromoCarousel> createState() => _PromoCarouselState();
}

class _PromoCarouselState extends State<PromoCarousel> {
  static const _every = Duration(seconds: 5);
  final _controller = PageController(viewportFraction: 0.88);
  Timer? _timer;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _start() {
    _timer?.cancel();
    if (widget.promotions.length < 2) return;
    // Quien pide menos movimiento en el teléfono no ve el carrusel moverse solo.
    if (WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations) return;
    _timer = Timer.periodic(_every, (_) {
      if (!mounted || !_controller.hasClients) return;
      final next = (_page + 1) % widget.promotions.length;
      _controller.animateToPage(next, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final promos = widget.promotions;
    return Column(children: [
      SizedBox(
        height: 132,
        child: Listener(
          // Mientras el cliente lo mueve, no avanza solo; vuelve a avanzar después.
          onPointerDown: (_) => _timer?.cancel(),
          onPointerUp: (_) => _start(),
          onPointerCancel: (_) => _start(),
          child: PageView.builder(
            controller: _controller,
            padEnds: false,
            itemCount: promos.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) {
              final promo = promos[i];
              final first = i == 0;
              return Padding(
                padding: EdgeInsets.only(left: i == 0 ? 18 : 5, right: i == promos.length - 1 ? 18 : 5),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: first ? t.primary : t.surface2, borderRadius: BorderRadius.circular(22)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(context.tr('PROMOCIÓN', 'DEAL'),
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: first ? t.onPrimary.withValues(alpha: 0.8) : t.accentText)),
                    const Spacer(),
                    Text(promo.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: first ? t.onPrimary : t.text, height: 1.1)),
                    if (promo.description?.isNotEmpty == true)
                      Text(promo.description!,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: first ? t.onPrimary.withValues(alpha: 0.85) : t.muted)),
                  ]),
                ),
              );
            },
          ),
        ),
      ),
      if (promos.length > 1) ...[
        const SizedBox(height: 10),
        Semantics(
          label: context.tr('Promoción ${_page + 1} de ${promos.length}', 'Deal ${_page + 1} of ${promos.length}'),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < promos.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _page ? 18 : 7,
                height: 7,
                decoration: BoxDecoration(color: i == _page ? t.primary : t.lineStrong, borderRadius: BorderRadius.circular(4)),
              ),
          ]),
        ),
      ],
    ]);
  }
}
