import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format.dart';
import '../core/i18n.dart';
import '../data/cart.dart';
import '../data/models.dart';
import '../data/providers.dart';
import '../ui/widgets.dart';
import 'product_sheet.dart';

/// Categoría elegida en la pestaña Menú (el inicio la cambia al tocar una categoría).
final menuCategoryProvider = NotifierProvider<_MenuCategory, String?>(_MenuCategory.new);

class _MenuCategory extends Notifier<String?> {
  @override
  String? build() => null;
  void select(String? id) => state = id;
}

/// Agrega con un toque si no hay nada que elegir; si no, abre la ficha.
Future<void> quickAdd(BuildContext context, WidgetRef ref, MenuProduct p) async {
  if (!p.quickAdd) {
    await showProductSheet(context, p);
    return;
  }
  HapticFeedback.selectionClick();
  ref.read(cartProvider.notifier).add(p);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(context.tr('${p.name} agregado', '${p.name} added')), duration: const Duration(seconds: 2)));
}

/// Un plato en lista: nombre, descripción, precio y foto con botón +.
class ProductRow extends ConsumerWidget {
  const ProductRow({super.key, required this.product, this.badges = const [], required this.canOrder});
  final MenuProduct product;
  final List<String> badges;
  final bool canOrder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final p = product;
    final soldOut = !p.isAvailable;
    return Opacity(
      opacity: soldOut ? 0.6 : 1,
      child: Material(
        color: t.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: t.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showProductSheet(context, p),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 0, 0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (badges.isNotEmpty && !soldOut)
                      Padding(padding: const EdgeInsets.only(bottom: 6), child: Wrap(spacing: 6, children: [for (final b in badges) DmPill(b, tone: DmTone.accent)])),
                    Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    if (p.description != null) ...[
                      const SizedBox(height: 4),
                      Text(p.description!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.muted, fontSize: 13.5, height: 1.3)),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      soldOut ? context.tr('Agotado', 'Sold out') : formatMoney(p.price),
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: soldOut ? 14 : 17, color: soldOut ? t.muted : t.text),
                    ),
                  ]),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 112,
                height: 112,
                child: Stack(children: [
                  Positioned.fill(child: ProductImage(url: p.imageUrl, name: p.name, grayscale: soldOut)),
                  if (!soldOut)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: IconButton.filled(
                        tooltip: context.tr('Agregar ${p.name}', 'Add ${p.name}'),
                        style: IconButton.styleFrom(backgroundColor: t.text, foregroundColor: t.bg),
                        onPressed: canOrder ? () => quickAdd(context, ref, p) : null,
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Pestaña Menú: buscador, categorías y todos los platos.
class MenuScreen extends ConsumerStatefulWidget {
  const MenuScreen({super.key});

  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends ConsumerState<MenuScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final menuAsync = ref.watch(menuProvider);
    final config = ref.watch(configProvider).value;
    final selected = ref.watch(menuCategoryProvider);
    final canOrder = config?.canOrder ?? false;

    return SafeArea(
      bottom: false,
      child: menuAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LoadError(message: '$e', retryLabel: context.tr('Reintentar', 'Retry'), onRetry: () => refreshMenu(ref)),
        data: (menu) {
          final q = fold(_query.trim());
          final categories = [
            for (final c in menu.categories)
              if (selected == null || selected == c.id)
                (
                  category: c,
                  products: q.isEmpty ? c.products : c.products.where((p) => fold('${p.name} ${p.description ?? ''}').contains(q)).toList(),
                ),
          ].where((e) => e.products.isNotEmpty).toList();

          return RefreshIndicator(
            onRefresh: () async => refreshMenu(ref),
            child: CustomScrollView(slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(context.tr('Menú', 'Menu'), style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _search,
                      onChanged: (v) => setState(() => _query = v),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search_rounded),
                        hintText: context.tr('Buscar en el menú', 'Search the menu'),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: context.tr('Borrar', 'Clear'),
                                onPressed: () => setState(() {
                                  _search.clear();
                                  _query = '';
                                }),
                                icon: const Icon(Icons.close_rounded),
                              ),
                      ),
                    ),
                    if (config?.reason(context.lang) case final reason?) ...[
                      const SizedBox(height: 12),
                      NoticeBar(reason, icon: Icons.schedule_rounded, tone: DmTone.warning),
                    ],
                  ]),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 60,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(context.tr('Todo', 'All')),
                          selected: selected == null,
                          showCheckmark: false,
                          onSelected: (_) => ref.read(menuCategoryProvider.notifier).select(null),
                        ),
                      ),
                      for (final c in menu.categories)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(c.name),
                            selected: selected == c.id,
                            showCheckmark: false,
                            onSelected: (_) => ref.read(menuCategoryProvider.notifier).select(c.id),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (categories.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text(
                      q.isEmpty ? context.tr('Todavía no hay platos en el menú.', 'There are no dishes on the menu yet.') : context.tr('No encontramos platos con eso.', 'No dishes match your search.'),
                      style: TextStyle(color: t.muted),
                    ),
                  ),
                ),
              for (final e in categories) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
                    child: Text(e.category.name, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  sliver: SliverList.separated(
                    itemCount: e.products.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, i) {
                      final p = e.products[i];
                      return ProductRow(product: p, badges: [for (final x in menu.promotionsFor(p)) x.badge], canOrder: canOrder);
                    },
                  ),
                ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 110)),
            ]),
          );
        },
      ),
    );
  }
}
