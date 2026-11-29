import 'dart:async';

import 'package:collection/collection.dart';
import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/widgets.dart';
import '../table/service_actions.dart';
import '../table/table_data.dart';
import 'cart.dart';
import 'cart_panel.dart';
import 'menu_data.dart';
import 'product_sheet.dart';
import '../../core/i18n.dart';

/// El menú de la mesa. En tablet horizontal: categorías a la izquierda, platos al centro y el
/// pedido a la derecha. En pantallas angostas, categorías arriba y el pedido en una barra abajo.
class MenuScreen extends ConsumerStatefulWidget {
  const MenuScreen({super.key});

  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends ConsumerState<MenuScreen> {
  String? _categoryId;
  final _grid = ScrollController();

  @override
  void dispose() {
    _grid.dispose();
    super.dispose();
  }

  void _select(String id) {
    setState(() => _categoryId = id);
    if (_grid.hasClients) _grid.jumpTo(0);
  }

  Future<void> _open(MenuCategory category, MenuProduct product, MenuData menu) async {
    final added = await showProductSheet(context, product, menu.promotionsFor(category, product));
    if (added == true && mounted) showMessage(context, context.tr('${product.name} agregado a tu pedido', '${product.name} added to your order'));
  }

  /// Tocar un banner: abre el plato, la categoría o lo que cubre la promoción.
  void _openSlide(CarouselSlide slide, MenuData menu) {
    void openProduct(String? id) {
      for (final c in menu.categories) {
        final p = c.products.firstWhereOrNull((x) => x.id == id);
        if (p != null) {
          if (p.isAvailable) _open(c, p, menu);
          return;
        }
      }
    }

    void openCategory(String? id) {
      if (id != null && menu.categories.any((c) => c.id == id)) _select(id);
    }

    switch (slide.linkType) {
      case 'PRODUCT':
        openProduct(slide.linkId);
      case 'CATEGORY':
        openCategory(slide.linkId);
      case 'PROMOTION':
        final promo = menu.promotions.firstWhereOrNull((p) => p.id == slide.linkId);
        if (promo == null) return;
        if (promo.productIds.length == 1 && promo.categoryIds.isEmpty) {
          openProduct(promo.productIds.first);
        } else {
          openCategory(promo.categoryIds.firstWhereOrNull((id) => menu.categories.any((c) => c.id == id)));
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final menu = ref.watch(menuProvider);
    final wide = MediaQuery.sizeOf(context).width >= 1000;

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: menu.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => _Problem(message: '$error', onRetry: () => ref.read(menuProvider.notifier).reload()),
          data: (data) {
            if (data.categories.isEmpty) {
              return _Problem(message: context.tr('El menú todavía no tiene platos para mesa.', 'The menu has no dishes yet.'));
            }
            final category = data.categories.firstWhereOrNull((c) => c.id == _categoryId) ?? data.categories.first;
            final grid = _ProductGrid(
              controller: _grid,
              category: category,
              menu: data,
              onOpen: (p) => _open(category, p, data),
              onSlide: (s) => _openSlide(s, data),
              wide: wide,
            );
            if (wide) {
              return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _CategoryRail(categories: data.categories, selected: category.id, onSelect: _select),
                Expanded(child: grid),
                Container(
                  // El pedido crece con la pantalla (tablets de 10" a pantallas muy grandes).
                  width: MediaQuery.sizeOf(context).width >= 1600 ? 460 : (MediaQuery.sizeOf(context).width >= 1200 ? 400 : 360),
                  decoration: BoxDecoration(color: t.surface, border: Border(left: BorderSide(color: t.line))),
                  child: const CartPanel(),
                ),
              ]);
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _TopBar(categories: data.categories, selected: category.id, onSelect: _select),
              Expanded(child: grid),
              const _CartBar(),
            ]);
          },
        ),
      ),
    );
  }
}

// ───────────────────────── Categorías ─────────────────────────

