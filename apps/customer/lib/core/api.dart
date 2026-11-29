import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/config.dart';

typedef Json = Map<String, dynamic>;

/// Cliente HTTP de la API pública de pedidos (no requiere sesión).
final dioProvider = Provider<Dio>((ref) {
  return Dio(BaseOptions(
    baseUrl: AppConfig.apiBaseUrl,
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 30),
  ));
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
