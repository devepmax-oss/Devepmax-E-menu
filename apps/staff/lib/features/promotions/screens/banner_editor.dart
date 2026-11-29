import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../../core/ui/feedback.dart';
import '../../menu/data/menu_models.dart';
import '../../menu/menu_controller.dart';
import '../../menu/widgets/common.dart';
import '../data/carousel_api.dart';
import '../data/promotions_api.dart';
import 'banner_preview.dart';

Future<void> openBannerEditor(BuildContext context, {CarouselItem? banner}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => _BannerEditor(banner: banner),
  ));
}

class _BannerEditor extends ConsumerStatefulWidget {
  const _BannerEditor({this.banner});
  final CarouselItem? banner;

  @override
  ConsumerState<_BannerEditor> createState() => _BannerEditorState();
}

class _BannerEditorState extends ConsumerState<_BannerEditor> {
  final _formKey = GlobalKey<FormState>();
  CarouselItem? get _b => widget.banner;

  late final _titleEs = TextEditingController(text: _b?.title);
  late final _subEs = TextEditingController(text: _b?.subtitle);
  late final _titleEn = TextEditingController(text: _b?.titleEn);
  late final _subEn = TextEditingController(text: _b?.subtitleEn);
  String _lang = 'es';

  late final String? _imageUrl = _b?.imageUrl;
  Uint8List? _bytes;
  String _filename = 'banner.jpg';
  bool _removeImage = false;
  late bool _overlay = _b?.overlay ?? true;

  late DateTime? _startsAt = _b?.startsAt;
  late DateTime? _endsAt = _b?.endsAt;
  late String _linkType = _b?.linkType ?? 'NONE';
  late String? _linkId = _b?.linkId;
  late bool _app = _b?.showApp ?? true;
  late bool _web = _b?.showWeb ?? true;
  late bool _tablet = _b?.showTablet ?? true;
  late bool _active = _b?.state != 'INACTIVE';
  bool _saving = false;

  bool get _hasImage => _bytes != null || (_imageUrl != null && !_removeImage);

  @override
  void dispose() {
    for (final c in [_titleEs, _subEs, _titleEn, _subEn]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickImage() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2400);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    setState(() {
      _bytes = bytes;
      _filename = file.name;
      _removeImage = false;
    });
  }