class _CategoryRail extends ConsumerWidget {
  const _CategoryRail({required this.categories, required this.selected, required this.onSelect});
  final List<MenuCategory> categories;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final table = ref.watch(tableProvider).value;
    final screen = MediaQuery.sizeOf(context).width;
    return Container(
      width: screen >= 1600 ? 300 : (screen >= 1200 ? 260 : 230),
      decoration: BoxDecoration(color: t.rail, border: Border(right: BorderSide(color: t.line))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Padding(padding: EdgeInsets.fromLTRB(20, 24, 20, 8), child: Center(child: StaffLogo(height: 64))),
        if (table?.label != null) Center(child: DmPill('${context.tr('Mesa', 'Table')} ${table!.label}', tone: DmTone.accent, icon: Icons.table_restaurant_rounded)),
        const SizedBox(height: 12),
        const Center(child: LanguageToggle(compact: true)),
        const SizedBox(height: 16),
        Expanded(
          child: ListView(padding: const EdgeInsets.symmetric(horizontal: 12), children: [
            for (final c in categories)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _CategoryTile(category: c, selected: c.id == selected, onTap: () => onSelect(c.id)),
              ),
          ]),
        ),
        const Padding(padding: EdgeInsets.fromLTRB(12, 8, 12, 16), child: ServiceActions()),
      ]),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.category, required this.selected, required this.onTap});
  final MenuCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    return Material(
      color: selected ? t.primary : Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 44,
                height: 44,
                child: ProductPhoto(url: category.imageUrl ?? category.products.firstOrNull?.imageUrl, iconSize: 20),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                category.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: selected ? t.onPrimary : t.text,
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.categories, required this.selected, required this.onSelect});
  final List<MenuCategory> categories;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final table = ref.watch(tableProvider).value;
    return Container(
      color: t.rail,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const StaffLogo(height: 40),
          const SizedBox(width: 12),
          if (table?.label != null) DmPill('${context.tr('Mesa', 'Table')} ${table!.label}', tone: DmTone.accent),
          const SizedBox(width: 8),
          const LanguageToggle(compact: true),
          const SizedBox(width: 12),
          const Expanded(child: ServiceActions(vertical: false, compact: true)),
        ]),
        const SizedBox(height: 10),
        SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final c in categories)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(c.name),
                  selected: c.id == selected,
                  showCheckmark: false,
                  onSelected: (_) => onSelect(c.id),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}

// ───────────────────────── Platos ─────────────────────────

class _ProductGrid extends StatelessWidget {
  const _ProductGrid({required this.controller, required this.category, required this.menu, required this.onOpen, required this.onSlide, required this.wide});
  final ScrollController controller;
  final MenuCategory category;
  final MenuData menu;
  final ValueChanged<MenuProduct> onOpen;
  final ValueChanged<CarouselSlide> onSlide;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final t = BrandTokens.of(context);
    return CustomScrollView(controller: controller, slivers: [
      if (menu.slides.isNotEmpty)
        SliverPadding(
          padding: EdgeInsets.fromLTRB(wide ? 28 : 16, wide ? 24 : 12, wide ? 28 : 16, 0),
          sliver: SliverToBoxAdapter(child: _BannerStrip(slides: menu.slides, onTap: onSlide, height: wide ? 170 : 140)),
        ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(wide ? 28 : 16, wide ? 28 : 16, wide ? 28 : 16, 8),
        sliver: SliverToBoxAdapter(
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: Text(category.name, style: text.displaySmall)),
            Text('${category.products.length} ${category.products.length == 1 ? context.tr('plato', 'dish') : context.tr('platos', 'dishes')}', style: TextStyle(color: t.muted)),
          ]),
        ),
      ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(wide ? 28 : 16, 12, wide ? 28 : 16, 28),
        sliver: SliverGrid(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 300,
            mainAxisSpacing: 18,
            crossAxisSpacing: 18,
            childAspectRatio: 0.74,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, i) {
              final p = category.products[i];
              return _ProductCard(product: p, promotions: menu.promotionsFor(category, p), onTap: () => onOpen(p));
            },
            childCount: category.products.length,
          ),
        ),
      ),
    ]);
  }
}

