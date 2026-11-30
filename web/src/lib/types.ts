/** Tipos de la API pública del backend (/api/v1). Los montos llegan como texto ("14.50"). */

export type Money = string;
export type FulfillmentType = 'PICKUP' | 'DELIVERY';
export type ThemeMode = 'dark' | 'light';

export interface OpeningWindow {
  dayOfWeek: number;
  opensAt: string;
  closesAt: string;
}

export interface OnlineConfig {
  name: string;
  logoUrl: string | null;
  primaryColor: string;
  accentColor: string;
  themeMode: ThemeMode;
  fontPair: string;
  phone: string | null;
  whatsapp: string | null;
  email: string | null;
  address: {
    line: string | null;
    city: string | null;
    state: string | null;
    zipCode: string | null;
    lat: Money | null;
    lng: Money | null;
  };
  socialLinks: Record<string, string> | null;
  timezone: string;
  currency: string;
  locales: string[];
  channels: { dineIn: boolean; pickup: boolean; delivery: boolean; onlineOrderingPaused: boolean };
  prepTimeMinutes: number;
  tipPresets: number[];
  maintenanceMode: boolean;
  /** Programa de lealtad (puntos por dólar y premio en cupón). */
  loyalty?: { enabled: boolean; pointsPerDollar: number; rewardPoints: number; rewardAmount: Money; birthday: boolean; birthdayAmount: Money };
  openingHours: OpeningWindow[];
  isOpenNow: boolean;
  /** Pedidos programados (hasta maxDays días, también con el restaurante cerrado). */
  scheduling?: { enabled: boolean; maxDays: number };
  delivery: { fee: Money; minOrder: Money; etaMinutes: number };
  payments: { card: boolean; payAtPickup: boolean; publishableKey: string | null };
  /** Contenido de la página de inicio (Staff → Página web). */
  website?: WebsiteContent;
  /** Módulos activos en el plan del restaurante (sin la lista = todos). */
  modules?: string[];
}

/** Si el plan del restaurante trae este módulo (online, customers, coupons, delivery…). */
export function hasModule(config: Pick<OnlineConfig, 'modules'>, key: string): boolean {
  return !config.modules || config.modules.includes(key);
}

export interface WebsiteTexts {
  heroTitle: string | null;
  heroSubtitle: string | null;
  aboutTitle: string | null;
  aboutText: string | null;
  aboutQuote: string | null;
  aboutQuoteAuthor: string | null;
}

export interface WebsiteContent extends WebsiteTexts {
  heroImageUrl: string | null;
  /** { en: { heroTitle, ... } } */
  translations: { en?: Partial<WebsiteTexts> } | null;
  gallery: string[];
  socialLinks: Record<string, string> | null;
}

export interface MenuOption {
  id: string;
  name: string;
  priceAdjustment: Money;
  isDefault: boolean;
  isAvailable: boolean;
}

export interface MenuModifierGroup {
  id: string;
  name: string;
  selectionType: 'SINGLE' | 'MULTIPLE';
  minSelect: number;
  maxSelect: number | null;
  options: MenuOption[];
}

export interface MenuProduct {
  id: string;
  name: string;
  description: string | null;
  price: Money;
  imageUrl: string | null;
  isAvailable: boolean;
  allergens: string[];
  /** vegetarian, vegan, spicy, gluten_free */
  tags?: string[];
  prepTimeMinutes: number | null;
  modifierGroups: MenuModifierGroup[];
  /** "Va bien con": hasta 3 platos que el restaurante (o el historial) sugiere con este. */
  pairs?: { productId: string; kind: 'chosen' | 'together' | 'popular' }[];
}

/** De dónde salió una línea agregada desde una sugerencia (solo para medirlas). */
export interface SuggestionRef {
  kind: 'chosen' | 'together' | 'popular' | 'combo';
  /** Plato al que se sugirió, o la promoción del combo. */
  from: string;
}

