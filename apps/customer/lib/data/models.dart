import '../core/api.dart';
import '../core/format.dart';
import '../core/i18n.dart';

/// Cómo se entrega el pedido.
enum Fulfillment { pickup, delivery }

extension FulfillmentApi on Fulfillment {
  String get api => this == Fulfillment.pickup ? 'PICKUP' : 'DELIVERY';
}

/// Datos públicos del restaurante (GET /online/config).
class RestaurantConfig {
  const RestaurantConfig(this.raw);
  final Json raw;

  String get name => raw['name'] as String? ?? 'Restaurante';
  String? get logoUrl => mediaUrl(raw['logoUrl'] as String?);
  String? get phone => raw['phone'] as String?;
  bool get isOpenNow => raw['isOpenNow'] as bool? ?? false;
  int get prepTimeMinutes => (raw['prepTimeMinutes'] as num?)?.toInt() ?? 20;
  List<int> get tipPresets => [for (final t in raw['tipPresets'] as List? ?? const [15, 18, 20]) (t as num).toInt()];

  Json get _channels => raw['channels'] as Json? ?? const {};
  bool get pickup => _channels['pickup'] as bool? ?? false;
  bool get delivery => _channels['delivery'] as bool? ?? false;
  bool get paused => _channels['onlineOrderingPaused'] as bool? ?? false;
  bool get canSchedule => (raw['scheduling'] as Json?)?['enabled'] as bool? ?? false;

  Json get _delivery => raw['delivery'] as Json? ?? const {};
  double get deliveryFee => parseMoney(_delivery['fee']);
  double get deliveryMin => parseMoney(_delivery['minOrder']);
  int get deliveryEta => (_delivery['etaMinutes'] as num?)?.toInt() ?? 40;

  /// Si el plan del restaurante trae este módulo (online, customers, coupons, tablePay…).
  /// Un servidor anterior a los módulos no manda la lista: todo activo.
  bool has(String key) {
    final list = raw['modules'];
    return list is! List || list.contains(key);
  }

  List<Fulfillment> get modes => [if (has('online') && pickup) Fulfillment.pickup, if (has('online') && delivery) Fulfillment.delivery];

  /// Se puede pedir ahora (o programar si está cerrado).
  bool get canOrder => !paused && modes.isNotEmpty && (isOpenNow || canSchedule);

  /// Por qué no se puede pedir ahora mismo (null = se puede).
  String? reason(String lang) {
    String t(String es, String en) => lang == 'en' ? en : es;
    if (paused) return t('Ahora mismo no estamos recibiendo pedidos.', 'We are not taking orders right now.');
    if (modes.isEmpty) return t('Los pedidos en línea no están disponibles.', 'Online ordering is not available.');
    if (!isOpenNow) {
      return canSchedule
          ? t('Estamos cerrados. Puedes programar tu pedido para cuando abramos.', 'We are closed. You can schedule your order for when we open.')
          : t('Estamos cerrados. Puedes ver el menú y pedir cuando abramos.', 'We are closed. You can browse the menu and order when we open.');
    }
    return null;
  }

  // ---------- Conócenos (Staff → Página web y Ajustes) ----------

  Json get _address => raw['address'] as Json? ?? const {};

  /// "88 Broadway, Brooklyn, NY 11211" (null si no hay dirección).
  String? get addressText {
    final a = _address;
    final stateZip = [a['state'], a['zipCode']].whereType<String>().where((x) => x.trim().isNotEmpty).join(' ');
    final parts = [a['line'], a['city'], stateZip].whereType<String>().where((x) => x.trim().isNotEmpty).toList();
    return parts.isEmpty ? null : parts.join(', ');
  }

  double? get lat => double.tryParse('${_address['lat'] ?? ''}');
  double? get lng => double.tryParse('${_address['lng'] ?? ''}');

  List<OpeningWindow> get openingHours => [for (final w in raw['openingHours'] as List? ?? const []) OpeningWindow.fromJson(w as Json)];

  /// Lo que el restaurante escribió en Página web, en el idioma del cliente.
  AboutContent about(String lang) {
    final w = raw['website'] as Json? ?? const {};
    String? text(String field) {
      final base = (w[field] as String?)?.trim();
      final value = translated(w['translations'], lang, field, base ?? '');
      return value.trim().isEmpty ? null : value.trim();
    }

    final social = <String, String>{};
    final links = (w['socialLinks'] ?? raw['socialLinks']) as Map? ?? const {};
    for (final e in links.entries) {
      if (e.value is String && (e.value as String).startsWith('https://')) social['${e.key}'] = e.value as String;
    }
    return AboutContent(
      heroImageUrl: mediaUrl(w['heroImageUrl'] as String?),
      heroTitle: text('heroTitle'),
      aboutTitle: text('aboutTitle'),
      aboutText: text('aboutText'),
      quote: text('aboutQuote'),
      quoteAuthor: text('aboutQuoteAuthor'),
      gallery: [for (final g in w['gallery'] as List? ?? const []) if (mediaUrl('$g') case final url?) url],
      social: social,
    );
  }

