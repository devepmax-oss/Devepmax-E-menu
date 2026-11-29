import 'dart:typed_data';

import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/ui/feedback.dart';
import '../../menu/widgets/common.dart';
import '../data/website_api.dart';

const _hints = {
  'heroTitle': 'Picadera dominicana, lista cuando tú digas.',
  'heroSubtitle': 'Chicharrón, tostones y más, hecho al momento. Pide para recoger o te lo llevamos.',
  'aboutTitle': 'Una frase que diga quiénes son',
  'aboutText': 'De dónde viene la receta, desde cuándo cocinan, qué los hace distintos…',
  'aboutQuote': 'Una frase del dueño o de la cocinera',
  'aboutQuoteAuthor': 'Nombre, cargo',
};
const _labels = {
  'heroTitle': 'Título principal',
  'heroSubtitle': 'Texto debajo del título',
  'aboutTitle': 'Título de la historia',
  'aboutText': 'La historia',
  'aboutQuote': 'Frase destacada',
  'aboutQuoteAuthor': 'Quién la dice',
};
const _limits = {'heroTitle': 90, 'heroSubtitle': 220, 'aboutTitle': 90, 'aboutText': 900, 'aboutQuote': 220, 'aboutQuoteAuthor': 80};

/// Página web del restaurante: portada, historia, galería, redes y el punto en el mapa.
/// Lo que se guarda aquí aparece en el inicio de la web de pedidos.
class WebsiteScreen extends ConsumerWidget {
  const WebsiteScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(websiteProvider);
    return async.when(
      loading: () => Scaffold(appBar: AppBar(title: const Text('Página web')), body: const Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(appBar: AppBar(title: const Text('Página web')), body: ErrorView(error: e, onRetry: () => ref.invalidate(websiteProvider))),
      data: (data) => _WebsiteForm(initial: data),
    );
  }
}

class _WebsiteForm extends ConsumerStatefulWidget {
  const _WebsiteForm({required this.initial});
  final WJson initial;

  @override
  ConsumerState<_WebsiteForm> createState() => _WebsiteFormState();
}

class _WebsiteFormState extends ConsumerState<_WebsiteForm> {
  late WJson _data = widget.initial;
  String _lang = 'es';
  bool _saving = false;
  bool _busy = false;

  late final Map<String, TextEditingController> _es = {
    for (final f in webTextFields) f: TextEditingController(text: widget.initial[f] as String? ?? ''),
  };
  late final Map<String, TextEditingController> _en = {
    for (final f in webTextFields)
      f: TextEditingController(text: ((widget.initial['translations'] as Map?)?['en'] as Map?)?[f] as String? ?? ''),
  };
  late final Map<String, TextEditingController> _social = {
    for (final (key, _) in socialNetworks) key: TextEditingController(text: (widget.initial['socialLinks'] as Map?)?[key] as String? ?? ''),
  };