/** "Hazlo combo": qué falta para completar un combo y cuánto ahorra cada opción. */
export interface ComboHint {
  promotionId: string;
  name: string;
  slotName: string;
  saving: Money;
  candidates: { productId: string; saving: Money; needsOptions: boolean }[];
}

export interface MenuCategory {
  id: string;
  name: string;
  imageUrl: string | null;
  products: MenuProduct[];
}

export interface PublicMenu {
  channel: string;
  categories: MenuCategory[];
}

export type PromotionType = 'PERCENT_OFF' | 'AMOUNT_OFF' | 'BUY_X_GET_Y' | 'COMBO_PRICE';

export interface PublicPromotion {
  id: string;
  name: string;
  description: string | null;
  type: PromotionType;
  value: Money | null;
  buyQuantity: number | null;
  getQuantity: number | null;
  comboPrice: Money | null;
  endsAt: string | null;
  productIds: string[];
  categoryIds: string[];
}

/** Banner del carrusel (Staff → Promociones → Carrusel): anuncio o promoción. */
export interface CarouselSlide {
  kind: 'banner' | 'promotion';
  id: string;
  title: string;
  subtitle: string | null;
  translations?: unknown;
  imageUrl: string | null;
  /** Texto encima de la imagen. */
  overlay: boolean;
  link: { type: 'PRODUCT' | 'CATEGORY' | 'PROMOTION'; id: string } | null;
}

export interface OrderLineInput {
  productId: string;
  quantity: number;
  optionIds: string[];
  notes?: string;
  suggestion?: SuggestionRef;
}

export interface Totals {
  subtotal: Money;
  discountTotal: Money;
  taxTotal: Money;
  deliveryFee: Money;
  tipTotal: Money;
  total: Money;
}

export interface Quote {
  lines: {
    productId: string;
    name: string;
    quantity: number;
    unitPrice: Money;
    modifiersTotal: Money;
    lineTotal: Money;
    discount: Money;
    modifiers: { group: string; option: string }[];
  }[];
  promotions: { promotionId: string; name: string; amount: Money }[];
  combosApplied?: { promotionId: string; name: string; amount: Money }[];
  comboHints?: ComboHint[];
  /** Cupón aplicado (o null) y, si no aplica, por qué. */
  coupon?: { code: string; name: string; amount: Money; freeDelivery: boolean; saved: Money } | null;
  couponError?: string | null;
  totals: Totals;
  minOrder: Money;
  meetsMinimum: boolean;
}

export type PublicStage =
  | 'scheduled'
  | 'awaiting_payment'
  | 'received'
  | 'preparing'
  | 'ready'
  | 'on_the_way'
  | 'completed'
  | 'cancelled';

export interface PublicOrder {
  number: number;
  publicCode: string;
  fulfillmentType: FulfillmentType | 'DINE_IN' | 'TAKEOUT';
  status: string;
  stage: PublicStage;
  customerFirstName: string | null;
  createdAt: string;
  placedAt: string | null;
  /** Pedido programado: la hora que pidió el cliente. */
  scheduledFor?: string | null;
  estimatedReadyAt: string | null;
  readyAt: string | null;
  completedAt: string | null;
  cancelledAt: string | null;
  updatedAt: string;
  items: {
    name: string;
    quantity: number;
    lineTotal: Money;
    discount: Money;
    modifiers: { group: string; option: string }[];
  }[];
  promotions: { name: string; amount: Money }[];
  totals: Totals & { amountPaid: Money; paid: boolean };
  driver: { firstName: string; vehicle: string | null; phone: string | null } | null;
  driverLocation: { lat: number; lng: number; at: string | null } | null;
  destination: { lat: number; lng: number } | null;
}

/** Horas para programar un pedido (cada una con su instante exacto). */
export interface ScheduleSlots {
  enabled: boolean;
  /** ¿Se puede pedir para lo antes posible? (el restaurante está abierto) */
  asap: boolean;
  days: { day: string; times: { time: string; at: string }[] }[];
}

export interface CreatedOrder {
  order: PublicOrder;
  payment: { clientSecret: string; publishableKey: string | null } | null;
}