  Future<void> _pickDate(bool start) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: (start ? _startsAt : _endsAt) ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _startsAt = DateTime(picked.year, picked.month, picked.day);
      } else {
        _endsAt = DateTime(picked.year, picked.month, picked.day, 23, 59, 59);
      }
    });
  }

  String? _clean(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _save() async {
    if (_titleEs.text.trim().isEmpty) {
      setState(() => _lang = 'es');
      showError(context, 'Escribe el título del anuncio');
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    if (!_app && !_web && !_tablet) {
      showError(context, 'Elige dónde se ve: app, web o tablet');
      return;
    }
    if (_linkType != 'NONE' && _linkId == null) {
      showError(context, 'Elige qué se abre al tocar el anuncio');
      return;
    }
    final data = <String, dynamic>{
      'title': _titleEs.text.trim(),
      'subtitle': _clean(_subEs),
      'translations': {
        'en': {'title': _clean(_titleEn), 'subtitle': _clean(_subEn)},
      },
      'overlay': _overlay,
      'linkType': _linkType,
      'linkId': _linkType == 'NONE' ? null : _linkId,
      'showApp': _app,
      'showWeb': _web,
      'showTablet': _tablet,
      'startsAt': _startsAt?.toUtc().toIso8601String(),
      'endsAt': _endsAt?.toUtc().toIso8601String(),
      'isActive': _active,
    };
    setState(() => _saving = true);
    try {
      final api = ref.read(carouselApiProvider);
      var id = _b?.id;
      if (id == null) {
        id = await api.createBanner(data);
      } else {
        await api.updateBanner(id, data);
      }
      if (_bytes != null) {
        await api.setBannerImage(id, _bytes!, _filename);
      } else if (_removeImage && _b?.imageUrl != null) {
        await api.removeBannerImage(id);
      }
      ref.invalidate(carouselProvider);
      if (mounted) {
        showSuccess(context, 'Anuncio guardado');
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final ok = await confirm(
      context,
      title: 'Eliminar "${_b!.title}"',
      message: 'Deja de salir en el carrusel. Si solo quieres quitarlo un tiempo, desactívalo.',
    );
    if (!ok) return;
    try {
      await ref.read(carouselApiProvider).deleteBanner(_b!.id);
      ref.invalidate(carouselProvider);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  List<DropdownMenuItem<String>> _targets(AdminMenu menu, List<Promotion> promotions) {
    switch (_linkType) {
      case 'PRODUCT':
        return [
          for (final c in menu.categories)
            for (final p in c.products.where((p) => p.isActive))
              DropdownMenuItem(value: p.id, child: Text('${p.name} · ${c.name}', overflow: TextOverflow.ellipsis)),
        ];
      case 'CATEGORY':
        return [for (final c in menu.categories.where((c) => c.isActive)) DropdownMenuItem(value: c.id, child: Text(c.name))];
      case 'PROMOTION':
        return [
          for (final p in promotions.where((p) => p.state != 'EXPIRED'))
            DropdownMenuItem(value: p.id, child: Text(p.name, overflow: TextOverflow.ellipsis)),
        ];
    }
    return const [];
  }

  Widget _card(String title, List<Widget> children) => Card(
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            ...children,
          ]),
        ),
      );

  Widget _dateButton(String label, DateTime? value, VoidCallback onPick, VoidCallback onClear) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      OutlinedButton.icon(
        onPressed: onPick,
        icon: const Icon(Icons.event_rounded),
        label: Text(value == null ? '$label: sin fecha' : '$label: ${DateFormat.yMMMd().format(value)}'),
      ),
      if (value != null) IconButton(tooltip: 'Quitar fecha', icon: const Icon(Icons.close_rounded), onPressed: onClear),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final menu = ref.watch(adminMenuProvider).value;
    final promotions = ref.watch(promotionsProvider).value ?? const <Promotion>[];
    final targets = menu == null ? const <DropdownMenuItem<String>>[] : _targets(menu, promotions);
    final linkValue = targets.any((t) => t.value == _linkId) ? _linkId : null;
    final isEs = _lang == 'es';

    return Scaffold(
      appBar: AppBar(
        title: Text(_b == null ? 'Nuevo anuncio' : 'Editar anuncio'),
        actions: [
          if (_b != null) IconButton(tooltip: 'Eliminar', icon: const Icon(Icons.delete_outline_rounded), onPressed: _saving ? null : _delete),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Guardar'),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(padding: const EdgeInsets.all(24), children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _card('Imagen', [
                  Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    FilledButton.tonalIcon(
                      onPressed: _pickImage,
                      icon: const Icon(Icons.add_photo_alternate_rounded),
                      label: Text(_hasImage ? 'Cambiar imagen' : 'Subir imagen'),
                    ),
                    if (_hasImage)
                      TextButton(
                        onPressed: () => setState(() {
                          _bytes = null;
                          _removeImage = true;
                        }),
                        child: const Text('Quitar'),
                      ),
                  ]),
                  const SizedBox(height: 8),
                  Text(
                    'Opcional. 1200×600 o parecido, JPG o PNG, hasta 8 MB. Deja lo importante al centro: '
                    'en el celular se recorta un poco a los lados.',
                    style: theme.textTheme.bodySmall,
                  ),
                  if (_hasImage)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Texto encima de la imagen'),
                      subtitle: const Text('Apágalo si tu diseño ya trae el texto.'),
                      value: _overlay,
                      onChanged: (v) => setState(() => _overlay = v),
                    ),
                ]),
                _card('Texto', [
                  Wrap(spacing: 8, children: [
                    ChoiceChip(label: const Text('Español'), selected: isEs, showCheckmark: false, onSelected: (_) => setState(() => _lang = 'es')),
                    ChoiceChip(label: const Text('English'), selected: !isEs, showCheckmark: false, onSelected: (_) => setState(() => _lang = 'en')),
                  ]),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: ValueKey('title-$_lang'),
                    controller: isEs ? _titleEs : _titleEn,
                    maxLength: 60,
                    decoration: InputDecoration(
                      labelText: isEs ? 'Título' : 'Title (English, optional)',
                      hintText: isEs ? 'Domingo: música en vivo' : 'Sunday: live music',
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    key: ValueKey('sub-$_lang'),
                    controller: isEs ? _subEs : _subEn,
                    maxLength: 90,
                    decoration: InputDecoration(
                      labelText: isEs ? 'Texto corto (opcional)' : 'Short text (English, optional)',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (!isEs) Text('Si lo dejas vacío, en inglés se muestra el texto en español.', style: theme.textTheme.bodySmall),
                ]),
                _card('Al tocarlo', [
                  FitSegmented(SegmentedButton<String>(
                    segments: [for (final e in bannerLinkLabels.entries) ButtonSegment(value: e.key, label: Text(e.value))],
                    selected: {_linkType},
                    onSelectionChanged: (s) => setState(() {
                      _linkType = s.first;
                      _linkId = null;
                    }),
                  )),
                  if (_linkType != 'NONE') ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey('target-$_linkType'),
                      initialValue: linkValue,
                      isExpanded: true,
                      items: targets,
                      decoration: InputDecoration(labelText: bannerLinkLabels[_linkType], border: const OutlineInputBorder()),
                      onChanged: (v) => setState(() => _linkId = v),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Si el plato se agota o se oculta, el anuncio deja de salir solo hasta que vuelva.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ]),
                _card('Cuándo y dónde', [
                  Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    _dateButton('Desde', _startsAt, () => _pickDate(true), () => setState(() => _startsAt = null)),
                    _dateButton('Hasta', _endsAt, () => _pickDate(false), () => setState(() => _endsAt = null)),
                  ]),
                  const SizedBox(height: 8),
                  CheckboxListTile(contentPadding: EdgeInsets.zero, title: const Text('App de clientes'), value: _app, onChanged: (v) => setState(() => _app = v ?? true)),
                  CheckboxListTile(contentPadding: EdgeInsets.zero, title: const Text('Web de pedidos'), value: _web, onChanged: (v) => setState(() => _web = v ?? true)),
                  CheckboxListTile(contentPadding: EdgeInsets.zero, title: const Text('Tablet de mesa'), value: _tablet, onChanged: (v) => setState(() => _tablet = v ?? true)),
                  SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Activo'), value: _active, onChanged: (v) => setState(() => _active = v)),
                ]),
                _card('Así se ve en el celular', [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: BannerPreview(
                      title: _titleEs.text.trim(),
                      isPromotion: false,
                      imageUrl: _removeImage ? null : _imageUrl,
                      imageBytes: _bytes,
                      overlay: _overlay,
                    ),
                  ),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
