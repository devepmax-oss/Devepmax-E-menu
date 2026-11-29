import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../data/account.dart';
import '../data/cart.dart';
import '../data/providers.dart';
import '../ui/widgets.dart';
import 'cart_sheet.dart';
import 'login_screen.dart';

const _monthsEs = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
const _monthsEn = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

/// Pestaña Cuenta: entrar, puntos y premios, mis pedidos con Repetir, direcciones, datos e idioma.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountProvider);
    return SafeArea(
      child: account.restoring && account.profile == null
          ? const Center(child: CircularProgressIndicator())
          : account.signedIn
              ? _SignedIn(profile: account.profile!)
              : const _SignedOut(),
    );
  }
}

class _LanguagePicker extends ConsumerWidget {
  const _LanguagePicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(langProvider);
    return SegmentedButton<String>(
      showSelectedIcon: false,
      segments: const [ButtonSegment(value: 'es', label: Text('Español')), ButtonSegment(value: 'en', label: Text('English'))],
      selected: {lang},
      onSelectionChanged: (s) {
        ref.read(langProvider.notifier).set(s.first);
        if (ref.read(accountProvider).signedIn) ref.read(accountProvider.notifier).update({'lang': s.first}).ignore();
      },
    );
  }
}

class _SignedOut extends ConsumerWidget {
  const _SignedOut();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    return ListView(padding: const EdgeInsets.all(18), children: [
      Text(context.tr('Cuenta', 'Account'), style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: t.surface2, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Icon(Icons.stars_rounded, size: 40, color: t.accentText),
          const SizedBox(height: 10),
          Text(context.tr('Suma puntos y pide más rápido', 'Earn points and order faster'), style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            context.tr('Con tu cuenta ganas puntos en cada compra, guardas tus direcciones y repites tus pedidos con un toque.',
                'With an account you earn points on every order, save your addresses and reorder with one tap.'),
            style: TextStyle(color: t.muted, height: 1.4),
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            onPressed: () => openLogin(context),
            child: Text(context.tr('Entrar con mi teléfono o email', 'Sign in with phone or email')),
          ),
        ]),
      ),
      const SizedBox(height: 24),
      Text(context.tr('Idioma', 'Language'), style: const TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      const _LanguagePicker(),
    ]);
  }
}

class _SignedIn extends ConsumerWidget {
  const _SignedIn({required this.profile});
  final Profile profile;

  Future<void> _run(BuildContext context, Future<void> Function() action, {String? done}) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      if (done != null) messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final controller = ref.read(accountProvider.notifier);
    final loyalty = ref.watch(loyaltyProvider).value;
    final history = ref.watch(historyProvider);
    final lang = context.lang;

