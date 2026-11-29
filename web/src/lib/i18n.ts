import type { CarouselSlide, PublicMenu, PublicPromotion, WebsiteContent, WebsiteTexts } from './types';

/** Idiomas de la web: español e inglés. */
export type Lang = 'es' | 'en';

export const LANG_COOKIE = 'lang';

/** El texto en el idioma del cliente. */
export const pick = (lang: Lang, es: string, en: string) => (lang === 'en' ? en : es);

type Translations = Record<string, Record<string, string> | undefined> | null | undefined;

/** Texto traducido del menú ({ en: { name, description } }); si falta, el original. */
export function translated<T extends string | null>(translations: unknown, lang: Lang, field: string, fallback: T): T | string {
  if (lang === 'es' || !translations || typeof translations !== 'object') return fallback;
  const value = (translations as Translations)?.[lang]?.[field];
  return typeof value === 'string' && value.trim() ? value.trim() : fallback;
}

type WithTranslations = { translations?: unknown };

/** El menú con nombres y descripciones en el idioma del cliente. */
export function localizeMenu(menu: PublicMenu, lang: Lang): PublicMenu {
  if (lang === 'es') return menu;
  return {
    ...menu,
    categories: menu.categories.map((c) => ({
      ...c,
      name: translated((c as WithTranslations).translations, lang, 'name', c.name),
      products: c.products.map((p) => ({
        ...p,
        name: translated((p as WithTranslations).translations, lang, 'name', p.name),
        description: translated((p as WithTranslations).translations, lang, 'description', p.description),
        modifierGroups: p.modifierGroups.map((g) => ({
          ...g,
          name: translated((g as WithTranslations).translations, lang, 'name', g.name),
          options: g.options.map((o) => ({ ...o, name: translated((o as WithTranslations).translations, lang, 'name', o.name) })),
        })),
      })),
    })),
  };
}

export function localizePromotions(promotions: PublicPromotion[], lang: Lang): PublicPromotion[] {
  if (lang === 'es') return promotions;
  return promotions.map((p) => ({
    ...p,
    name: translated((p as WithTranslations).translations, lang, 'name', p.name),
    description: translated((p as WithTranslations).translations, lang, 'description', p.description),
  }));
}

/** Banners del carrusel en el idioma del cliente. */
export function localizeSlides(slides: CarouselSlide[], lang: Lang): CarouselSlide[] {
  if (lang === 'es') return slides;
  return slides.map((s) => ({
    ...s,
    title: translated(s.translations, lang, 'title', s.title),
    subtitle: translated(s.translations, lang, 'subtitle', s.subtitle),
  }));
}

/** Textos de la página de inicio en el idioma del cliente (si falta el inglés, el español). */
export function localizeWebsite(website: WebsiteContent | undefined, lang: Lang): WebsiteContent | null {
  if (!website) return null;
  if (lang === 'es') return website;
  const en = website.translations?.en ?? {};
  const fields: (keyof WebsiteTexts)[] = ['heroTitle', 'heroSubtitle', 'aboutTitle', 'aboutText', 'aboutQuote', 'aboutQuoteAuthor'];
  const out = { ...website };
  for (const f of fields) {
    const v = en[f];
    if (typeof v === 'string' && v.trim()) out[f] = v.trim();
  }
  return out;
}

/** Formato de fecha y hora del idioma. */
export const intlLocale = (lang: Lang) => (lang === 'en' ? 'en-US' : 'es-US');