  @override
  void dispose() {
    for (final c in [..._es.values, ..._en.values, ..._social.values]) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> get _gallery => ((_data['gallery'] as List?) ?? const []).cast<String>();

  Future<void> _run(Future<WJson> Function() action, {String? done}) async {
    setState(() => _busy = true);
    try {
      final updated = await action();
      if (!mounted) return;
      setState(() => _data = updated);
      if (done != null) showSuccess(context, done);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final api = ref.read(websiteApiProvider);
    try {
      final updated = await api.update({
        for (final f in webTextFields) f: _es[f]!.text.trim(),
        'translations': {
          'en': {for (final f in webTextFields) if (_en[f]!.text.trim().isNotEmpty) f: _en[f]!.text.trim()},
        },
        'socialLinks': {for (final (key, _) in socialNetworks) if (_social[key]!.text.trim().isNotEmpty) key: _social[key]!.text.trim()},
      });
      if (!mounted) return;
      setState(() => _data = updated);
      // Las redes vuelven ya como enlace completo.
      for (final (key, _) in socialNetworks) {
        _social[key]!.text = (updated['socialLinks'] as Map?)?[key] as String? ?? '';
      }
      showSuccess(context, 'Página web guardada');
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pick(Future<WJson> Function(Uint8List bytes, String name) send, String done) async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2400);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    await _run(() => send(bytes, file.name), done: done);
  }

  void _move(int from, int to) {
    final list = [..._gallery];
    final item = list.removeAt(from);
    list.insert(to, item);
    _run(() => ref.read(websiteApiProvider).update({'gallery': list}));
  }

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final api = ref.read(websiteApiProvider);
    final hero = _data['heroImageUrl'] as String?;
    final address = (_data['address'] as Map?) ?? const {};
    final located = address['lat'] != null && address['lng'] != null;
    final max = (_data['maxGallery'] as num?)?.toInt() ?? 12;
    final texts = _lang == 'es' ? _es : _en;

    Widget field(String key, {int lines = 1}) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: TextField(
            key: ValueKey('$_lang-$key'),
            controller: texts[key],
            maxLength: _limits[key],
            minLines: lines,
            maxLines: lines == 1 ? 1 : lines + 4,
            decoration: InputDecoration(
              labelText: '${_labels[key]}${_lang == 'en' ? ' (inglés)' : ''}',
              hintText: _lang == 'en' ? 'Si lo dejas vacío, se muestra en español' : _hints[key],
              alignLabelWithHint: lines > 1,
            ),
          ),
        );

    Widget section(String title, String? subtitle, List<Widget> children) => Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: t.line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            if (subtitle != null) ...[const SizedBox(height: 4), Text(subtitle, style: TextStyle(color: t.muted))],
            const SizedBox(height: 16),
            ...children,
          ]),
        );

    final langChips = Wrap(spacing: 8, children: [
      ChoiceChip(label: const Text('Español'), selected: _lang == 'es', showCheckmark: false, onSelected: (_) => setState(() => _lang = 'es')),
      ChoiceChip(label: const Text('English'), selected: _lang == 'en', showCheckmark: false, onSelected: (_) => setState(() => _lang = 'en')),
    ]);

    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(
        title: const Text('Página web'),
        actions: [
          if (_busy) const Padding(padding: EdgeInsets.all(16), child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Guardar'),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.all(pagePadding(context)),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Lo que guardes aquí aparece en el inicio de la web de pedidos.', style: TextStyle(color: t.muted)),
                const SizedBox(height: 16),
                section('Portada', 'La foto grande del inicio y la frase que la acompaña. Mejor una foto horizontal de tu comida.', [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: AspectRatio(
                      aspectRatio: 16 / 7,
                      child: hero == null
                          ? ColoredBox(color: t.surface2, child: Icon(Icons.image_rounded, size: 56, color: t.faint))
                          : Image.network(hero, fit: BoxFit.cover),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.tonalIcon(
                      onPressed: _busy ? null : () => _pick(api.uploadHero, 'Foto de portada lista'),
                      icon: const Icon(Icons.upload_rounded),
                      label: Text(hero == null ? 'Subir foto de portada' : 'Cambiar foto'),
                    ),
                    if (hero != null) TextButton(onPressed: _busy ? null : () => _run(api.removeHero), child: const Text('Quitar')),
                  ]),
                  const SizedBox(height: 18),
                  Align(alignment: Alignment.centerLeft, child: langChips),
                  const SizedBox(height: 14),
                  field('heroTitle'),
                  field('heroSubtitle', lines: 2),
                ]),
                section('Nuestra historia', 'Quiénes son y qué los hace distintos.', [
                  Align(alignment: Alignment.centerLeft, child: langChips),
                  const SizedBox(height: 14),
                  field('aboutTitle'),
                  field('aboutText', lines: 4),
                  field('aboutQuote', lines: 2),
                  field('aboutQuoteAuthor'),
                ]),
                section('Galería', 'Hasta $max fotos del local, la comida y el equipo. Usa las flechas para cambiar el orden.', [
                  Wrap(spacing: 12, runSpacing: 12, children: [
                    for (var i = 0; i < _gallery.length; i++)
                      SizedBox(
                        width: 168,
                        child: Column(children: [
                          ClipRRect(borderRadius: BorderRadius.circular(14), child: AspectRatio(aspectRatio: 4 / 3, child: Image.network(_gallery[i], fit: BoxFit.cover))),
                          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                            IconButton(tooltip: 'Antes', onPressed: _busy || i == 0 ? null : () => _move(i, i - 1), icon: const Icon(Icons.chevron_left_rounded)),
                            IconButton(
                              tooltip: 'Quitar foto',
                              onPressed: _busy ? null : () => _run(() => api.removePhoto(_gallery[i]), done: 'Foto quitada'),
                              icon: Icon(Icons.delete_outline_rounded, color: t.danger),
                            ),
                            IconButton(tooltip: 'Después', onPressed: _busy || i == _gallery.length - 1 ? null : () => _move(i, i + 1), icon: const Icon(Icons.chevron_right_rounded)),
                          ]),
                        ]),
                      ),
                    if (_gallery.length < max)
                      SizedBox(
                        width: 168,
                        child: AspectRatio(
                          aspectRatio: 4 / 3,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                            onPressed: _busy ? null : () => _pick(api.addPhoto, 'Foto agregada'),
                            child: const Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.add_photo_alternate_rounded), SizedBox(height: 6), Text('Agregar foto')]),
                          ),
                        ),
                      ),
                  ]),
                ]),
                section('Redes sociales', 'Escribe el usuario (@gopicadera) o pega el enlace.', [
                  for (final (key, label) in socialNetworks)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: TextField(controller: _social[key], decoration: InputDecoration(labelText: label, hintText: '@usuario')),
                    ),
                ]),
                section('Ubicación en el mapa', 'El inicio de la web muestra un mapa con tu local y el botón "Cómo llegar".', [
                  Text(
                    [address['line'], address['city'], address['state'], address['zipCode']].where((x) => x != null && '$x'.isNotEmpty).join(', ').ifEmpty('Sin dirección: escríbela en Ajustes → Contacto y dirección.'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Row(children: [
                    Icon(located ? Icons.check_circle_rounded : Icons.location_off_rounded, color: located ? t.success : t.muted, size: 20),
                    const SizedBox(width: 8),
                    Expanded(child: Text(located ? 'Ubicada en el mapa' : 'Todavía no está ubicada en el mapa', style: TextStyle(color: located ? t.success : t.muted))),
                  ]),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.tonalIcon(
                      onPressed: _busy ? null : () => _run(api.locate, done: 'Dirección ubicada en el mapa'),
                      icon: const Icon(Icons.my_location_rounded),
                      label: Text(located ? 'Volver a ubicar' : 'Ubicar mi dirección'),
                    ),
                    if (located)
                      TextButton.icon(
                        onPressed: () => launchUrl(Uri.parse('https://www.openstreetmap.org/?mlat=${address['lat']}&mlon=${address['lng']}#map=18/${address['lat']}/${address['lng']}'),
                            mode: LaunchMode.externalApplication),
                        icon: const Icon(Icons.map_rounded),
                        label: const Text('Ver en el mapa'),
                      ),
                  ]),
                ]),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
