import { BadRequestException } from '@nestjs/common';

/**
 * Carrusel de la app, la web y la tablet de mesa: junta los anuncios (sin descuento) y las
 * promociones vigentes en un solo orden. Reglas puras, sin base de datos.
 */

export type Surface = 'app' | 'web' | 'tablet';
export type LinkType = 'NONE' | 'PRODUCT' | 'CATEGORY' | 'PROMOTION';
export type SlideLinkType = Exclude<LinkType, 'NONE'>;

export const SURFACES: Surface[] = ['app', 'web', 'tablet'];
export const LINK_TYPES: LinkType[] = ['NONE', 'PRODUCT', 'CATEGORY', 'PROMOTION'];
/** Lo que el cliente ve como máximo a la vez. */
export const MAX_SLIDES = 8;
export const TITLE_MAX = 60;
export const SUBTITLE_MAX = 90;

export type BannerState = 'ACTIVE' | 'SCHEDULED' | 'EXPIRED' | 'INACTIVE';

/** App y web usan las promociones online; la tablet, las de mesa. */
export function channelFor(surface: Surface): 'online' | 'dine_in' {
  return surface === 'tablet' ? 'dine_in' : 'online';
}

export function bannerState(b: { isActive: boolean; startsAt: Date | null; endsAt: Date | null }, now = new Date()): BannerState {
  if (!b.isActive) return 'INACTIVE';
  if (b.endsAt && b.endsAt <= now) return 'EXPIRED';
  if (b.startsAt && b.startsAt > now) return 'SCHEDULED';
  return 'ACTIVE';
}

export interface BannerRow {
  id: string;
  title: string;
  subtitle: string | null;
  translations: unknown;
  imageUrl: string | null;
  overlay: boolean;
  linkType: LinkType;
  linkId: string | null;
  showApp: boolean;
  showWeb: boolean;
  showTablet: boolean;
  startsAt: Date | null;
  endsAt: Date | null;
  isActive: boolean;
  carouselOrder: number;
  createdAt: Date;
}

/** Promoción ya filtrada: vigente para el canal y marcada para el carrusel. */
export interface PromoRow {
  id: string;
  name: string;
  description: string | null;
  translations: unknown;
  bannerImageUrl: string | null;
  bannerOverlay: boolean;
  carouselOrder: number;
  priority: number;
  createdAt: Date;
}

/** Lo que se puede abrir desde un banner en esa superficie (plato disponible y visible, etc.). */
export interface LinkTargets {
  products: Set<string>;
  categories: Set<string>;
  promotions: Set<string>;
}

export interface SlideTranslations {
  [lang: string]: { title?: string; subtitle?: string };
}

export interface Slide {
  kind: 'banner' | 'promotion';
  id: string;
  title: string;
  subtitle: string | null;
  translations: SlideTranslations | null;
  imageUrl: string | null;
  overlay: boolean;
  link: { type: SlideLinkType; id: string } | null;
}

export function shownOn(b: Pick<BannerRow, 'showApp' | 'showWeb' | 'showTablet'>, surface: Surface): boolean {
  return surface === 'app' ? b.showApp : surface === 'web' ? b.showWeb : b.showTablet;
}

function linkOk(b: Pick<BannerRow, 'linkType' | 'linkId'>, targets: LinkTargets): boolean {
  if (b.linkType === 'NONE') return true;
  if (!b.linkId) return false;
  if (b.linkType === 'PRODUCT') return targets.products.has(b.linkId);
  if (b.linkType === 'CATEGORY') return targets.categories.has(b.linkId);
  return targets.promotions.has(b.linkId);
}

/** { en: { title, subtitle } } → solo textos con contenido. */
export function slideTranslations(value: unknown, titleKey = 'title', subtitleKey = 'subtitle'): SlideTranslations | null {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
  const out: SlideTranslations = {};
  for (const [lang, raw] of Object.entries(value as Record<string, unknown>)) {
    if (!raw || typeof raw !== 'object') continue;
    const t = raw as Record<string, unknown>;
    const entry: { title?: string; subtitle?: string } = {};
    if (typeof t[titleKey] === 'string' && (t[titleKey] as string).trim()) entry.title = (t[titleKey] as string).trim();
    if (typeof t[subtitleKey] === 'string' && (t[subtitleKey] as string).trim()) entry.subtitle = (t[subtitleKey] as string).trim();
    if (entry.title || entry.subtitle) out[lang] = entry;
  }
  return Object.keys(out).length ? out : null;
}

/**
 * Lo que ve el cliente en una superficie, en el orden de Staff → Promociones → Carrusel.
 * Un anuncio que abre un plato agotado u oculto no se muestra.
 */
