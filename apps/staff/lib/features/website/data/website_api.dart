import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/api_exception.dart';

typedef WJson = Map<String, dynamic>;

/// Textos de la página que se escriben en español y en inglés.
const webTextFields = ['heroTitle', 'heroSubtitle', 'aboutTitle', 'aboutText', 'aboutQuote', 'aboutQuoteAuthor'];
const socialNetworks = [('instagram', 'Instagram'), ('facebook', 'Facebook'), ('tiktok', 'TikTok'), ('youtube', 'YouTube'), ('x', 'X (Twitter)')];

final websiteApiProvider = Provider<WebsiteApi>((ref) => WebsiteApi(ref.watch(dioProvider)));
final websiteProvider = FutureProvider.autoDispose<WJson>((ref) => ref.watch(websiteApiProvider).get());

class WebsiteApi {
  WebsiteApi(this._dio);
  final Dio _dio;

  Future<T> _call<T>(Future<T> Function() request) async {
    try {
      return await request();
    } catch (error) {
      throw ApiException.from(error);
    }
  }

  Future<WJson> get() => _call(() async => (await _dio.get<WJson>('/website')).data!);
  Future<WJson> update(WJson data) => _call(() async => (await _dio.patch<WJson>('/website', data: data)).data!);
  Future<WJson> removeHero() => _call(() async => (await _dio.delete<WJson>('/website/hero')).data!);
  Future<WJson> removePhoto(String url) => _call(() async => (await _dio.post<WJson>('/website/gallery/remove', data: {'url': url})).data!);
  Future<WJson> locate() => _call(() async => (await _dio.post<WJson>('/website/locate')).data!);

  Future<WJson> _upload(String path, Uint8List bytes, String filename) => _call(() async {
        final ext = filename.split('.').last.toLowerCase();
        final mime = ext == 'png' ? 'image/png' : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
        final response = await _dio.post<WJson>(path,
            data: FormData.fromMap({'file': MultipartFile.fromBytes(bytes, filename: filename, contentType: DioMediaType.parse(mime))}));
        return response.data!;
      });

  Future<WJson> uploadHero(Uint8List bytes, String filename) => _upload('/website/hero', bytes, filename);
  Future<WJson> addPhoto(Uint8List bytes, String filename) => _upload('/website/gallery', bytes, filename);
}