  String modeInfo(Fulfillment mode, String lang) {
    String t(String es, String en) => lang == 'en' ? en : es;
    if (mode == Fulfillment.pickup) {
      return t('Recoges en el local · listo en $prepTimeMinutes–${prepTimeMinutes + 5} min',
          'Pickup · ready in $prepTimeMinutes–${prepTimeMinutes + 5} min');
    }
    final fee = deliveryFee > 0 ? t('envío ${formatMoney(deliveryFee)}', '${formatMoney(deliveryFee)} delivery') : t('envío gratis', 'free delivery');
    return t('A domicilio · $deliveryEta–${deliveryEta + 10} min · $fee', 'Delivery · $deliveryEta–${deliveryEta + 10} min · $fee');
  }
}

/// Un horario de apertura (0 = domingo). Horas "HH:mm"; si cierra después de medianoche, closesAt < opensAt.
class OpeningWindow {
  const OpeningWindow({required this.dayOfWeek, required this.opensAt, required this.closesAt});
  final int dayOfWeek;
  final String opensAt;
  final String closesAt;

  factory OpeningWindow.fromJson(Json j) => OpeningWindow(
        dayOfWeek: (j['dayOfWeek'] as num?)?.toInt() ?? 0,
        opensAt: j['opensAt'] as String? ?? '00:00',
        closesAt: j['closesAt'] as String? ?? '00:00',
      );
}

/// Contenido de Conócenos (vacío = esa sección no se muestra).
class AboutContent {
  const AboutContent({
    this.heroImageUrl,
    this.heroTitle,
    this.aboutTitle,
    this.aboutText,
    this.quote,
    this.quoteAuthor,
    this.gallery = const [],
    this.social = const {},
  });
  final String? heroImageUrl;
  final String? heroTitle;
  final String? aboutTitle;
  final String? aboutText;
  final String? quote;
  final String? quoteAuthor;
  final List<String> gallery;

  /// instagram, facebook, tiktok, youtube, x → enlace https.
  final Map<String, String> social;
}

class MenuOption {
  const MenuOption({required this.id, required this.name, required this.price, required this.isDefault, required this.isAvailable});
  final String id;
  final String name;
  final double price;
  final bool isDefault;
  final bool isAvailable;

  factory MenuOption.fromJson(Json j, String lang) => MenuOption(
        id: j['id'] as String,
        name: translated(j['translations'], lang, 'name', j['name'] as String),
        price: parseMoney(j['priceAdjustment']),
        isDefault: j['isDefault'] as bool? ?? false,
        isAvailable: j['isAvailable'] as bool? ?? true,
      );
}

class ModifierGroup {
  const ModifierGroup({required this.id, required this.name, required this.single, required this.minSelect, this.maxSelect, required this.options});
  final String id;
  final String name;
  final bool single;
  final int minSelect;
  final int? maxSelect;
  final List<MenuOption> options;

  int? get max => single ? 1 : maxSelect;
  bool get required => minSelect > 0;

  String rule(String lang) {
    String t(String es, String en) => lang == 'en' ? en : es;
    final m = max;
    if (minSelect > 0 && m == minSelect) return t('Elige $minSelect', 'Choose $minSelect');
    if (minSelect > 0) return t('Elige al menos $minSelect', 'Choose at least $minSelect');
    return m != null ? t('Opcional · hasta $m', 'Optional · up to $m') : t('Opcional', 'Optional');
  }

  factory ModifierGroup.fromJson(Json j, String lang) => ModifierGroup(
        id: j['id'] as String,
        name: translated(j['translations'], lang, 'name', j['name'] as String),
        single: j['selectionType'] == 'SINGLE',
        minSelect: (j['minSelect'] as num?)?.toInt() ?? 0,
        maxSelect: (j['maxSelect'] as num?)?.toInt(),
        options: [for (final o in j['options'] as List? ?? const []) MenuOption.fromJson(o as Json, lang)],
      );
}

/// "Va bien con": un plato que se sugiere junto a otro y de dónde salió la sugerencia.
typedef Pair = ({String productId, String kind});

class MenuProduct {
  const MenuProduct({
    required this.id,
    required this.categoryId,
    required this.name,
    this.description,
    required this.price,
    this.imageUrl,
    required this.isAvailable,
    required this.allergens,
    required this.tags,
    required this.groups,
    required this.pairs,
  });
  final String id;
  final String categoryId;
  final String name;
  final String? description;
  final double price;
  final String? imageUrl;
  final bool isAvailable;
  final List<String> allergens;
  final List<String> tags;
  final List<ModifierGroup> groups;
  final List<Pair> pairs;

