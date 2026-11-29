import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';

const _tags = {
  'vegetarian': ('Vegetariano', 'Vegetarian'),
  'vegan': ('Vegano', 'Vegan'),
  'spicy': ('Picante', 'Spicy'),
  'gluten_free': ('Sin gluten', 'Gluten-free'),
};

const _allergens = {
  'milk': ('lácteos', 'milk'),
  'eggs': ('huevo', 'eggs'),
  'fish': ('pescado', 'fish'),
  'shellfish': ('mariscos', 'shellfish'),
  'tree_nuts': ('nueces', 'tree nuts'),
  'peanuts': ('maní', 'peanuts'),
  'wheat': ('trigo / gluten', 'wheat / gluten'),
  'soybeans': ('soya', 'soy'),
  'sesame': ('ajonjolí', 'sesame'),
};

String tagLabel(String tag, String lang) => switch (_tags[tag]) { final l? => lang == 'en' ? l.$2 : l.$1, null => tag };
String allergenLabel(String key, String lang) => switch (_allergens[key]) { final l? => lang == 'en' ? l.$2 : l.$1, null => key };

/// Quita acentos y mayúsculas para buscar ("jalapeño" = "jalapeno").
String fold(String s) {
  const from = 'áàäâãéèëêíìïîóòöôõúùüûñç';
  const to = 'aaaaaeeeeiiiiooooouuuunc';
  final lower = s.toLowerCase();
  final b = StringBuffer();
  for (final ch in lower.split('')) {
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  return b.toString();
}

/// Foto de un plato (o la inicial si no tiene).
class ProductImage extends StatelessWidget {
  const ProductImage({super.key, required this.url, required this.name, this.radius = 16, this.grayscale = false});
  final String? url;
  final String name;
  final double radius;
  final bool grayscale;

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final fallback = ColoredBox(
      color: t.surface3,
      child: Center(
        child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
            style: TextStyle(color: t.faint, fontSize: 28, fontWeight: FontWeight.w800)),
      ),
    );
    Widget image = url == null
        ? fallback
        : Image.network(url!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback);
    if (grayscale) {
      image = ColorFiltered(
        colorFilter: const ColorFilter.matrix([0.33, 0.33, 0.33, 0, 0, 0.33, 0.33, 0.33, 0, 0, 0.33, 0.33, 0.33, 0, 0, 0, 0, 0, 1, 0]),
        child: image,
      );
    }
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: image);
  }
}

/// − cantidad +. Con [min] = 0, el − de la última unidad es un bote de basura.
class QuantityStepper extends StatelessWidget {
  const QuantityStepper({super.key, required this.value, required this.onChanged, this.min = 1, this.compact = false, this.label = ''});
  final int value;
  final int min;
  final bool compact;
  final String label;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final size = compact ? 36.0 : 46.0;
    Widget button(IconData icon, String tooltip, VoidCallback? onTap) => Material(
          color: t.surface3,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Tooltip(
              message: tooltip,
              child: SizedBox(width: size, height: size, child: Icon(icon, size: compact ? 18 : 22, color: onTap == null ? t.faint : t.text)),
            ),
          ),
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      button(min == 0 && value == 1 ? Icons.delete_outline_rounded : Icons.remove_rounded, 'Menos $label', value > min ? () => onChanged(value - 1) : null),
      SizedBox(
        width: compact ? 32 : 44,
        child: Text('$value', textAlign: TextAlign.center, style: TextStyle(fontSize: compact ? 16 : 19, fontWeight: FontWeight.w800, color: t.text)),
      ),
      button(Icons.add_rounded, 'Más $label', value < 99 ? () => onChanged(value + 1) : null),
    ]);
  }
}

/// Aviso en una franja (cerrado, pausa, mínimo de delivery).
class NoticeBar extends StatelessWidget {
  const NoticeBar(this.text, {super.key, this.icon = Icons.info_outline_rounded, this.tone = DmTone.info});
  final String text;
  final IconData icon;
  final DmTone tone;

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final (bg, fg) = switch (tone) {
      DmTone.warning => (t.warningSoft, t.warning),
      DmTone.danger => (t.dangerSoft, t.danger),
      DmTone.success => (t.successSoft, t.success),
      _ => (t.infoSoft, t.info),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: fg, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(color: t.text, height: 1.35))),
      ]),
    );
  }
}

/// Error de carga con botón para reintentar.
class LoadError extends StatelessWidget {
  const LoadError({super.key, required this.message, required this.onRetry, this.retryLabel = 'Reintentar'});
  final String message;
  final VoidCallback onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.wifi_off_rounded, size: 48, color: t.faint),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center, style: TextStyle(color: t.muted)),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: Text(retryLabel)),
        ]),
      ),
    );
  }
}
