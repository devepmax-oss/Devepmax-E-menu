import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_stripe/flutter_stripe.dart';

/// La hoja de pago de Stripe (Apple Pay en iPhone, Google Pay en Android y tarjeta) existe
/// solo en el teléfono. En Chrome se prueba "Pagar al recoger".
bool get nativePaySupported => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

/// Nombre del comerciante de Apple Pay (se crea en Apple Developer al publicar).
const _appleMerchantId = String.fromEnvironment('APPLE_MERCHANT_ID', defaultValue: 'merchant.com.devepmax.emenu');

String? _configuredKey;

enum PayResult { paid, cancelled }

/// Muestra la hoja de pago del teléfono para un cobro ya creado en el servidor.
/// Lanza un error con el mensaje de Stripe si la tarjeta es rechazada.
Future<PayResult> presentPaymentSheet({
  required String publishableKey,
  required String clientSecret,
  required String merchantName,
  required bool dark,
  required Color primary,
}) async {
  if (_configuredKey != publishableKey) {
    Stripe.publishableKey = publishableKey;
    Stripe.merchantIdentifier = _appleMerchantId;
    await Stripe.instance.applySettings();
    _configuredKey = publishableKey;
  }
  await Stripe.instance.initPaymentSheet(
    paymentSheetParameters: SetupPaymentSheetParameters(
      paymentIntentClientSecret: clientSecret,
      merchantDisplayName: merchantName,
      applePay: const PaymentSheetApplePay(merchantCountryCode: 'US'),
      googlePay: const PaymentSheetGooglePay(merchantCountryCode: 'US', currencyCode: 'USD', testEnv: kDebugMode),
      style: dark ? ThemeMode.dark : ThemeMode.light,
      appearance: PaymentSheetAppearance(colors: PaymentSheetAppearanceColors(primary: primary)),
    ),
  );
  try {
    await Stripe.instance.presentPaymentSheet();
    return PayResult.paid;
  } on StripeException catch (e) {
    if (e.error.code == FailureCode.Canceled) return PayResult.cancelled;
    throw Exception(e.error.localizedMessage ?? e.error.message ?? 'No se pudo cobrar');
  }
}
