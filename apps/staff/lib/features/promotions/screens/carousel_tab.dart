import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/ui/feedback.dart';
import '../../menu/widgets/common.dart';
import '../data/carousel_api.dart';
import '../data/promotions_api.dart';
import 'banner_editor.dart';
import 'banner_preview.dart';
import 'promotion_editor.dart';

const _states = <String, (String, Color)>{
  'ACTIVE': ('Activo', Color(0xFF15803D)),
  'SCHEDULED': ('Programado', Color(0xFFB45309)),
  'EXPIRED': ('Terminado', Color(0xFF6B7280)),
  'INACTIVE': ('Pausado', Color(0xFF6B7280)),
};

String carouselDates(CarouselItem item) {
  final f = DateFormat.MMMd();
  if (item.startsAt == null && item.endsAt == null) return 'Siempre';
  if (item.startsAt == null) return 'Hasta ${f.format(item.endsAt!)}';
  if (item.endsAt == null) return 'Desde ${f.format(item.startsAt!)}';
  return '${f.format(item.startsAt!)} – ${f.format(item.endsAt!)}';
}

/// Promociones → Carrusel: lo que el cliente ve arriba en la app, la web y la tablet, en orden.
class CarouselTab extends ConsumerStatefulWidget {
  const CarouselTab({super.key});

  @override
  ConsumerState<CarouselTab> createState() => _CarouselTabState();
}

class _CarouselTabState extends ConsumerState<CarouselTab> {
  List<CarouselItem>? _order; // orden local mientras se guarda
  bool _saving = false;

  Future<void> _move(List<CarouselItem> live, int index, int delta) async {
    final target = index + delta;
    if (target < 0 || target >= live.length || _saving) return;
    final next = [...live];
    final item = next.removeAt(index);
    next.insert(target, item);
    setState(() {
      _order = next;
      _saving = true;
    });
    try {
      await ref.read(carouselApiProvider).reorder(next);
      ref.invalidate(carouselProvider);
      await ref.read(carouselProvider.future);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) {
        setState(() {
          _order = null;
          _saving = false;
        });
      }
    }
  }

  Future<void> _open(CarouselItem item) async {
    if (item.isBanner) {
      await openBannerEditor(context, banner: item);
    } else {
      final promotions = await ref.read(promotionsProvider.future);
      final promo = promotions.firstWhereOrNull((p) => p.id == item.id);
      if (promo == null || !mounted) return;
      await openPromotionEditor(context, promotion: promo);
    }
    ref.invalidate(carouselProvider);
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(carouselProvider);
    final theme = Theme.of(context);
    return data.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => ErrorView(error: error, onRetry: () => ref.invalidate(carouselProvider)),
      data: (d) {
        final serverLive = d.items.where((i) => !i.isDone).toList();
        final live = _order != null && _order!.length == serverLive.length ? _order! : serverLive;
        final done = d.items.where((i) => i.isDone).toList();
        return ListView(
          padding: EdgeInsets.all(pagePadding(context)),
          children: [
            Wrap(
              spacing: 16,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Text(
                    'Esto es lo que ve el cliente arriba en la app, la web y la tablet, en este orden. '
                    'Las promociones salen solas; los anuncios son novedades o eventos sin descuento. '
                    'Se muestran los primeros ${d.maxSlides} que estén activos.',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                FilledButton.icon(
                  onPressed: () async {
                    await openBannerEditor(context);
                    ref.invalidate(carouselProvider);
                  },
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Nuevo anuncio'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (live.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: EmptyState(
                  icon: Icons.view_carousel_rounded,
                  message: 'Todavía no hay nada en el carrusel.\nCrea un anuncio o una promoción.',
                ),
              ),
            for (var i = 0; i < live.length; i++)
              _Row(
                item: live[i],
                hidden: live.take(i).where((x) => x.state == 'ACTIVE').length >= d.maxSlides && live[i].state == 'ACTIVE',
                onUp: i == 0 ? null : () => _move(live, i, -1),
                onDown: i == live.length - 1 ? null : () => _move(live, i, 1),
                onTap: () => _open(live[i]),
              ),
            if (done.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text('TERMINADOS O PAUSADOS · no se muestran', style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.outline)),
              const SizedBox(height: 8),
              for (final item in done) _Row(item: item, onTap: () => _open(item)),
            ],
          ],
        );
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.item, required this.onTap, this.onUp, this.onDown, this.hidden = false});
  final CarouselItem item;
  final VoidCallback onTap;
  final VoidCallback? onUp;
  final VoidCallback? onDown;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, color) = _states[item.state] ?? ('', Colors.grey);
    final reorder = !item.isDone;
    final details = [
      item.isBanner ? 'Anuncio' : 'Promoción',
      carouselDates(item),
      if (item.where.isNotEmpty) item.where,
      if (item.isBanner && item.linkType != 'NONE') 'Abre: ${item.linkName ?? 'no disponible'}',
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            if (reorder)
              Column(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'Subir', visualDensity: VisualDensity.compact, onPressed: onUp, icon: const Icon(Icons.keyboard_arrow_up_rounded)),
                IconButton(tooltip: 'Bajar', visualDensity: VisualDensity.compact, onPressed: onDown, icon: const Icon(Icons.keyboard_arrow_down_rounded)),
              ]),
            const SizedBox(width: 4),
            BannerPreview(
              title: item.title,
              isPromotion: !item.isBanner,
              imageUrl: item.imageUrl,
              overlay: item.overlay,
              width: isCompact(context) ? 110 : 150,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(item.title, style: theme.textTheme.titleMedium),
                  StatusChip(label, color: color),
                  if (hidden) const StatusChip('Fuera del límite: no se muestra', color: Color(0xFF6B7280)),
                ]),
                const SizedBox(height: 4),
                Text(details, style: theme.textTheme.bodySmall),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded),
          ]),
        ),
      ),
    );
  }
}
