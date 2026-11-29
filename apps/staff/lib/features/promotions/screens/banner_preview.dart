import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Cómo se ve un banner en el carrusel del celular (300×130).
class BannerPreview extends StatelessWidget {
  const BannerPreview({
    super.key,
    required this.title,
    required this.isPromotion,
    this.imageUrl,
    this.imageBytes,
    this.overlay = true,
    this.width = 300,
  });

  final String title;
  final bool isPromotion;
  final String? imageUrl;
  final Uint8List? imageBytes;
  final bool overlay;
  final double width;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasImage = imageBytes != null || imageUrl != null;
    final showText = !hasImage || overlay;
    final background = isPromotion ? scheme.primary : scheme.surfaceContainerHighest;
    final foreground = hasImage ? Colors.white : (isPromotion ? scheme.onPrimary : scheme.onSurface);
    final height = width * 130 / 300;

    Widget? image;
    if (imageBytes != null) {
      image = Image.memory(imageBytes!, fit: BoxFit.cover);
    } else if (imageUrl != null) {
      image = Image.network(imageUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => ColoredBox(color: background));
    }

    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(width * 22 / 300),
        child: Stack(fit: StackFit.expand, children: [
          ColoredBox(color: background),
          if (image != null) image,
          if (hasImage && overlay)
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.center,
                  colors: [Color(0x99000000), Color(0x00000000)],
                ),
              ),
            ),
          if (showText)
            Padding(
              padding: EdgeInsets.all(width * 16 / 300),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  isPromotion ? 'PROMOCIÓN' : 'NOVEDAD',
                  style: TextStyle(color: foreground.withValues(alpha: 0.85), fontWeight: FontWeight.w800, fontSize: width * 12 / 300),
                ),
                const Spacer(),
                Text(
                  title.isEmpty ? 'Título del anuncio' : title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: foreground, fontWeight: FontWeight.w800, fontSize: width * 20 / 300, height: 1.1),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}
