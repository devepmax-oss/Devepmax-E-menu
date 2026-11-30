import 'dart:convert';

import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/payments.dart';
import '../core/push.dart';
import '../data/account.dart';
import '../data/cart.dart';
import '../data/checkout.dart';
import '../data/models.dart';
import '../data/providers.dart';
import '../ui/widgets.dart';
import 'cart_sheet.dart';
import 'order_done_screen.dart';

Future<void> openCheckout(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CheckoutScreen()));

final _phone = RegExp(r'^[0-9+()\-.\s]{7,20}$');
final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
final _zip = RegExp(r'^\d{5}(-\d{4})?$');

/// Pago en 3 pasos: Tus datos → Entrega o Recoger → Pago.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  int _step = 0;
  bool _showErrors = false;
  bool _busy = false;
  String? _error;

  final _name = TextEditingController();
  final _phoneCtl = TextEditingController();
  final _emailCtl = TextEditingController();
  final _street = TextEditingController();
  final _city = TextEditingController();
  final _state = TextEditingController();
  final _zipCtl = TextEditingController();
  final _instructions = TextEditingController();
  final _notes = TextEditingController();
  final _coupon = TextEditingController();
  String _appliedCoupon = '';

  bool _later = false;
  String? _slotAt;
  int _tip = 1; // índice: 0 = sin propina, 1.. = porcentajes sugeridos
  String? _method;

  /// Mismo identificador mientras no se cree el pedido: tocar dos veces no lo duplica.
  final String _requestId = newRequestId();

  /// Pedido ya creado que espera el pago (si el cliente cerró la hoja de pago).
  PlacedOrder? _placed;

  /// Con cuenta: guardar la dirección del delivery para la próxima vez.
  bool _saveAddress = true;

  @override
  void initState() {
    super.initState();
    loadCustomerInfo().then((c) {
      if (!mounted) return;
      _name.text = c.name;
      _phoneCtl.text = c.phone;
      _emailCtl.text = c.email;
      _street.text = c.street;
      _city.text = c.city;
      _state.text = c.state;
      _zipCtl.text = c.zipCode;
      _instructions.text = c.instructions;
      // Con cuenta, los datos salen de la cuenta.
      final profile = ref.read(accountProvider).profile;
      if (profile != null) {
        if (!profile.needsName) _name.text = profile.name;
        if (profile.phone != null) _phoneCtl.text = profile.phone!;
        if (profile.email != null) _emailCtl.text = profile.email!;
      }
      // Premio elegido en Cuenta → "Usar".
      final pending = ref.read(pendingCouponProvider);
      if (pending != null) {
        _coupon.text = pending;
        _appliedCoupon = pending;
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _phoneCtl, _emailCtl, _street, _city, _state, _zipCtl, _instructions, _notes, _coupon]) {
      c.dispose();
    }
    super.dispose();
  }

  // ───────── Validación por paso ─────────

  Map<String, String> _detailErrors(String lang) {
    String t(String es, String en) => lang == 'en' ? en : es;
    return {
      if (_name.text.trim().length < 2) 'name': t('Escribe tu nombre', 'Enter your name'),
      if (!_phone.hasMatch(_phoneCtl.text.trim())) 'phone': t('Escribe un teléfono válido', 'Enter a valid phone number'),
      if (_emailCtl.text.trim().isNotEmpty && !_email.hasMatch(_emailCtl.text.trim())) 'email': t('Email inválido', 'Invalid email'),
    };
  }

  Map<String, String> _deliveryErrors(String lang, Fulfillment mode) {
    String t(String es, String en) => lang == 'en' ? en : es;
    return {
      if (mode == Fulfillment.delivery) ...{
        if (_street.text.trim().length < 3) 'street': t('Escribe la calle y número', 'Enter the street address'),
        if (_city.text.trim().length < 2) 'city': t('Escribe la ciudad', 'Enter the city'),
        if (_state.text.trim().length < 2) 'state': t('Escribe el estado', 'Enter the state'),
        if (!_zip.hasMatch(_zipCtl.text.trim())) 'zip': t('Código postal de 5 dígitos', '5-digit ZIP code'),
      },
      if (_later && _slotAt == null) 'slot': t('Elige la hora', 'Choose a time'),
    };
  }

  void _next(Fulfillment mode) {
    final lang = context.lang;
    final errors = _step == 0 ? _detailErrors(lang) : _deliveryErrors(lang, mode);
    if (errors.isNotEmpty) {
      setState(() => _showErrors = true);
      return;
    }
    setState(() {
      _showErrors = false;
      _step += 1;
    });
  }

  // ───────── Pagar ─────────

  Future<void> _submit({required RestaurantConfig config, required Fulfillment mode, required double tip}) async {
    final lang = context.lang;
    if (_detailErrors(lang).isNotEmpty) return setState(() => _step = 0);
    if (_deliveryErrors(lang, mode).isNotEmpty) return setState(() => _step = 1);
    final method = _method;
    if (method == null) return setState(() => _showErrors = true);

    final t = BrandTokens.of(context);
    final dio = ref.read(dioProvider);
    final cart = ref.read(cartProvider);
    final notHere = context.tr('El pago con tarjeta no está disponible aquí.', 'Card payment is not available here.');
    final notCharged = context.tr('No se hizo el cobro. Tu pedido queda guardado 30 minutos: desliza otra vez para pagar.',
        'You were not charged. Your order is saved for 30 minutes: slide again to pay.');
    final navigator = Navigator.of(context);
    final signedIn = ref.read(accountProvider).signedIn;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final placed = _placed ??
          await placeOrder(dio, {
            'clientRequestId': _requestId,
            'fulfillmentType': mode.api,
            'items': cart.orderLines,
            'customer': {
              'name': _name.text.trim(),
              'phone': _phoneCtl.text.trim(),
              if (_emailCtl.text.trim().isNotEmpty) 'email': _emailCtl.text.trim(),
            },
            if (mode == Fulfillment.delivery)
              'deliveryAddress': {
                'street': _street.text.trim(),
                'city': _city.text.trim(),
                'state': _state.text.trim(),
                'zipCode': _zipCtl.text.trim(),
                if (_instructions.text.trim().isNotEmpty) 'instructions': _instructions.text.trim(),
              },
            if (mode == Fulfillment.delivery && signedIn && _saveAddress) 'saveAddress': true,
            if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
            if (tip > 0) 'tipAmount': tip,
            if (_appliedCoupon.isNotEmpty) 'couponCode': _appliedCoupon,
            'paymentMethod': method,
            if (_later && _slotAt != null) 'scheduledFor': _slotAt,
          });
      _placed = placed;
      await saveCustomerInfo(CustomerInfo(
        name: _name.text.trim(),
        phone: _phoneCtl.text.trim(),
        email: _emailCtl.text.trim(),
        street: _street.text.trim(),
        city: _city.text.trim(),
        state: _state.text.trim(),
        zipCode: _zipCtl.text.trim(),
        instructions: _instructions.text.trim(),
      ));

      var order = placed.order;
      if (placed.needsPayment) {
        final key = placed.publishableKey;
        if (key == null || !nativePaySupported) {
          throw ApiException(notHere);
        }
        final result = await presentPaymentSheet(
          publishableKey: key,
          clientSecret: placed.clientSecret!,
          merchantName: config.name,
          dark: t.isDark,
          primary: t.primary,
        );
        if (result == PayResult.cancelled) {
          if (mounted) setState(() => _error = notCharged);
          return;
        }
        order = await confirmPayment(dio, placed.code);
      }

      await ref.read(myOrdersProvider.notifier).add(placed.code, placed.number);
      // Avisos del pedido (pide permiso la primera vez; si no hay Firebase, no pasa nada).
      ref.read(pushProvider).watch(placed.code).ignore();
      ref.read(cartProvider.notifier).clear();
      if (signedIn) {
        ref.read(pendingCouponProvider.notifier).set(null);
        ref.invalidate(historyProvider);
        ref.invalidate(loyaltyProvider);
        ref.read(accountProvider.notifier).refresh().ignore();
      }
      if (!mounted) return;
      await navigator.pushReplacement(MaterialPageRoute<void>(builder: (_) => OrderDoneScreen(order: order)));
    } catch (e) {
      if (mounted) setState(() => _error = '$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    final text = Theme.of(context).textTheme;
    final lang = context.lang;
    final config = ref.watch(configProvider).value;
    final cart = ref.watch(cartProvider);
    final profile = ref.watch(accountProvider).profile;
    if (config == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final mode = effectiveMode(cart, config);

    // Propina sobre lo consumido (después de promociones), con los porcentajes de Ajustes.
    final base = ref.watch(cartQuoteProvider(mode)).value;
    final consumed = base == null ? cart.estimate : base.subtotal - base.discountTotal;
    final presets = config.tipPresets;
    final tipPct = _tip == 0 || _tip > presets.length ? 0 : presets[_tip - 1];
    final tip = (consumed * tipPct).round() / 100;

    final quoteKey = jsonEncode({
      'fulfillmentType': mode.api,
      'items': cart.orderLines,
      if (tip > 0) 'tipAmount': tip,
      if (_appliedCoupon.isNotEmpty) 'couponCode': _appliedCoupon,
      if (_appliedCoupon.isNotEmpty && _phoneCtl.text.trim().isNotEmpty) 'phone': _phoneCtl.text.trim(),
    });
    final quoteAsync = cart.lines.isEmpty ? null : ref.watch(checkoutQuoteProvider(quoteKey));
    final quote = quoteAsync?.value;

    final cardOk = (config.raw['payments'] as Json?)?['card'] == true;
    final payAtPickupOk = mode == Fulfillment.pickup && ((config.raw['payments'] as Json?)?['payAtPickup'] ?? true) == true;
    final methods = <({String id, String label, String note, bool enabled})>[
      if (cardOk)
        (
          id: 'card',
          label: defaultTargetPlatformIsIos(context) ? 'Apple Pay · ${context.tr('tarjeta', 'card')}' : 'Google Pay · ${context.tr('tarjeta', 'card')}',
          note: nativePaySupported ? context.tr('Pago seguro con Stripe', 'Secure payment with Stripe') : context.tr('Disponible en el teléfono', 'Available on the phone app'),
          enabled: nativePaySupported,
        ),
      if (payAtPickupOk) (id: 'pay_at_pickup', label: context.tr('Pagar al recoger', 'Pay at pickup'), note: context.tr('Efectivo o tarjeta en el local', 'Cash or card at the restaurant'), enabled: true),
    ];
    if (_method != null && !methods.any((m) => m.id == _method && m.enabled)) _method = null;
    _method ??= methods.where((m) => m.enabled).map((m) => m.id).firstOrNull;

    final details = _showErrors && _step == 0 ? _detailErrors(lang) : const <String, String>{};
    final delivery = _showErrors && _step == 1 ? _deliveryErrors(lang, mode) : const <String, String>{};
    final titles = [context.tr('Tus datos', 'Your details'), mode == Fulfillment.delivery ? context.tr('Entrega', 'Delivery') : context.tr('Recoger', 'Pickup'), context.tr('Pago', 'Payment')];

    return PopScope(
      canPop: _step == 0 && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step > 0 && !_busy) setState(() => _step -= 1);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(context.tr('Pagar', 'Checkout'))),
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
            child: Row(children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(child: Container(height: 5, decoration: BoxDecoration(color: i <= _step ? t.primary : t.surface3, borderRadius: BorderRadius.circular(3)))),
              ],
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
            child: Text(context.tr('Paso ${_step + 1} de 3 · ${titles[_step]}', 'Step ${_step + 1} of 3 · ${titles[_step]}'),
                style: TextStyle(color: t.muted, fontWeight: FontWeight.w600, fontSize: 13)),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(18, 16, 18, 24), children: [
              if (_step == 0) ...[
                _field(_name, context.tr('Nombre', 'Name'), details['name'], autofill: const [AutofillHints.name], capitalization: TextCapitalization.words),
                _field(_phoneCtl, context.tr('Teléfono', 'Phone'), details['phone'], keyboard: TextInputType.phone, autofill: const [AutofillHints.telephoneNumber]),
                _field(_emailCtl, context.tr('Email (para el recibo, opcional)', 'Email (for the receipt, optional)'), details['email'],
                    keyboard: TextInputType.emailAddress, autofill: const [AutofillHints.email]),
                Text(context.tr('Te avisamos por notificación cuando tu pedido cambie.', 'We will notify you when your order changes.'), style: TextStyle(color: t.muted, fontSize: 13)),
              ],
              if (_step == 1) ...[
                if (mode == Fulfillment.delivery) ...[
                  Text(context.tr('¿A dónde lo llevamos?', 'Where should we deliver?'), style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  if (profile != null && profile.addresses.isNotEmpty) ...[
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final a in profile.addresses)
                        ChoiceChip(
                          avatar: const Icon(Icons.place_outlined, size: 18),
                          label: Text(a.label?.isNotEmpty == true ? a.label! : a.street),
                          selected: _street.text.trim() == a.street && _zipCtl.text.trim() == a.zipCode,
                          showCheckmark: false,
                          onSelected: (_) => setState(() {
                            _street.text = a.street;
                            _city.text = a.city;
                            _state.text = a.state;
                            _zipCtl.text = a.zipCode;
                            _instructions.text = a.instructions ?? '';
                          }),
                        ),
                    ]),
                    const SizedBox(height: 12),
                  ],
                  _field(_street, context.tr('Calle, número y apartamento', 'Street, number and apt'), delivery['street'], autofill: const [AutofillHints.streetAddressLine1]),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(flex: 3, child: _field(_city, context.tr('Ciudad', 'City'), delivery['city'], autofill: const [AutofillHints.addressCity])),
                    const SizedBox(width: 10),
                    Expanded(flex: 2, child: _field(_state, context.tr('Estado', 'State'), delivery['state'], autofill: const [AutofillHints.addressState], capitalization: TextCapitalization.characters)),
                  ]),
                  _field(_zipCtl, context.tr('Código postal', 'ZIP code'), delivery['zip'], keyboard: TextInputType.number, autofill: const [AutofillHints.postalCode]),
                  _field(_instructions, context.tr('Instrucciones para el repartidor (opcional)', 'Notes for the driver (optional)'), null),
                  if (profile != null && !profile.addresses.any((a) => a.street == _street.text.trim() && a.zipCode == _zipCtl.text.trim()))
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _saveAddress,
                      onChanged: (v) => setState(() => _saveAddress = v ?? true),
                      title: Text(context.tr('Guardar esta dirección en mi cuenta', 'Save this address to my account')),
                    ),
                ] else
                  NoticeBar(context.tr('Recoges en el local. Te avisamos cuando esté listo.', 'Pick up at the restaurant. We will let you know when it is ready.'), icon: Icons.storefront_rounded),
                const SizedBox(height: 16),
                Text(context.tr('¿Para cuándo?', 'When?'), style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                _whenPicker(context, config, mode, delivery['slot']),
                const SizedBox(height: 12),
                _field(_notes, context.tr('Nota para el restaurante (opcional)', 'Note for the restaurant (optional)'), null),
              ],
              if (_step == 2) ...[
                _summary(context, quote, quoteAsync),
                const SizedBox(height: 18),
                Text(mode == Fulfillment.delivery ? context.tr('Propina para el repartidor', 'Tip for the driver') : context.tr('Propina', 'Tip'),
                    style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var i = 0; i <= presets.length; i++)
                    ChoiceChip(
                      label: Text(i == 0 ? context.tr('Sin propina', 'No tip') : '${presets[i - 1]} %'),
                      selected: _tip == i,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _tip = i),
                    ),
                ]),
                if (config.has('coupons')) ...[
                const SizedBox(height: 18),
                Text(context.tr('¿Tienes un cupón?', 'Have a coupon?'), style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _coupon,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(hintText: context.tr('Código', 'Code')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _appliedCoupon.isEmpty
                      ? OutlinedButton(onPressed: () => setState(() => _appliedCoupon = _coupon.text.trim().toUpperCase()), child: Text(context.tr('Aplicar', 'Apply')))
                      : OutlinedButton(
                          onPressed: () => setState(() {
                            _appliedCoupon = '';
                            _coupon.clear();
                          }),
                          child: Text(context.tr('Quitar', 'Remove')),
                        ),
                ]),
                if (_appliedCoupon.isNotEmpty && quote?.couponError != null)
                  Padding(padding: const EdgeInsets.only(top: 6), child: Text(quote!.couponError!, style: TextStyle(color: t.danger))),
                ],
                const SizedBox(height: 18),
                Text(context.tr('Forma de pago', 'Payment method'), style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                if (methods.isEmpty)
                  NoticeBar(context.tr('No hay formas de pago disponibles para este pedido.', 'No payment methods are available for this order.'), tone: DmTone.warning)
                else
                  for (final m in methods)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Semantics(
                        selected: _method == m.id,
                        enabled: m.enabled,
                        child: Material(
                          color: t.surface2,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(color: _method == m.id ? t.primary : t.line, width: _method == m.id ? 2 : 1),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: m.enabled ? () => setState(() => _method = m.id) : null,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                              child: Row(children: [
                                Icon(_method == m.id ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: _method == m.id ? t.primary : t.faint),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(m.label, style: TextStyle(fontWeight: FontWeight.w700, color: m.enabled ? t.text : t.faint)),
                                    Text(m.note, style: TextStyle(color: t.muted, fontSize: 13)),
                                  ]),
                                ),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                NoticeBar(_error!, icon: Icons.error_outline_rounded, tone: DmTone.danger),
              ],
            ]),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
              child: _step < 2
                  ? FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(58), textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                      onPressed: () => _next(mode),
                      child: Text(context.tr('Continuar', 'Continue')),
                    )
                  : SwipeToConfirm(
                      label: _method == 'card'
                          ? context.tr('Desliza para pagar ${quote == null ? '' : formatMoney(quote.total)}', 'Slide to pay ${quote == null ? '' : formatMoney(quote.total)}')
                          : context.tr('Desliza para pedir', 'Slide to order'),
                      busy: _busy,
                      busyLabel: context.tr('Enviando…', 'Sending…'),
                      hint: context.tr('Desliza la flecha hasta el final para confirmar tu pedido', 'Slide the arrow all the way to confirm your order'),
                      onConfirm: quote == null || _method == null || cart.lines.isEmpty || !config.canOrder
                          ? null
                          : () => _submit(config: config, mode: mode, tip: tip),
                    ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label,
    String? error, {
    TextInputType? keyboard,
    Iterable<String>? autofill,
    TextCapitalization capitalization = TextCapitalization.sentences,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          keyboardType: keyboard,
          autofillHints: autofill,
          textCapitalization: capitalization,
          onChanged: (_) {
            if (_showErrors) setState(() {});
          },
          decoration: InputDecoration(labelText: label, errorText: error),
        ),
      );

  Widget _whenPicker(BuildContext context, RestaurantConfig config, Fulfillment mode, String? error) {
    final t = BrandTokens.of(context);
    final scheduleOnly = !config.isOpenNow;
    if (scheduleOnly && !_later) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _later = true);
      });
    }
    final slotsAsync = (config.canSchedule) ? ref.watch(slotsProvider(mode)) : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, children: [
        ChoiceChip(
          label: Text(context.tr('Lo antes posible', 'As soon as possible')),
          selected: !_later,
          showCheckmark: false,
          onSelected: scheduleOnly ? null : (_) => setState(() => _later = false),
        ),
        if (config.canSchedule)
          ChoiceChip(label: Text(context.tr('Programar', 'Schedule')), selected: _later, showCheckmark: false, onSelected: (_) => setState(() => _later = true)),
      ]),
      if (!_later)
        Padding(padding: const EdgeInsets.only(top: 8), child: Text(config.modeInfo(mode, context.lang), style: TextStyle(color: t.muted, fontSize: 13))),
      if (_later && slotsAsync != null)
        slotsAsync.when(
          loading: () => const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          error: (e, _) => Padding(padding: const EdgeInsets.only(top: 8), child: Text('$e', style: TextStyle(color: t.danger))),
          data: (slots) {
            if (slots.days.isEmpty) {
              return Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(context.tr('No hay horas disponibles en los próximos días.', 'There are no times available in the next few days.'), style: TextStyle(color: t.muted)),
              );
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final d in slots.days) ...[
                Padding(padding: const EdgeInsets.only(top: 12, bottom: 6), child: Text(d.day, style: const TextStyle(fontWeight: FontWeight.w700))),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final s in d.times)
                    ChoiceChip(label: Text(s.time), selected: _slotAt == s.at, showCheckmark: false, onSelected: (_) => setState(() => _slotAt = s.at)),
                ]),
              ],
              if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error, style: TextStyle(color: t.danger))),
            ]);
          },
        ),
    ]);
  }

  Widget _summary(BuildContext context, Quote? q, AsyncValue<Quote>? async) {
    final t = BrandTokens.of(context);
    Widget row(String label, double value, {Color? color, bool bold = false}) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            Expanded(child: Text(label, style: TextStyle(color: color ?? (bold ? t.text : t.muted), fontWeight: bold ? FontWeight.w800 : FontWeight.w500, fontSize: bold ? 18 : 14.5))),
            Text(value < 0 ? '−${formatMoney(-value)}' : formatMoney(value), style: TextStyle(color: color, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, fontSize: bold ? 20 : 14.5)),
          ]),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: BoxDecoration(color: t.surface2, borderRadius: BorderRadius.circular(20)),
      child: q == null
          ? Padding(
              padding: const EdgeInsets.all(12),
              child: async?.hasError == true && async!.error is! StateError
                  ? Text('${async.error}', style: TextStyle(color: t.danger))
                  : const Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5))),
            )
          : Column(children: [
              row('Subtotal', q.subtotal),
              for (final p in q.promotions) row(p.name, -p.amount, color: t.success),
              if (q.couponName != null && q.couponAmount > 0) row(q.couponName!, -q.couponAmount, color: t.success),
              if (q.deliveryFee > 0) row(context.tr('Envío', 'Delivery'), q.deliveryFee),
              row(context.tr('Impuestos', 'Tax'), q.taxTotal),
              if (q.tipTotal > 0) row(context.tr('Propina', 'Tip'), q.tipTotal),
              Divider(color: t.line, height: 20),
              row('Total', q.total, bold: true),
            ]),
    );
  }
}

/// En iPhone se habla de Apple Pay; en lo demás, de Google Pay.
bool defaultTargetPlatformIsIos(BuildContext context) => Theme.of(context).platform == TargetPlatform.iOS;