  /// Se agrega con un toque: no tiene opciones que elegir.
  bool get quickAdd => groups.isEmpty;

  /// Se puede agregar desde una sugerencia sin abrir su ficha (no hay nada obligatorio).
  bool get noRequired => groups.every((g) => !g.required);

  factory MenuProduct.fromJson(Json j, String categoryId, String lang) {
    final description = translated(j['translations'], lang, 'description', (j['description'] as String?)?.trim() ?? '');
    return MenuProduct(
      id: j['id'] as String,
      categoryId: categoryId,
      name: translated(j['translations'], lang, 'name', j['name'] as String),
      description: description.isEmpty ? null : description,
      price: parseMoney(j['price']),
      imageUrl: mediaUrl(j['imageUrl'] as String?),
      isAvailable: j['isAvailable'] as bool? ?? true,
      allergens: [for (final a in j['allergens'] as List? ?? const []) '$a'],
      tags: [for (final t in j['tags'] as List? ?? const []) '$t'],
      groups: [for (final g in j['modifierGroups'] as List? ?? const []) ModifierGroup.fromJson(g as Json, lang)],
      pairs: [
        for (final p in j['pairs'] as List? ?? const [])
          (productId: (p as Json)['productId'] as String, kind: p['kind'] as String? ?? 'chosen'),
      ],
    );
  }
}

class MenuCategory {
  const MenuCategory({required this.id, required this.name, this.imageUrl, required this.products});
  final String id;
  final String name;
  final String? imageUrl;
  final List<MenuProduct> products;

  factory MenuCategory.fromJson(Json j, String lang) {
    final id = j['id'] as String;
    return MenuCategory(
      id: id,
      name: translated(j['translations'], lang, 'name', j['name'] as String),
      imageUrl: mediaUrl(j['imageUrl'] as String?),
      products: [for (final p in j['products'] as List? ?? const []) MenuProduct.fromJson(p as Json, id, lang)],
    );
  }
}

class Promotion {
  const Promotion({required this.id, required this.name, this.description, required this.type, required this.value, required this.buyQuantity, required this.getQuantity, required this.productIds, required this.categoryIds});
  final String id;
  final String name;
  final String? description;
  final String type;
  final double value;
  final int buyQuantity;
  final int getQuantity;
  final List<String> productIds;
  final List<String> categoryIds;

  /// Etiqueta corta para la foto: 2x1, −15 %, −$2, Combo.
  String get badge => switch (type) {
        'BUY_X_GET_Y' => '${buyQuantity + getQuantity}x$buyQuantity',
        'PERCENT_OFF' => '−${value.toStringAsFixed(value % 1 == 0 ? 0 : 1)}%',
        'AMOUNT_OFF' => '−${formatMoney(value).replaceAll('.00', '')}',
        _ => 'Combo',
      };

  factory Promotion.fromJson(Json j, String lang) => Promotion(
        id: j['id'] as String,
        name: translated(j['translations'], lang, 'name', j['name'] as String),
        description: translated(j['translations'], lang, 'description', (j['description'] as String?) ?? ''),
        type: j['type'] as String? ?? '',
        value: parseMoney(j['value']),
        buyQuantity: (j['buyQuantity'] as num?)?.toInt() ?? 1,
        getQuantity: (j['getQuantity'] as num?)?.toInt() ?? 1,
        productIds: [for (final p in j['productIds'] as List? ?? const []) '$p'],
        categoryIds: [for (final c in j['categoryIds'] as List? ?? const []) '$c'],
      );
}

/// El menú del canal web con sus promociones y el orden de lo más pedido.
/// Un banner del carrusel de Inicio: anuncio del restaurante o promoción (Staff → Promociones → Carrusel).
class CarouselSlide {
  const CarouselSlide({required this.kind, required this.id, required this.title, this.subtitle, this.imageUrl, this.overlay = true, this.linkType, this.linkId});
  final String kind;
  final String id;
  final String title;
  final String? subtitle;
  final String? imageUrl;

  /// Texto encima de la imagen (sin imagen, el texto siempre se ve).
  final bool overlay;

  /// PRODUCT, CATEGORY, PROMOTION o null (no abre nada).
  final String? linkType;
  final String? linkId;

  bool get isPromotion => kind == 'promotion';
  bool get showText => imageUrl == null || overlay;

  factory CarouselSlide.fromJson(Json j, String lang) {
    final link = j['link'] as Map?;
    final subtitle = translated(j['translations'], lang, 'subtitle', (j['subtitle'] as String?) ?? '');
    return CarouselSlide(
      kind: j['kind'] as String? ?? 'banner',
      id: j['id'] as String,
      title: translated(j['translations'], lang, 'title', j['title'] as String? ?? ''),
      subtitle: subtitle.isEmpty ? null : subtitle,
      imageUrl: mediaUrl(j['imageUrl'] as String?),
      overlay: j['overlay'] as bool? ?? true,
      linkType: link?['type'] as String?,
      linkId: link?['id'] as String?,
    );
  }

