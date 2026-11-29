export interface S3StorageConfig {
  endpoint: string;
  region: string;
  bucket: string;
  accessKeyId: string;
  secretAccessKey: string;
  publicBaseUrl: string;
}

export interface StorageConfig {
  driver: 'local' | 's3';
  /** Carpeta de archivos cuando driver = local. */
  localDir: string;
  /** URL pública base de los archivos locales (normalmente la del backend). */
  localPublicBaseUrl: string;
  s3?: S3StorageConfig;
}

export interface Env {
  port: number;
  nodeEnv: string;
  corsOrigins: string[];
  jwtAccessSecret: string;
  pinPepper: string;
  accessTokenTtlSeconds: number;
  refreshTokenDays: number;
  storage: StorageConfig;
  /** Dirección pública de la web de clientes (los QR de pago de la mesa apuntan aquí). */
  webUrl: string;
  /** Dirección pública de esta API (enlaces de descarga, por ejemplo exportar a Excel). */
  publicApiUrl: string;
  /** Pagos en línea. Sin STRIPE_SECRET_KEY la web solo ofrece pagar al recoger. */
  stripe: StripeConfig;
  /** Recibos por email (Resend) y SMS (Twilio). Sin claves, esa opción no aparece. */
  receipts: ReceiptsConfig;
  /** Notificaciones push (Firebase). Sin archivo, no se envían y todo lo demás sigue igual. */
  firebaseServiceAccountPath?: string;
  /** Lo mismo pero con el contenido del JSON en una variable (hosting sin archivos, p. ej. Railway). */
  firebaseServiceAccountJson?: string;
  /**
   * Cuántos proxies hay delante del servidor (Railway = 1). Sin esto, todos los clientes parecen
   * venir de la misma IP y los límites de intentos por IP bloquearían a todos a la vez.
   */
  trustProxy: number;
  /** ID de cliente OAuth de Google (web) para "Continuar con Google". Sin él, el botón no aparece. */
  googleClientId?: string;
}

export interface ReceiptsConfig {
  resendApiKey?: string;
  /** Remitente verificado en Resend, p. ej. "GoPicadera <recibos@gopicadera.online>". */
  emailFrom?: string;
  twilioAccountSid?: string;
  twilioAuthToken?: string;
  /** Número de Twilio en formato +15551234567. */
  smsFrom?: string;
  /** Servicio de Twilio Verify (VA…) para los códigos de entrada: no requiere registro A2P 10DLC. */
  twilioVerifyServiceSid?: string;
}

export interface StripeConfig {
  secretKey?: string;
  publishableKey?: string;
  webhookSecret?: string;
}

let cached: Env | undefined;

function requiredSecret(name: string): string {
  const value = process.env[name]?.trim();
  if (!value || value.length < 32) {
    throw new Error(`La variable ${name} es obligatoria y debe tener al menos 32 caracteres.`);
  }
  return value;
}

function required(name: string): string {
  const value = process.env[name]?.trim();
  if (!value) throw new Error(`La variable ${name} es obligatoria.`);
  return value;
}

function stripTrailingSlash(url: string): string {
  return url.replace(/\/+$/, '');
}

function loadStorage(port: number): StorageConfig {
  const driver = (process.env.STORAGE_DRIVER ?? 'local').trim().toLowerCase();
  if (driver !== 'local' && driver !== 's3') {
    throw new Error('STORAGE_DRIVER debe ser "local" o "s3".');
  }
  const config: StorageConfig = {
    driver,
    localDir: process.env.STORAGE_LOCAL_DIR?.trim() || 'uploads',
    localPublicBaseUrl: stripTrailingSlash(
      process.env.PUBLIC_BASE_URL?.trim() || `http://localhost:${port}`,
    ),
  };
  if (driver === 's3') {
    config.s3 = {
      endpoint: required('S3_ENDPOINT'),
      region: process.env.S3_REGION?.trim() || 'auto',
      bucket: required('S3_BUCKET'),
      accessKeyId: required('S3_ACCESS_KEY_ID'),
      secretAccessKey: required('S3_SECRET_ACCESS_KEY'),
      publicBaseUrl: stripTrailingSlash(required('S3_PUBLIC_BASE_URL')),
    };
  }
  return config;
}

/** Lee y valida la configuración una sola vez. Falla al arrancar si falta algo crítico. */
export function loadEnv(): Env {
  if (cached) return cached;

  try {
    process.loadEnvFile();
  } catch {
    // Sin archivo .env: se usan las variables del sistema (producción).
  }

  const port = Number(process.env.PORT) || 3000;
  cached = {
    port,
    nodeEnv: process.env.NODE_ENV ?? 'development',
    corsOrigins: (process.env.CORS_ORIGINS ?? '')
      .split(',')
      .map((o) => o.trim())
      .filter(Boolean),
    jwtAccessSecret: requiredSecret('JWT_ACCESS_SECRET'),
    pinPepper: requiredSecret('PIN_PEPPER'),
    accessTokenTtlSeconds: Number(process.env.ACCESS_TOKEN_TTL_SECONDS) || 900,
    refreshTokenDays: Number(process.env.REFRESH_TOKEN_DAYS) || 30,
    storage: loadStorage(port),
    webUrl: stripTrailingSlash(process.env.PUBLIC_WEB_URL?.trim() || 'http://localhost:3001'),
    publicApiUrl: stripTrailingSlash(
      process.env.PUBLIC_API_URL?.trim() || `${stripTrailingSlash(process.env.PUBLIC_BASE_URL?.trim() || `http://localhost:${port}`)}/api/v1`,
    ),
    firebaseServiceAccountPath: process.env.FIREBASE_SERVICE_ACCOUNT_PATH?.trim() || undefined,
    firebaseServiceAccountJson: process.env.FIREBASE_SERVICE_ACCOUNT_JSON?.trim() || undefined,
    trustProxy: Math.max(0, Math.min(5, Number(process.env.TRUST_PROXY) || 0)),
    receipts: {
      resendApiKey: process.env.RESEND_API_KEY?.trim() || undefined,
      emailFrom: process.env.RECEIPTS_EMAIL_FROM?.trim() || undefined,
      twilioAccountSid: process.env.TWILIO_ACCOUNT_SID?.trim() || undefined,
      twilioAuthToken: process.env.TWILIO_AUTH_TOKEN?.trim() || undefined,
      smsFrom: process.env.TWILIO_FROM_NUMBER?.trim() || undefined,
      twilioVerifyServiceSid: process.env.TWILIO_VERIFY_SERVICE_SID?.trim() || undefined,
    },
    googleClientId: process.env.GOOGLE_CLIENT_ID?.trim() || undefined,
    stripe: {
      secretKey: process.env.STRIPE_SECRET_KEY?.trim() || undefined,
      publishableKey: process.env.STRIPE_PUBLISHABLE_KEY?.trim() || undefined,
      webhookSecret: process.env.STRIPE_WEBHOOK_SECRET?.trim() || undefined,
    },
  };
  return cached;
}
