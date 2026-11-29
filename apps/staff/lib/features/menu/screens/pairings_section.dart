import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/feedback.dart';
import '../data/menu_api.dart';
import '../data/menu_models.dart';
import '../menu_controller.dart';

const _maxPairs = 3;

class _Pick {
  _Pick({this.productId, this.categoryId, required this.name});
  final String? productId;
  final String? categoryId;
  final String name;
  bool get isCategory => categoryId != null;
  Json toJson() => productId != null ? {'productId': productId} : {'categoryId': categoryId};
}

/// "Va bien con": hasta 3 platos o categorías que se ofrecen junto a este plato en la web,
/// la tablet de mesa y como recordatorio en Caja. Se guarda aparte del resto de la ficha.
class PairingsSection extends ConsumerStatefulWidget {
  const PairingsSection({super.key, required this.productId});
  final String productId;

  @override
  ConsumerState<PairingsSection> createState() => _PairingsSectionState();
}

class _PairingsSectionState extends ConsumerState<PairingsSection> {
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  String? _error;
  bool _autoFill = true;
  final List<_Pick> _items = [];
  List<Json> _together = const [];
  int _ordersWith = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref.read(menuApiProvider).getPairings(widget.productId);
      if (!mounted) return;
      setState(() => _apply(data));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _apply(Json data) {
    _autoFill = data['autoFill'] as bool? ?? true;
    _items
      ..clear()
      ..addAll([
        for (final i in (data['items'] as List? ?? const []).cast<Json>())
          _Pick(productId: i['productId'] as String?, categoryId: i['categoryId'] as String?, name: i['name'] as String? ?? ''),
      ]);
    _together = (data['together'] as List? ?? const []).cast<Json>();
    _ordersWith = (data['ordersWithProduct'] as num?)?.toInt() ?? 0;
    _dirty = false;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final data = await ref.read(menuApiProvider).setPairings(widget.productId, {
        'autoFill': _autoFill,
        'items': [for (final i in _items) i.toJson()],
      });
      if (!mounted) return;
      setState(() => _apply(data));
      showSuccess(context, 'Sugerencias guardadas');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _change(VoidCallback fn) => setState(() {
        fn();
        _dirty = true;
      });

  Future<void> _addProduct(AdminMenu menu) async {
    final taken = {for (final i in _items) i.productId};
    final products = [
      for (final c in menu.categories)
        for (final p in c.products)
          if (p.isActive && p.id != widget.productId && !taken.contains(p.id)) (p, c.name),
    ];
    final picked = await showDialog<Product>(
      context: context,
      builder: (_) => _ProductPicker(products: products),
    );
    if (picked != null) _change(() => _items.add(_Pick(productId: picked.id, name: picked.name)));
  }

  Future<void> _addCategory(AdminMenu menu) async {
    final taken = {for (final i in _items) i.categoryId};
    final categories = [for (final c in menu.categories) if (c.isActive && !taken.contains(c.id)) c];
    final picked = await showDialog<Category>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Elegir categoría'),
        children: [
          if (categories.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No hay más categorías.')),
          for (final c in categories)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(c),
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(c.name)),
            ),
        ],
      ),
    );
    if (picked != null) _change(() => _items.add(_Pick(categoryId: picked.id, name: picked.name)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
    if (_error != null) {
      return Row(children: [
        Expanded(child: Text('No se pudieron cargar las sugerencias: $_error')),
        TextButton(onPressed: _load, child: const Text('Reintentar')),
      ]);
    }
    final menu = ref.watch(adminMenuProvider).value;
    final full = _items.length >= _maxPairs;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Se ofrecen en la web, en la tablet de mesa y como recordatorio en Caja. '
          'Hasta $_maxPairs; nunca se sugiere algo agotado. De una categoría se ofrece su plato más pedido.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < _items.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Icon(_items[i].isCategory ? Icons.category_outlined : Icons.restaurant_outlined),
              title: Text(_items[i].name),
              subtitle: Text(_items[i].isCategory ? 'Categoría (su plato más pedido)' : 'Plato'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: 'Subir',
                  onPressed: i == 0 ? null : () => _change(() => _items.insert(i - 1, _items.removeAt(i))),
                  icon: const Icon(Icons.arrow_upward),
                ),
                IconButton(
                  tooltip: 'Quitar',
                  onPressed: () => _change(() => _items.removeAt(i)),
                  icon: const Icon(Icons.close),
                ),
              ]),
            ),
          ),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            onPressed: full || menu == null ? null : () => _addProduct(menu),
            icon: const Icon(Icons.add),
            label: const Text('Agregar plato'),
          ),
          OutlinedButton.icon(
            onPressed: full || menu == null ? null : () => _addCategory(menu),
            icon: const Icon(Icons.add),
            label: const Text('Agregar categoría'),
          ),
        ]),
        if (full) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Ya tienes $_maxPairs.', style: theme.textTheme.bodySmall)),
        const SizedBox(height: 8),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _autoFill,
          onChanged: (v) => _change(() => _autoFill = v ?? true),
          title: const Text('Completar con lo que se pide junto'),
          subtitle: const Text('Si eliges menos de 3, se completa con lo que los clientes piden junto a este plato '
              '(últimos 90 días, de otra categoría) y luego con lo más pedido.'),
        ),
        if (_together.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Con este plato la gente pide', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text('En $_ordersWith órdenes de los últimos 90 días.', style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          for (final t in _together)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                SizedBox(width: 150, child: Text(t['name'] as String, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 8),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: ((t['percent'] as num?) ?? 0).clamp(0, 100) / 100,
                      minHeight: 10,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(width: 48, child: Text('${t['percent']} %', textAlign: TextAlign.right)),
              ]),
            ),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonal(
            onPressed: !_dirty || _saving ? null : _save,
            child: Text(_saving ? 'Guardando…' : 'Guardar sugerencias'),
          ),
        ),
      ],
    );
  }
}

class _ProductPicker extends StatefulWidget {
  const _ProductPicker({required this.products});
  final List<(Product, String)> products;

  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = q.isEmpty ? widget.products : widget.products.where((e) => e.$1.name.toLowerCase().contains(q)).toList();
    return AlertDialog(
      title: const Text('Elegir plato'),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(children: [
          TextField(
            autofocus: true,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar plato'),
            onChanged: (v) => setState(() => _q = v),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('Sin resultados'))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (context, i) => ListTile(
                      title: Text(list[i].$1.name),
                      subtitle: Text(list[i].$2),
                      onTap: () => Navigator.of(context).pop(list[i].$1),
                    ),
                  ),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar'))],
    );
  }
}
