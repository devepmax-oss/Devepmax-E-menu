import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api.dart';
import 'i18n.dart';

/// Datos web de Firebase (solo para probar en Chrome). En Android/iPhone se toman del archivo
/// de Google de cada instalación (android/app/google-services.json, ios/Runner/GoogleService-Info.plist).
class FirebaseWebConfig {
  static const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const messagingSenderId = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  static const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const vapidKey = String.fromEnvironment('FIREBASE_VAPID_KEY');

  static bool get configured => apiKey.isNotEmpty && appId.isNotEmpty && projectId.isNotEmpty && messagingSenderId.isNotEmpty;
}

final pushProvider = Provider<CustomerPush>((ref) => CustomerPush(ref));

/// Avisos del pedido: pide permiso una vez y le dice al servidor qué pedido sigue este teléfono.
/// Si Firebase no está configurado en esta instalación, no hace nada (el seguimiento en vivo sigue).
class CustomerPush {
  CustomerPush(this._ref);
  final Ref _ref;
  bool? _ready;

  Future<bool> _ensureFirebase() async {
    if (_ready != null) return _ready!;
    try {
      if (Firebase.apps.isEmpty) {
        if (kIsWeb) {
          if (!FirebaseWebConfig.configured) return _ready = false;
          await Firebase.initializeApp(
            options: const FirebaseOptions(
              apiKey: FirebaseWebConfig.apiKey,
              appId: FirebaseWebConfig.appId,
              messagingSenderId: FirebaseWebConfig.messagingSenderId,
              projectId: FirebaseWebConfig.projectId,
            ),
          );
        } else {
          await Firebase.initializeApp();
        }
      }
      return _ready = true;
    } catch (error) {
      debugPrint('Avisos desactivados (Firebase no está configurado): $error');
      return _ready = false;
    }
  }

  /// Pide permiso (la primera vez) y suscribe este teléfono a los avisos del pedido.
  Future<bool> watch(String code) async {
    if (!await _ensureFirebase()) return false;
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission(alert: true, badge: true, sound: true);
      if (settings.authorizationStatus != AuthorizationStatus.authorized && settings.authorizationStatus != AuthorizationStatus.provisional) {
        return false;
      }
      // ignore: deprecated_member_use
      final token = await messaging.getToken(vapidKey: kIsWeb && FirebaseWebConfig.vapidKey.isNotEmpty ? FirebaseWebConfig.vapidKey : null);
      if (token == null) return false;
      final platform = kIsWeb ? 'web' : (defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android');
      await _ref.read(dioProvider).post<void>('/online/orders/$code/push', data: {
        'token': token,
        'platform': platform,
        'lang': _ref.read(langProvider),
      });
      return true;
    } catch (error) {
      debugPrint('No se pudo activar los avisos del pedido: $error');
      return false;
    }
  }
}
