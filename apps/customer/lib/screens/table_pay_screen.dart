import 'dart:math';

import 'package:devepmax_ui/devepmax_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/payments.dart';
import '../data/account.dart';
import '../data/checkout.dart';
import '../data/providers.dart';
import '../ui/widgets.dart';

/// Del QR de la mesa (`https://…/cuenta/CÓDIGO`) saca el código para pagar.
String? tablePayToken(String raw) {
  final text = raw.trim();
  final uri = Uri.tryParse(text);
  if (uri != null && uri.pathSegments.length >= 2) {
    final i = uri.pathSegments.indexOf('cuenta');
    if (i >= 0 && i + 1 < uri.pathSegments.length) return uri.pathSegments[i + 1];
  }
  // Por si el QR trae solo el código.
  return RegExp(r'^[A-Za-z0-9._-]{20,}$').hasMatch(text) ? text : null;
}

Future<void> openTableScanner(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TableScanScreen()));

/// Cámara para leer el QR que muestra la tablet de la mesa o el mesero.
class TableScanScreen extends StatefulWidget {
  const TableScanScreen({super.key});

  @override
  State<TableScanScreen> createState() => _TableScanScreenState();
}

class _TableScanScreenState extends State<TableScanScreen> {
  final _controller = MobileScannerController(detectionSpeed: DetectionSpeed.noDuplicates, formats: const [BarcodeFormat.qrCode]);
  bool _done = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _open(String token) {
    _done = true;
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => TablePayScreen(token: token)));
  }

  /// Sin cámara (o si le mandaron el enlace por mensaje): pegar el enlace de la cuenta.
  Future<void> _paste() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(context.tr('Pega el enlace de la cuenta', 'Paste the bill link')),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'https://…/cuenta/…'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('Cancelar', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: Text(context.tr('Abrir', 'Open'))),
        ],
      ),
    );
    controller.dispose();
    if (value == null || !mounted) return;
    final token = tablePayToken(value);
    if (token == null) {
      setState(() => _error = context.tr('Ese enlace no es de una mesa del restaurante.', 'That link is not from a restaurant table.'));
      return;
    }
    _open(token);
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final code in capture.barcodes) {
      final token = code.rawValue == null ? null : tablePayToken(code.rawValue!);
      if (token != null) {
        _open(token);
        return;
      }
    }
    setState(() => _error = context.tr('Ese código no es de una mesa del restaurante.', 'That code is not from a restaurant table.'));
  }

  @override
  Widget build(BuildContext context) {
    final t = BrandTokens.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Pagar mi mesa', 'Pay my table'))),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Text(
            context.tr('Apunta la cámara al código QR que te muestra la tablet de la mesa o el mesero.', 'Point the camera at the QR code shown by the table tablet or your server.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: t.muted),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Stack(fit: StackFit.expand, children: [
                MobileScanner(
                  controller: _controller,
                  onDetect: _onDetect,
                  errorBuilder: (context, error) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        context.tr('No pudimos abrir la cámara. Revisa el permiso de cámara de la app.', 'We could not open the camera. Check the camera permission.'),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: Center(
                    child: Container(
                      width: 240,
                      height: 240,
                      decoration: BoxDecoration(border: Border.all(color: t.primary, width: 4), borderRadius: BorderRadius.circular(22)),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 0), child: NoticeBar(_error!, tone: DmTone.warning)),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: TextButton.icon(
            onPressed: _paste,
            icon: const Icon(Icons.link_rounded),
            label: Text(context.tr('¿No funciona la cámara? Pega el enlace de la cuenta', 'Camera not working? Paste the bill link')),
          ),
        ),
        const SizedBox(height: 16),
      ]),
    );
  }
}

/// La cuenta de la mesa: pagar todo, dividir entre N u otro monto, con propina, en el teléfono.
class TablePayScreen extends ConsumerStatefulWidget {
  const TablePayScreen({super.key, required this.token});
  final String token;

  @override
  ConsumerState<TablePayScreen> createState() => _TablePayScreenState();
}

enum _Share { all, split, custom }

