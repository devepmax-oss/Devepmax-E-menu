import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api.dart';
import '../core/i18n.dart';
import 'models.dart';

/// Datos del restaurante: marca, canales, horario, envío y pagos.
final configProvider = FutureProvider<RestaurantConfig>((ref) async {
  final dio = ref.watch(dioProvider);
  return RestaurantConfig(await apiCall(() async => (await dio.get<Json>('/online/config')).data!));
});

/// Lo que manda el servidor, sin traducir (al cambiar de idioma no se vuelve a pedir).
final _menuRawProvider = FutureProvider<({Json menu, List<dynamic> promotions, List<String> popular})>((ref) async {
  final dio = ref.watch(dioProvider);
  final results = await Future.wait([
    apiCall(() async => (await dio.get<Json>('/menu', queryParameters: {'channel': 'online'})).data!),
    apiCall(() async => (await dio.get<List<dynamic>>('/promotions/public', queryParameters: {'channel': 'online'})).data ?? const []),
    // "Lo más pedido" es opcional: si falla, el inicio muestra recomendados.
    dio.get<Json>('/website/popular', queryParameters: {'limit': 8}).then((r) => r.data ?? const <String, dynamic>{}).catchError((_) => <String, dynamic>{}),
  ]);
  final popular = (results[2] as Json)['productIds'] as List? ?? const [];
  return (menu: results[0] as Json, promotions: results[1] as List<dynamic>, popular: [for (final id in popular) '$id']);
});

/// Menú del canal web en el idioma elegido.
final menuProvider = Provider<AsyncValue<MenuData>>((ref) {
  final lang = ref.watch(langProvider);
  return ref.watch(_menuRawProvider).whenData((raw) => MenuData(
        categories: [
          for (final c in raw.menu['categories'] as List? ?? const [])
            if (MenuCategory.fromJson(c as Json, lang) case final cat when cat.products.isNotEmpty) cat,
        ],
        promotions: [for (final p in raw.promotions) Promotion.fromJson(p as Json, lang)],
        popularIds: raw.popular,
      ));
});

/// Vuelve a pedir el menú y los datos del restaurante (deslizar hacia abajo para actualizar).
void refreshMenu(WidgetRef ref) {
  ref.invalidate(_menuRawProvider);
  ref.invalidate(configProvider);
}
