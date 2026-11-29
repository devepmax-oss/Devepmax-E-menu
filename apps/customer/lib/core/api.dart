import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/config.dart';

typedef Json = Map<String, dynamic>;

/// Token de la cuenta del cliente (si entró). Lo pone la sesión; el cliente HTTP lo agrega.
class CustomerToken {
  static String? value;
}

/// Cliente HTTP de la API pública de pedidos. Con sesión, agrega el encabezado de la cuenta
/// (así los pedidos quedan en su historial y suman puntos).
final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(BaseOptions(
    baseUrl: AppConfig.apiBaseUrl,
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 30),
  ));
  dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
    final token = CustomerToken.value;
    if (token != null && !options.headers.containsKey('x-customer-token')) options.headers['x-customer-token'] = token;
    handler.next(options);
  }));
  return dio;
});

/// Error de la API con un mensaje listo para mostrar.
class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;

  static ApiException from(Object error) {
    if (error is ApiException) return error;
    if (error is DioException) {
      final data = error.response?.data;
      String? message;
      if (data is Map) {
        final raw = data['message'];
        message = raw is List ? raw.join('\n') : raw?.toString();
      }
      if (error.type == DioExceptionType.connectionError || error.type == DioExceptionType.connectionTimeout) {
        message ??= 'No pudimos conectar con el restaurante. Revisa tu conexión.';
      }
      return ApiException(message ?? 'Algo salió mal. Intenta de nuevo.', statusCode: error.response?.statusCode);
    }
    return ApiException(error.toString());
  }
}

Future<T> apiCall<T>(Future<T> Function() request) async {
  try {
    return await request();
  } catch (error) {
    throw ApiException.from(error);
  }
}