  /// Para un servidor sin carrusel todavía: cada promoción es una tarjeta de color.
  factory CarouselSlide.fromPromotion(Promotion p) => CarouselSlide(
        kind: 'promotion',
        id: p.id,
        title: p.name,
        subtitle: (p.description ?? '').isEmpty ? null : p.description,
        linkType: 'PROMOTION',
        linkId: p.id,
      );
}

class MenuData {
  MenuData({required this.categories, required this.promotions, required this.popularIds, List<CarouselSlide>? slides})
      : byId = {for (final c in categories) for (final p in c.products) p.id: p},
        slides = slides ?? [for (final p in promotions) CarouselSlide.fromPromotion(p)];
  final List<MenuCategory> categories;
  final List<Promotion> promotions;
  final List<String> popularIds;
  final Map<String, MenuProduct> byId;

  /// Lo que sale arriba en Inicio, en el orden del restaurante.
  final List<CarouselSlide> slides;

  List<MenuProduct> get popular {
    final list = [for (final id in popularIds) if (byId[id] case final p? when p.isAvailable) p];
    if (list.isNotEmpty) return list.take(8).toList();
    return [for (final c in categories) ...c.products.where((p) => p.isAvailable)].take(6).toList();
  }

  /// Promociones que aplican a un plato (por plato o por su categoría; los combos no).
  List<Promotion> promotionsFor(MenuProduct p) => [
        for (final promo in promotions)
          if (promo.type != 'COMBO_PRICE' && (promo.productIds.contains(p.id) || promo.categoryIds.contains(p.categoryId))) promo,
      ];
}

/// "Hazlo combo": qué falta para completar un combo y cuánto ahorra cada opción.
class ComboHint {
  const ComboHint({required this.promotionId, required this.name, required this.slotName, required this.saving, required this.candidates});
  final String promotionId;
  final String name;
  final String slotName;
  final double saving;
  final List<({String productId, double saving})> candidates;

  factory ComboHint.fromJson(Json j) => ComboHint(
        promotionId: j['promotionId'] as String,
        name: j['name'] as String? ?? 'Combo',
        slotName: j['slotName'] as String? ?? '',
        saving: parseMoney(j['saving']),
        candidates: [
          for (final c in j['candidates'] as List? ?? const []) (productId: (c as Json)['productId'] as String, saving: parseMoney(c['saving'])),
        ],
      );
}

/// Cotización real del servidor para el carrito.
class Quote {
  const Quote({
    required this.subtotal,
    required this.discountTotal,
    required this.taxTotal,
    required this.deliveryFee,
    required this.tipTotal,
    required this.total,
    required this.promotions,
    required this.combosApplied,
    required this.comboHints,
    required this.minOrder,
    required this.meetsMinimum,
    this.couponError,
    this.couponName,
    this.couponAmount = 0,
  });
  final double subtotal;
  final double discountTotal;
  final double taxTotal;
  final double deliveryFee;
  final double tipTotal;
  final double total;
  final List<({String name, double amount})> promotions;
  final List<({String promotionId, String name, double amount})> combosApplied;
  final List<ComboHint> comboHints;
  final double minOrder;
  final bool meetsMinimum;
  final String? couponError;
  final String? couponName;
  final double couponAmount;

  factory Quote.fromJson(Json j) {
    final totals = j['totals'] as Json? ?? const {};
    final coupon = j['coupon'] as Json?;
    return Quote(
      subtotal: parseMoney(totals['subtotal']),
      discountTotal: parseMoney(totals['discountTotal']),
      taxTotal: parseMoney(totals['taxTotal']),
      deliveryFee: parseMoney(totals['deliveryFee']),
      tipTotal: parseMoney(totals['tipTotal']),
      total: parseMoney(totals['total']),
      promotions: [for (final p in j['promotions'] as List? ?? const []) (name: (p as Json)['name'] as String? ?? 'Promoción', amount: parseMoney(p['amount']))],
      combosApplied: [
        for (final c in j['combosApplied'] as List? ?? const [])
          (promotionId: (c as Json)['promotionId'] as String, name: c['name'] as String? ?? 'Combo', amount: parseMoney(c['amount'])),
      ],
      comboHints: [for (final h in j['comboHints'] as List? ?? const []) ComboHint.fromJson(h as Json)],
      minOrder: parseMoney(j['minOrder']),
      meetsMinimum: j['meetsMinimum'] as bool? ?? true,
      couponError: j['couponError'] as String?,
      couponName: coupon?['name'] as String?,
      couponAmount: parseMoney(coupon?['amount']),
    );
  }
}