class _TablePayScreenState extends ConsumerState<TablePayScreen> {
  Json? _view;
  String? _error;
  bool _busy = false;
  String? _billId;
  _Share _share = _Share.all;
  int _people = 2;
  final _custom = TextEditingController();
  final _email = TextEditingController();
  int _tip = 2; // índice en las opciones: 0 = sin propina
  String _requestId = newRequestId();
  ({double amount, double tip})? _done;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(accountProvider).profile;
    if (profile?.email != null) _email.text = profile!.email!;
    _load();
  }

  @override
  void dispose() {
    _custom.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final dio = ref.read(dioProvider);
      final view = await apiCall(() async => (await dio.get<Json>('/pay/${widget.token}')).data!);
      if (!mounted) return;
      setState(() {
        _view = view;
        _error = null;
        final bills = (view['bills'] as List? ?? const []).cast<Json>();
        _billId ??= (bills.where((b) => parseMoney(b['due']) > 0).firstOrNull ?? bills.firstOrNull)?['id'] as String?;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  double _round(double v) => (v * 100).round() / 100;
  double _ceil(double v) => (v * 100).ceil() / 100;

  Future<void> _pay({required Json bill, required double amount, required double tip, required String merchant}) async {
    final t = BrandTokens.of(context);
    final notHere = context.tr('El pago con tarjeta solo está disponible en el teléfono.', 'Card payment is only available on the phone.');
    final failed = context.tr('El pago no se completó. Intenta de nuevo.', 'The payment did not go through. Please try again.');
    final pending = context.tr('Tu banco todavía está procesando el pago. Si no se completa en un momento, intenta de nuevo.', 'Your bank is still processing the payment.');
    final key = _view?['publishableKey'] as String?;
    if (key == null || !nativePaySupported) {
      setState(() => _error = notHere);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final dio = ref.read(dioProvider);
      final intent = await apiCall(() async => (await dio.post<Json>('/pay/${widget.token}/intent', data: {
            'clientRequestId': _requestId,
            'billId': bill['id'],
            'amount': amount,
            if (tip > 0) 'tip': tip,
            if (_email.text.trim().isNotEmpty) 'email': _email.text.trim(),
          }))
              .data!);
      final secret = intent['clientSecret'] as String;
      final result = await presentPaymentSheet(publishableKey: key, clientSecret: secret, merchantName: merchant, dark: t.isDark, primary: t.primary);
      if (result == PayResult.cancelled) return;
      final paymentIntentId = secret.split('_secret_').first;
      final confirm = await apiCall(() async => (await dio.post<Json>('/pay/${widget.token}/confirm', data: {'paymentIntentId': paymentIntentId})).data!);
      _requestId = newRequestId();
      if (!mounted) return;
      setState(() {
        _view = confirm['view'] as Json? ?? _view;
        if (confirm['status'] == 'succeeded') {
          _done = (amount: amount, tip: tip);
        } else {
          _error = confirm['status'] == 'failed' ? failed : pending;
        }
      });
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
    final view = _view;
    final config = ref.watch(configProvider).value;

    if (view == null) {
      return Scaffold(
        appBar: AppBar(title: Text(context.tr('Pagar mi mesa', 'Pay my table'))),
        body: _error == null ? const Center(child: CircularProgressIndicator()) : LoadError(message: _error!, retryLabel: context.tr('Reintentar', 'Retry'), onRetry: _load),
      );
    }

    final bills = (view['bills'] as List? ?? const []).cast<Json>();
    final bill = bills.where((b) => b['id'] == _billId).firstOrNull ?? bills.firstOrNull;
    final title = context.tr('Mesa ${view['table']}', 'Table ${view['table']}');

    if (_done != null) {
      final due = parseMoney(bill?['due']);
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: DmSuccessMark(size: 96, color: t.success)),
            const SizedBox(height: 18),
            Text(context.tr('¡Gracias!', 'Thank you!'), textAlign: TextAlign.center, style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              context.tr('Pagaste ${formatMoney(_done!.amount + _done!.tip)}${_done!.tip > 0 ? ' (incluye ${formatMoney(_done!.tip)} de propina)' : ''}.',
                  'You paid ${formatMoney(_done!.amount + _done!.tip)}${_done!.tip > 0 ? ' (includes ${formatMoney(_done!.tip)} tip)' : ''}.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: t.muted, fontSize: 16),
            ),
            const SizedBox(height: 6),
            Text(
              due > 0.004
                  ? context.tr('A la mesa le quedan ${formatMoney(due)} por pagar.', 'The table still owes ${formatMoney(due)}.')
                  : context.tr('La cuenta de la mesa quedó pagada.', 'The table is fully paid.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: t.muted),
            ),
            if (_email.text.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(context.tr('Te enviamos el recibo a ${_email.text.trim()}.', 'We sent the receipt to ${_email.text.trim()}.'), textAlign: TextAlign.center, style: TextStyle(color: t.muted)),
              ),
            const SizedBox(height: 24),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
              onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
              child: Text(context.tr('Listo', 'Done')),
            ),
          ]),
        ),
      );
    }

    if (view['closed'] == true || bill == null) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Text(context.tr('Esta cuenta ya se cerró. Si necesitas algo, pídelo al mesero.', 'This bill is already closed. Ask your server if you need anything.'),
                textAlign: TextAlign.center, style: TextStyle(color: t.muted)),
          ),
        ),
      );
    }

    final due = parseMoney(bill['due']);
    final amount = switch (_share) {
      _Share.all => due,
      _Share.split => min(due, _ceil(due / _people)),
      _Share.custom => min(due, max(0.0, _round(double.tryParse(_custom.text.replaceAll(',', '.')) ?? 0))),
    };
    final presets = [0, ...(config?.tipPresets ?? (view['tipPercents'] as List? ?? const [15, 18, 20]).map((e) => (e as num).toInt()))];
    final tipPct = presets[_tip.clamp(0, presets.length - 1)];
    final tip = _round(amount * tipPct / 100);
    final payable = view['payable'] == true && due > 0.004;

    Widget row(String label, double value, {bool bold = false, Color? color}) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(children: [
            Expanded(child: Text(label, style: TextStyle(color: color ?? (bold ? t.text : t.muted), fontWeight: bold ? FontWeight.w800 : FontWeight.w500))),
            Text(formatMoney(value), style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: color)),
          ]),
        );

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 24), children: [
          if (bills.length > 1) ...[
            Wrap(spacing: 8, children: [
              for (final b in bills)
                ChoiceChip(label: Text('${b['label']}'), selected: b['id'] == bill['id'], showCheckmark: false, onSelected: (_) => setState(() => _billId = b['id'] as String)),
            ]),
            const SizedBox(height: 12),
          ],
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: t.surface2, borderRadius: BorderRadius.circular(20)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final i in (bill['items'] as List? ?? const []).cast<Json>())
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    Expanded(child: Text('${i['quantity']}× ${i['name']}')),
                    Text(formatMoney(parseMoney(i['lineTotal']))),
                  ]),
                ),
              Divider(color: t.line, height: 18),
              if (parseMoney(bill['discountTotal']) > 0) row(context.tr('Descuentos', 'Discounts'), -parseMoney(bill['discountTotal']), color: t.success),
              row(context.tr('Impuestos', 'Tax'), parseMoney(bill['taxTotal'])),
              if (parseMoney(bill['amountPaid']) > 0) row(context.tr('Ya pagado', 'Already paid'), parseMoney(bill['amountPaid'])),
              row(context.tr('Por pagar', 'Due'), due, bold: true),
            ]),
          ),
          if (!payable)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: NoticeBar(due <= 0.004 ? context.tr('Esta cuenta ya está pagada.', 'This bill is already paid.') : context.tr('El pago desde el teléfono no está disponible ahora. Pide la cuenta al mesero.', 'Phone payment is not available right now. Ask your server.')),
            )
          else ...[
            const SizedBox(height: 18),
            Text(context.tr('¿Cuánto pagas?', 'How much are you paying?'), style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              ChoiceChip(label: Text('${context.tr('Todo', 'All')} · ${formatMoney(due)}'), selected: _share == _Share.all, showCheckmark: false, onSelected: (_) => setState(() => _share = _Share.all)),
              ChoiceChip(label: Text(context.tr('Dividir', 'Split')), selected: _share == _Share.split, showCheckmark: false, onSelected: (_) => setState(() => _share = _Share.split)),
              ChoiceChip(label: Text(context.tr('Otro monto', 'Other amount')), selected: _share == _Share.custom, showCheckmark: false, onSelected: (_) => setState(() => _share = _Share.custom)),
            ]),
            if (_share == _Share.split)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(children: [
                  Expanded(child: Text(context.tr('Entre $_people personas: ${formatMoney(amount)} cada una', 'Split $_people ways: ${formatMoney(amount)} each'))),
                  QuantityStepper(value: _people, compact: true, label: context.tr('personas', 'people'), onChanged: (v) => setState(() => _people = v.clamp(2, 20))),
                ]),
              ),
            if (_share == _Share.custom)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: TextField(
                  controller: _custom,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(prefixText: r'$ ', labelText: context.tr('Monto (sin propina)', 'Amount (before tip)')),
                ),
              ),
            const SizedBox(height: 18),
            Text(context.tr('Propina', 'Tip'), style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (var i = 0; i < presets.length; i++)
                ChoiceChip(
                  label: Text(presets[i] == 0 ? context.tr('Sin propina', 'No tip') : '${presets[i]} %'),
                  selected: _tip == i,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _tip = i),
                ),
            ]),
            const SizedBox(height: 14),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(labelText: context.tr('Email para el recibo (opcional)', 'Email for the receipt (optional)')),
            ),
            const SizedBox(height: 16),
            row(context.tr('Pagas', 'You pay'), amount + tip, bold: true),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: NoticeBar(_error!, tone: DmTone.danger, icon: Icons.error_outline_rounded)),
          ],
        ]),
      ),
      bottomNavigationBar: !payable
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: SwipeToConfirm(
                  label: context.tr('Desliza para pagar ${formatMoney(amount + tip)}', 'Slide to pay ${formatMoney(amount + tip)}'),
                  busy: _busy,
                  busyLabel: context.tr('Procesando…', 'Processing…'),
                  hint: context.tr('Desliza la flecha hasta el final para pagar', 'Slide the arrow all the way to pay'),
                  onConfirm: amount < 0.5 ? null : () => _pay(bill: bill, amount: amount, tip: tip, merchant: config?.name ?? ''),
                ),
              ),
            ),
    );
  }
}
