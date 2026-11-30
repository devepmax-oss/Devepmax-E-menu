import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/admin/data/admin_api.dart';

/// Módulos activos en esta instalación (los fija Devepmax con la variable MODULES del servidor).
/// Claves: tables, emenu, waiter, tablePay, kds, pos, online, delivery, website, customers,
/// loyalty, coupons, promotions, carousel, suggestions, inventory, timeclock, payroll, analytics.
class Modules {
  const Modules(this._enabled);

  /// Un servidor anterior a los módulos no manda la lista: todo activo.
  static const all = Modules(null);

  final Set<String>? _enabled;

  bool has(String key) => _enabled == null || _enabled.contains(key);

  factory Modules.fromPublicSettings(Map<String, dynamic>? json) {
    final raw = json?['modules'];
    if (raw is! List) return all;
    return Modules(raw.map((e) => e.toString()).toSet());
  }
}

/// Mientras cargan los ajustes públicos se asume todo activo (el servidor igual rechaza lo apagado).
final modulesProvider = Provider<Modules>(
  (ref) => Modules.fromPublicSettings(ref.watch(publicSettingsProvider).value),
);

/// Plan y catálogo completo (para Ajustes → Plan y módulos).
final modulesInfoProvider = FutureProvider<Map<String, dynamic>>((ref) => ref.watch(adminApiProvider).modules());