class _ProductCard extends ConsumerWidget {
  const _ProductCard({required this.product, required this.promotions, required this.onTap});
  final MenuProduct product;
  final List<Promotion> promotions;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final inCart = ref.watch(cartProvider).where((l) => l.product.id == product.id).fold<int>(0, (s, l) => s + l.quantity);
    final soldOut = !product.isAvailable;

    return Material(
      color: t.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: inCart > 0 ? t.primary : t.line, width: inCart > 0 ? 2 : 1),
      ),
      child: InkWell(
        onTap: soldOut ? null : onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            flex: 11,
            child: Stack(fit: StackFit.expand, children: [
              ColorFiltered(
                colorFilter: soldOut
                    ? const ColorFilter.matrix([0.33, 0.33, 0.33, 0, 0, 0.33, 0.33, 0.33, 0, 0, 0.33, 0.33, 0.33, 0, 0, 0, 0, 0, 1, 0])
                    : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
                child: ProductPhoto(url: product.imageUrl),
              ),
              if (promotions.isNotEmpty && !soldOut)
                Positioned(left: 10, top: 10, child: DmPill(promotions.first.badge, tone: DmTone.accent)),
              if (soldOut)
                Container(
                  color: Colors.black45,
                  alignment: Alignment.center,
                  child: DmPill(context.tr('Agotado', 'Sold out'), tone: DmTone.danger),
                ),
              if (inCart > 0)
                Positioned(
                  right: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(color: t.primary, borderRadius: BorderRadius.circular(99)),
                    child: Text(context.tr('$inCart en tu pedido', '$inCart in your order'),
                        style: TextStyle(color: t.onPrimary, fontWeight: FontWeight.w800, fontSize: 12.5)),
                  ),
                ),
            ]),
          ),
          Expanded(
            flex: 9,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(product.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.titleMedium),
                const SizedBox(height: 4),
                if (product.description != null)
                  Expanded(
                    child: Text(product.description!,
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.muted, fontSize: 13.5)),
                  )
                else
                  const Spacer(),
                Row(children: [
                  Expanded(
                    child: Text(formatMoney(product.price),
                        style: text.titleLarge?.copyWith(color: soldOut ? t.faint : t.accentText)),
                  ),
                  if (!soldOut)
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: t.primary, shape: BoxShape.circle),
                      child: Icon(Icons.add_rounded, color: t.onPrimary),
                    ),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

// ───────────────────────── Pantalla angosta ─────────────────────────

class _CartBar extends ConsumerWidget {
  const _CartBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final lines = ref.watch(cartProvider);
    final count = lines.fold<int>(0, (s, l) => s + l.quantity);
    final total = lines.fold<double>(0, (s, l) => s + l.total);
    final hasOrders = ref.watch(tableProvider).value?.session?.orders.isNotEmpty ?? false;
    if (count == 0 && !hasOrders) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: BoxDecoration(color: t.surface, border: Border(top: BorderSide(color: t.line))),
      child: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(58)),
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: t.surface,
          builder: (context) => SizedBox(height: MediaQuery.sizeOf(context).height * 0.85, child: const CartPanel(inSheet: true)),
        ),
        child: Text(
          count > 0 ? context.tr('Ver tu pedido ($count) · ${formatMoney(total)}', 'View your order ($count) · ${formatMoney(total)}') : context.tr('Tus pedidos y la cuenta', 'Your orders and the check'),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
      ),
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.cloud_off_rounded, size: 56, color: t.faint),
        const SizedBox(height: 12),
        Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
        if (onRetry != null) ...[
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: Text(context.tr('Reintentar', 'Try again'))),
        ],
      ]),
    );
  }
}

// ───────────────────────── Banners ─────────────────────────

/// Banners del restaurante arriba del menú: cambian solos cada 6 s, con flechas y puntos.
class _BannerStrip extends StatefulWidget {
  const _BannerStrip({required this.slides, required this.onTap, required this.height});
  final List<CarouselSlide> slides;
  final ValueChanged<CarouselSlide> onTap;
  final double height;

