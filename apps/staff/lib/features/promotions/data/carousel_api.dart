import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/api_exception.dart';
import '../../menu/data/menu_models.dart' show Json;

/// Qué pasa al tocar un anuncio.
const bannerLinkLabels = <String, String>{
  'NONE': 'Nada',
  'PRODUCT': 'Abrir un plato',
  'CATEGORY': 'Abrir una categoría',
  'PROMOTION': 'Ver una promoción',
};

/// Un elemento del carrusel: anuncio o promoción.
class CarouselItem {
  const CarouselItem({
    required this.kind,
    required this.id,
    required this.title,
    this.subtitle,
    this.titleEn,
    this.subtitleEn,
    this.imageUrl,
    required this.overlay,
    required this.state,
    this.startsAt,
    this.endsAt,
    required this.linkType,
    this.linkId,
    this.linkName,
    required this.showApp,
    required this.showWeb,
    required this.showTablet,
  });

  /// banner o promotion
  final String kind;
  final String id;
  final String title;
  final String? subtitle;
  final String? titleEn;
  final String? subtitleEn;
  final String? imageUrl;
  final bool overlay;

  /// ACTIVE, SCHEDULED, EXPIRED o INACTIVE
  final String state;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final String linkType;
  final String? linkId;
  final String? linkName;
  final bool showApp;
  final bool showWeb;
  final bool showTablet;

  bool get isBanner => kind == 'banner';
  bool get isDone => state == 'EXPIRED' || state == 'INACTIVE';

  String get where => [if (showApp) 'App', if (showWeb) 'Web', if (showTablet) 'Tablet'].join(' · ');

  factory CarouselItem.fromJson(Json j) {
    final en = ((j['translations'] as Map?)?['en'] as Map?) ?? const {};
    return CarouselItem(
      kind: j['kind'] as String,
      id: j['id'] as String,
      title: j['title'] as String,
      subtitle: j['subtitle'] as String?,
      titleEn: en['title'] as String?,
      subtitleEn: en['subtitle'] as String?,
      imageUrl: j['imageUrl'] as String?,
      overlay: j['overlay'] as bool? ?? true,
      state: j['state'] as String? ?? 'ACTIVE',
      startsAt: DateTime.tryParse(j['startsAt'] as String? ?? '')?.toLocal(),
      endsAt: DateTime.tryParse(j['endsAt'] as String? ?? '')?.toLocal(),
      linkType: j['linkType'] as String? ?? 'NONE',
      linkId: j['linkId'] as String?,
      linkName: j['linkName'] as String?,
      showApp: j['showApp'] as bool? ?? true,
      showWeb: j['showWeb'] as bool? ?? true,
      showTablet: j['showTablet'] as bool? ?? true,
    );
  }
}

class CarouselData {
  const CarouselData({required this.items, required this.maxSlides});
  final List<CarouselItem> items;
  final int maxSlides;

  factory CarouselData.fromJson(Json j) => CarouselData(
        items: ((j['items'] as List?) ?? const []).map((e) => CarouselItem.fromJson(e as Json)).toList(),
        maxSlides: (j['maxSlides'] as num?)?.toInt() ?? 8,
      );
}

final carouselApiProvider = Provider<CarouselApi>((ref) => CarouselApi(ref.watch(dioProvider)));
final carouselProvider = FutureProvider.autoDispose<CarouselData>((ref) => ref.watch(carouselApiProvider).list());

class CarouselApi {
  CarouselApi(this._dio);
  final Dio _dio;

  Future<T> _call<T>(Future<T> Function() request) async {
    try {
      return await request();
    } catch (error) {
      throw ApiException.from(error);
    }
  }

  FormData _image(Uint8List bytes, String filename) {
    final ext = filename.split('.').last.toLowerCase();
    final mime = ext == 'png' ? 'image/png' : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
    return FormData.fromMap({'file': MultipartFile.fromBytes(bytes, filename: filename, contentType: DioMediaType.parse(mime))});
  }

  Future<CarouselData> list() => _call(() async => CarouselData.fromJson((await _dio.get<Json>('/carousel')).data!));

  /// Devuelve el id del anuncio nuevo.
  Future<String> createBanner(Json data) => _call(() async => (await _dio.post<Json>('/carousel/banners', data: data)).data!['createdId'] as String);
  Future<void> updateBanner(String id, Json data) => _call(() => _dio.patch('/carousel/banners/$id', data: data));
  Future<void> deleteBanner(String id) => _call(() => _dio.delete('/carousel/banners/$id'));
  Future<void> setBannerImage(String id, Uint8List bytes, String filename) =>
      _call(() => _dio.post('/carousel/banners/$id/image', data: _image(bytes, filename)));
  Future<void> removeBannerImage(String id) => _call(() => _dio.delete('/carousel/banners/$id/image'));

  Future<void> updatePromotion(String id, Json data) => _call(() => _dio.patch('/carousel/promotions/$id', data: data));
  Future<void> setPromotionImage(String id, Uint8List bytes, String filename) =>
      _call(() => _dio.post('/carousel/promotions/$id/image', data: _image(bytes, filename)));
  Future<void> removePromotionImage(String id) => _call(() => _dio.delete('/carousel/promotions/$id/image'));

  Future<void> reorder(List<CarouselItem> items) =>
      _call(() => _dio.put('/carousel/order', data: {'items': [for (final i in items) {'kind': i.kind, 'id': i.id}]}));
}
