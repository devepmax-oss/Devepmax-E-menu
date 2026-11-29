import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Idioma de la app: el que eligió el cliente, si no el del teléfono (es/en).
final langProvider = NotifierProvider<LangController, String>(LangController.new);

class LangController extends Notifier<String> {
  static const _key = 'dm-lang';

  @override
  String build() {
    _restore();
    final device = ui.PlatformDispatcher.instance.locale.languageCode;
    return device == 'en' ? 'en' : 'es';
  }

  Future<void> _restore() async {
    final saved = (await SharedPreferences.getInstance()).getString(_key);
    if (saved == 'es' || saved == 'en') state = saved!;
  }

  Future<void> set(String lang) async {
    state = lang;
    await (await SharedPreferences.getInstance()).setString(_key, lang);
  }
}

/// Pone el idioma al alcance de cada pantalla y las redibuja al cambiarlo.
class LangScope extends InheritedWidget {
  const LangScope({super.key, required this.lang, required super.child});
  final String lang;

  @override
  bool updateShouldNotify(LangScope oldWidget) => oldWidget.lang != lang;
}

extension Tr on BuildContext {
  String get lang => dependOnInheritedWidgetOfExactType<LangScope>()?.lang ?? 'es';
  String tr(String es, String en) => lang == 'en' ? en : es;
}

/// Texto traducido de un dato del menú ({ en: { name, description } }).
String translated(Object? translations, String lang, String field, String fallback) {
  if (lang == 'es' || translations is! Map) return fallback;
  final values = translations[lang];
  final value = values is Map ? values[field] : null;
  return value is String && value.trim().isNotEmpty ? value.trim() : fallback;
}