  @override
  State<_BannerStrip> createState() => _BannerStripState();
}

class _BannerStripState extends State<_BannerStrip> {
  static const _every = Duration(seconds: 6);
  final _controller = PageController();
  Timer? _timer;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(_BannerStrip old) {
    super.didUpdateWidget(old);
    if (old.slides.length != widget.slides.length) {
      if (_page >= widget.slides.length) _page = 0;
      _start();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _start() {
    _timer?.cancel();
    if (widget.slides.length < 2) return;
    if (WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations) return;
    _timer = Timer.periodic(_every, (_) => _go(_page + 1));
  }

  void _go(int page) {
    if (!mounted || !_controller.hasClients || widget.slides.isEmpty) return;
    _controller.animateToPage(page % widget.slides.length, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final slides = widget.slides;
    Widget arrow(IconData icon, String label, VoidCallback onPressed) => Material(
          color: Colors.black54,
          shape: const CircleBorder(),
          child: IconButton(tooltip: label, onPressed: onPressed, icon: Icon(icon, color: Colors.white)),
        );
    return SizedBox(
      height: widget.height,
      child: Listener(
        onPointerDown: (_) => _timer?.cancel(),
        onPointerUp: (_) => _start(),
        onPointerCancel: (_) => _start(),
        child: Stack(children: [
          PageView.builder(
            controller: _controller,
            itemCount: slides.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) => _BannerCard(
              slide: slides[i],
              onTap: slides[i].linkType == null ? null : () => widget.onTap(slides[i]),
            ),
          ),
          if (slides.length > 1) ...[
            Positioned(
              right: 14,
              top: 14,
              child: Row(children: [
                arrow(Icons.chevron_left_rounded, context.tr('Anterior', 'Previous'), () => _go(_page - 1 + slides.length)),
                const SizedBox(width: 8),
                arrow(Icons.chevron_right_rounded, context.tr('Siguiente', 'Next'), () => _go(_page + 1)),
              ]),
            ),
            Positioned(
              right: 22,
              bottom: 18,
              child: Row(children: [
                for (var i = 0; i < slides.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _page ? 20 : 8,
                    height: 8,
                    decoration: BoxDecoration(color: i == _page ? Colors.white : Colors.white54, borderRadius: BorderRadius.circular(4)),
                  ),
              ]),
            ),
          ],
          // Borde suave para que el banner no se pierda sobre el fondo.
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), border: Border.all(color: t.line)),
              child: const SizedBox.expand(),
            ),
          ),
        ]),
      ),
    );
  }
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({required this.slide, this.onTap});
  final CarouselSlide slide;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final hasImage = slide.imageUrl != null;
    final background = !hasImage && slide.isPromotion ? t.primary : t.surface2;
    final fg = hasImage ? Colors.white : (slide.isPromotion ? t.onPrimary : t.text);
    final eyebrow = slide.isPromotion ? context.tr('PROMOCIÓN', 'DEAL') : context.tr('NOVEDAD', 'NEW');
    return Semantics(
      button: onTap != null,
      label: '$eyebrow: ${slide.title}',
      excludeSemantics: true,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(fit: StackFit.expand, children: [
            if (hasImage) ProductPhoto(url: slide.imageUrl, icon: Icons.campaign_rounded),
            if (hasImage && slide.overlay)
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.center, colors: [Color(0xA0000000), Color(0x00000000)]),
                ),
              ),
            if (slide.showText)
              Padding(
                padding: const EdgeInsets.fromLTRB(26, 20, 130, 20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [
                  Text(eyebrow, style: TextStyle(color: fg.withValues(alpha: 0.85), fontWeight: FontWeight.w800, fontSize: 13)),
                  const SizedBox(height: 4),
                  Text(slide.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.headlineMedium?.copyWith(color: fg, fontWeight: FontWeight.w800, height: 1.05)),
                  if (slide.subtitle != null)
                    Text(slide.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg.withValues(alpha: 0.85), fontSize: 15)),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}