export function buildCarousel(banners: BannerRow[], promos: PromoRow[], surface: Surface, targets: LinkTargets, now = new Date()): Slide[] {
  type Ranked = { slide: Slide; order: number; priority: number; createdAt: number };
  const ranked: Ranked[] = [];
  for (const b of banners) {
    if (bannerState(b, now) !== 'ACTIVE' || !shownOn(b, surface) || !linkOk(b, targets)) continue;
    ranked.push({
      order: b.carouselOrder,
      priority: 0,
      createdAt: b.createdAt.getTime(),
      slide: {
        kind: 'banner',
        id: b.id,
        title: b.title,
        subtitle: b.subtitle,
        translations: slideTranslations(b.translations),
        imageUrl: b.imageUrl,
        overlay: b.imageUrl ? b.overlay : true,
        link: b.linkType === 'NONE' || !b.linkId ? null : { type: b.linkType, id: b.linkId },
      },
    });
  }
  for (const p of promos) {
    ranked.push({
      order: p.carouselOrder,
      priority: p.priority,
      createdAt: p.createdAt.getTime(),
      slide: {
        kind: 'promotion',
        id: p.id,
        title: p.name,
        subtitle: p.description,
        translations: slideTranslations(p.translations, 'name', 'description'),
        imageUrl: p.bannerImageUrl,
        overlay: p.bannerImageUrl ? p.bannerOverlay : true,
        link: { type: 'PROMOTION', id: p.id },
      },
    });
  }
  ranked.sort((a, b) => a.order - b.order || b.priority - a.priority || b.createdAt - a.createdAt);
  return ranked.slice(0, MAX_SLIDES).map((r) => r.slide);
}

// ---------- Validación de lo que escribe Staff ----------

export function cleanTitle(value: string): string {
  const v = value.replace(/\s+/g, ' ').trim();
  if (!v) throw new BadRequestException('Escribe el título del anuncio');
  if (v.length > TITLE_MAX) throw new BadRequestException(`El título tiene un máximo de ${TITLE_MAX} caracteres`);
  return v;
}

export function cleanSubtitle(value: string | null | undefined): string | null {
  const v = (value ?? '').replace(/\s+/g, ' ').trim();
  if (!v) return null;
  if (v.length > SUBTITLE_MAX) throw new BadRequestException(`El texto corto tiene un máximo de ${SUBTITLE_MAX} caracteres`);
  return v;
}

/** { en: { title, subtitle } } limpio; null si queda vacío. */
export function cleanBannerTranslations(value: Record<string, { title?: string | null; subtitle?: string | null }> | null | undefined): SlideTranslations | null {
  if (!value) return null;
  const out: SlideTranslations = {};
  for (const [lang, t] of Object.entries(value)) {
    if (!/^[a-z]{2}$/.test(lang) || !t || typeof t !== 'object') continue;
    const title = typeof t.title === 'string' ? t.title.replace(/\s+/g, ' ').trim() : '';
    const subtitle = typeof t.subtitle === 'string' ? t.subtitle.replace(/\s+/g, ' ').trim() : '';
    if (title.length > TITLE_MAX) throw new BadRequestException(`El título en inglés tiene un máximo de ${TITLE_MAX} caracteres`);
    if (subtitle.length > SUBTITLE_MAX) throw new BadRequestException(`El texto corto en inglés tiene un máximo de ${SUBTITLE_MAX} caracteres`);
    const entry: { title?: string; subtitle?: string } = {};
    if (title) entry.title = title;
    if (subtitle) entry.subtitle = subtitle;
    if (entry.title || entry.subtitle) out[lang] = entry;
  }
  return Object.keys(out).length ? out : null;
}

export function cleanLink(type: LinkType, id: string | null | undefined): { linkType: LinkType; linkId: string | null } {
  if (type === 'NONE') return { linkType: 'NONE', linkId: null };
  const v = (id ?? '').trim();
  if (!v) {
    const what = type === 'PRODUCT' ? 'el plato' : type === 'CATEGORY' ? 'la categoría' : 'la promoción';
    throw new BadRequestException(`Elige ${what} que se abre al tocar el anuncio`);
  }
  return { linkType: type, linkId: v };
}

export function assertSurfaces(b: Pick<BannerRow, 'showApp' | 'showWeb' | 'showTablet'>): void {
  if (!b.showApp && !b.showWeb && !b.showTablet) throw new BadRequestException('Elige dónde se ve: app, web o tablet');
}

export function assertDates(startsAt: Date | null, endsAt: Date | null): void {
  if (startsAt && endsAt && endsAt <= startsAt) throw new BadRequestException('La fecha de fin debe ser posterior a la de inicio');
}

export interface CarouselRef {
  kind: 'banner' | 'promotion';
  id: string;
}

/** Orden nuevo: sin repetidos. Devuelve carouselOrder por elemento (0, 1, 2…). */
export function orderPlan(items: CarouselRef[]): { kind: 'banner' | 'promotion'; id: string; order: number }[] {
  const seen = new Set<string>();
  return items.map((item, order) => {
    const key = `${item.kind}:${item.id}`;
    if (seen.has(key)) throw new BadRequestException('El orden tiene elementos repetidos');
    seen.add(key);
    return { kind: item.kind, id: item.id, order };
  });
}