    return RefreshIndicator(
      onRefresh: () async {
        await controller.refresh();
        ref.invalidate(loyaltyProvider);
        ref.invalidate(historyProvider);
      },
      child: ListView(padding: const EdgeInsets.fromLTRB(18, 12, 18, 32), children: [
        Text(profile.needsName ? context.tr('Hola', 'Hello') : context.tr('Hola, ${profile.firstName}', 'Hi, ${profile.firstName}'),
            style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
        Text(profile.phone ?? profile.email ?? '', style: TextStyle(color: t.muted)),
        if (profile.needsName) ...[
          const SizedBox(height: 12),
          _NameCard(onSave: (name) => _run(context, () => controller.update({'name': name}))),
        ],

        // ───── Puntos y premios ─────
        if (loyalty != null && loyalty['enabled'] == true) ...[
          const SizedBox(height: 16),
          _PointsCard(loyalty: loyalty),
          for (final r in (loyalty['rewards'] as List? ?? const []).cast<Json>())
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              decoration: BoxDecoration(color: t.surface2, borderRadius: BorderRadius.circular(18), border: Border.all(color: t.accent.withValues(alpha: 0.5))),
              child: Row(children: [
                Icon(Icons.card_giftcard_rounded, color: t.accentText),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${r['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    if (r['endsAt'] != null)
                      Text(context.tr('Vence el ${_date(r['endsAt'] as String, lang)}', 'Expires ${_date(r['endsAt'] as String, lang)}'), style: TextStyle(color: t.muted, fontSize: 12.5)),
                  ]),
                ),
                FilledButton.tonal(
                  onPressed: () {
                    ref.read(pendingCouponProvider.notifier).set(r['code'] as String);
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('Listo: se aplica al pagar tu próximo pedido.', 'Done: it will be applied at checkout.'))));
                  },
                  child: Text(context.tr('Usar', 'Use')),
                ),
              ]),
            ),
          if (loyalty['birthdayRewardEnabled'] == true && profile.birthday == null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.cake_rounded),
                label: Text(context.tr('Dinos tu cumpleaños y recibe un regalo', 'Tell us your birthday and get a gift')),
                onPressed: () async {
                  final b = await _pickBirthday(context);
                  if (b != null && context.mounted) {
                    await _run(context, () => controller.update({'birthMonth': b.month, 'birthDay': b.day}), done: context.tr('Cumpleaños guardado', 'Birthday saved'));
                    ref.invalidate(loyaltyProvider);
                  }
                },
              ),
            ),
        ],

        // ───── Mis pedidos ─────
        const SizedBox(height: 24),
        Text(context.tr('Mis pedidos', 'My orders'), style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        history.when(
          loading: () => const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          error: (e, _) => Text('$e', style: TextStyle(color: t.danger)),
          data: (list) => list.isEmpty
              ? Text(context.tr('Todavía no tienes pedidos en tu cuenta.', 'You have no orders on your account yet.'), style: TextStyle(color: t.muted))
              : Column(children: [for (final e in list.take(10)) _HistoryTile(entry: e)]),
        ),

        // ───── Direcciones ─────
        const SizedBox(height: 24),
        Row(children: [
          Expanded(child: Text(context.tr('Mis direcciones', 'My addresses'), style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
          TextButton.icon(
            onPressed: profile.addresses.length >= 10
                ? null
                : () async {
                    final body = await showDialog<Json>(context: context, builder: (_) => const _AddressDialog());
                    if (body != null && context.mounted) await _run(context, () => controller.addAddress(body), done: context.tr('Dirección guardada', 'Address saved'));
                  },
            icon: const Icon(Icons.add_rounded),
            label: Text(context.tr('Agregar', 'Add')),
          ),
        ]),
        if (profile.addresses.isEmpty) Text(context.tr('Se guardan al pagar un delivery o aquí.', 'They are saved at delivery checkout or here.'), style: TextStyle(color: t.muted)),
        for (final a in profile.addresses)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.place_outlined),
            title: Text(a.label?.isNotEmpty == true ? a.label! : a.street),
            subtitle: Text(a.oneLine),
            trailing: IconButton(
              tooltip: context.tr('Borrar', 'Delete'),
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () => _run(context, () => controller.removeAddress(a.id)),
            ),
          ),

        // ───── Datos y ajustes ─────
        const SizedBox(height: 16),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: profile.marketingOptIn,
          onChanged: (v) => _run(context, () => controller.update({'marketingOptIn': v})),
          title: Text(context.tr('Recibir promociones', 'Get promotions')),
          subtitle: Text(context.tr('Ofertas del restaurante por SMS o email. Puedes quitarlo cuando quieras.', 'Restaurant offers by SMS or email. Turn off anytime.')),
        ),
        if (profile.birthday case final b?)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.cake_outlined),
            title: Text(context.tr('Cumpleaños', 'Birthday')),
            subtitle: Text(lang == 'en' ? '${_monthsEn[b.month - 1]} ${b.day}' : '${b.day} de ${_monthsEs[b.month - 1]}'),
          ),
        const SizedBox(height: 8),
        Text(context.tr('Idioma', 'Language'), style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        const _LanguagePicker(),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: () => controller.logout(),
          icon: const Icon(Icons.logout_rounded),
          label: Text(context.tr('Salir de mi cuenta', 'Sign out')),
        ),
      ]),
    );
  }

  static String _date(String iso, String lang) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '';
    return lang == 'en' ? '${_monthsEn[d.month - 1]} ${d.day}' : '${d.day} de ${_monthsEs[d.month - 1]}';
  }

  Future<({int month, int day})?> _pickBirthday(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(2000, now.month, now.day),
      firstDate: DateTime(1920),
      lastDate: DateTime(now.year, 12, 31),
      helpText: context.tr('Tu cumpleaños (solo usamos el día y el mes)', 'Your birthday (we only use day and month)'),
    );
    return picked == null ? null : (month: picked.month, day: picked.day);
  }
}

class _PointsCard extends StatelessWidget {
  const _PointsCard({required this.loyalty});
  final Json loyalty;

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final points = (loyalty['points'] as num? ?? 0).toInt();
    final goal = (loyalty['rewardPoints'] as num? ?? 0).toInt();
    final toNext = (loyalty['toNextReward'] as num? ?? 0).toInt();
    final reward = parseMoney(loyalty['rewardAmount']);
    final progress = goal <= 0 ? 0.0 : ((goal - toNext) / goal).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: t.surface2, borderRadius: BorderRadius.circular(22), border: Border.all(color: t.accent.withValues(alpha: 0.4))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(context.tr('MIS PUNTOS', 'MY POINTS'), style: TextStyle(color: t.accentText, fontWeight: FontWeight.w800, fontSize: 13))),
          Text(context.tr('${loyalty['pointsPerDollar']} por dólar', '${loyalty['pointsPerDollar']} per dollar'), style: TextStyle(color: t.muted, fontSize: 12.5)),
        ]),
        const SizedBox(height: 4),
        Text(context.tr('$points puntos', '$points points'), style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: progress, minHeight: 10, backgroundColor: t.surface3, color: t.accent)),
        const SizedBox(height: 6),
        Text(context.tr('Te faltan $toNext puntos para ${formatMoney(reward)} de premio', '$toNext more points for a ${formatMoney(reward)} reward'), style: TextStyle(color: t.muted)),
      ]),
    );
  }
}

class _HistoryTile extends ConsumerWidget {
  const _HistoryTile({required this.entry});
  final Json entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BrandTokens.of(context);
    final items = [for (final i in entry['items'] as List? ?? const []) '${(i as Json)['quantity']}× ${i['name']}'];
    final date = DateTime.tryParse(entry['date'] as String? ?? '')?.toLocal();
    final kind = switch (entry['kind']) {
      'DELIVERY' => context.tr('Delivery', 'Delivery'),
      'PICKUP' => context.tr('Recoger', 'Pickup'),
      'TABLE' => context.tr('Mesa ${entry['table'] ?? ''}', 'Table ${entry['table'] ?? ''}'),
      _ => context.tr('En el local', 'In store'),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: t.line)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(items.join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text('${date == null ? '' : '${date.day}/${date.month}/${date.year} · '}$kind · ${formatMoney(parseMoney(entry['total']))}', style: TextStyle(color: t.muted, fontSize: 12.5)),
          ]),
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: () {
            final menu = ref.read(menuProvider).value;
            if (menu == null) return;
            final r = reorder(entry, menu, ref.read(cartProvider.notifier));
            final messenger = ScaffoldMessenger.of(context);
            if (r.added == 0) {
              messenger.showSnackBar(SnackBar(content: Text(context.tr('Nada de ese pedido está disponible hoy.', 'None of that order is available today.'))));
              return;
            }
            messenger.showSnackBar(SnackBar(
              content: Text(r.skipped > 0
                  ? context.tr('Agregado a tu pedido. ${r.skipped} cosa(s) ya no están disponibles.', 'Added to your order. ${r.skipped} item(s) are no longer available.')
                  : context.tr('Agregado a tu pedido.', 'Added to your order.')),
            ));
            showCartSheet(context);
          },
          child: Text(context.tr('Repetir', 'Reorder')),
        ),
      ]),
    );
  }
}

class _NameCard extends StatefulWidget {
  const _NameCard({required this.onSave});
  final Future<void> Function(String name) onSave;

  @override
  State<_NameCard> createState() => _NameCardState();
}

class _NameCardState extends State<_NameCard> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Expanded(child: TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: context.tr('¿Cómo te llamas?', 'What is your name?')))),
      const SizedBox(width: 8),
      FilledButton(onPressed: () => _name.text.trim().length >= 2 ? widget.onSave(_name.text.trim()) : null, child: Text(context.tr('Guardar', 'Save'))),
    ]);
  }
}

class _AddressDialog extends StatefulWidget {
  const _AddressDialog();

  @override
  State<_AddressDialog> createState() => _AddressDialogState();
}

class _AddressDialogState extends State<_AddressDialog> {
  final _label = TextEditingController();
  final _street = TextEditingController();
  final _city = TextEditingController();
  final _state = TextEditingController();
  final _zip = TextEditingController();
  String? _error;

  @override
  void dispose() {
    for (final c in [_label, _street, _city, _state, _zip]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (_street.text.trim().length < 3 || _city.text.trim().length < 2 || _state.text.trim().length < 2 || !RegExp(r'^\d{5}(-\d{4})?$').hasMatch(_zip.text.trim())) {
      setState(() => _error = context.tr('Revisa la calle, ciudad, estado y código postal (5 dígitos).', 'Check the street, city, state and ZIP (5 digits).'));
      return;
    }
    Navigator.pop<Json>(context, {
      if (_label.text.trim().isNotEmpty) 'label': _label.text.trim(),
      'street': _street.text.trim(),
      'city': _city.text.trim(),
      'state': _state.text.trim(),
      'zipCode': _zip.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(context.tr('Nueva dirección', 'New address')),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: _label, decoration: InputDecoration(labelText: context.tr('Nombre (Casa, Trabajo…) opcional', 'Label (Home, Work…) optional'))),
        TextField(controller: _street, decoration: InputDecoration(labelText: context.tr('Calle, número y apartamento', 'Street, number and apt'))),
        TextField(controller: _city, decoration: InputDecoration(labelText: context.tr('Ciudad', 'City'))),
        TextField(controller: _state, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: context.tr('Estado', 'State'))),
        TextField(controller: _zip, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: context.tr('Código postal', 'ZIP code'))),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: NoticeBar(_error!, tone: DmTone.danger, icon: Icons.error_outline_rounded)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('Cancelar', 'Cancel'))),
        FilledButton(onPressed: _save, child: Text(context.tr('Guardar', 'Save'))),
      ],
    );
  }
}
