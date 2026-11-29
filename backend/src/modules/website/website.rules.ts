/** Reglas del contenido de la página web del restaurante (portada, historia, galería, redes). */

export const MAX_GALLERY = 12;
export const SOCIAL_NETWORKS = ['instagram', 'facebook', 'tiktok', 'youtube', 'x'] as const;
export type SocialNetwork = (typeof SOCIAL_NETWORKS)[number];

/** Textos que se traducen. */
export const WEB_TEXT_FIELDS = ['heroTitle', 'heroSubtitle', 'aboutTitle', 'aboutText', 'aboutQuote', 'aboutQuoteAuthor'] as const;
export type WebTextField = (typeof WEB_TEXT_FIELDS)[number];
export type WebTexts = Partial<Record<WebTextField, string | null>>;

export const TEXT_LIMITS: Record<WebTextField, number> = {
  heroTitle: 90,
  heroSubtitle: 220,
  aboutTitle: 90,
  aboutText: 900,
  aboutQuote: 220,
  aboutQuoteAuthor: 80,
};

const HOSTS: Record<SocialNetwork, string[]> = {
  instagram: ['instagram.com'],
  facebook: ['facebook.com', 'fb.com'],
  tiktok: ['tiktok.com'],
  youtube: ['youtube.com', 'youtu.be'],
  x: ['x.com', 'twitter.com'],
};

/** Texto limpio: sin espacios de más; vacío = null. Lanza Error si se pasa del límite. */
export function cleanText(field: WebTextField, value: unknown): string | null {
  if (value === null || value === undefined) return null;
  if (typeof value !== 'string') throw new Error('Texto inválido');
  const v = value.replace(/\r\n/g, '\n').replace(/[ \t]+/g, ' ').trim();
  if (!v) return null;
  if (v.length > TEXT_LIMITS[field]) throw new Error(`El texto es muy largo (máximo ${TEXT_LIMITS[field]} caracteres)`);
  return v;
}

/**
 * Enlace de una red social: acepta la dirección completa o solo el usuario ("@gopicadera" o
 * "gopicadera") y devuelve https://<red>/<usuario>. Solo https y solo el dominio de esa red.
 */
export function cleanSocialLink(network: SocialNetwork, value: unknown): string | null {
  if (value === null || value === undefined) return null;
  if (typeof value !== 'string') throw new Error('Enlace inválido');
  const v = value.trim();
  if (!v) return null;
  const handle = v.replace(/^@/, '');
  if (/^[A-Za-z0-9._-]{1,60}$/.test(handle) && !handle.includes('..')) {
    const base = { instagram: 'instagram.com', facebook: 'facebook.com', tiktok: 'tiktok.com/@', youtube: 'youtube.com/@', x: 'x.com' }[network];
    return `https://${base}${base.endsWith('@') ? '' : '/'}${handle}`;
  }
  let url: URL;
  try {
    url = new URL(/^https?:\/\//i.test(v) ? v : `https://${v}`);
  } catch {
    throw new Error(`El enlace de ${network} no es válido`);
  }
  const host = url.hostname.toLowerCase().replace(/^www\.|^m\./, '');
  if (!HOSTS[network].includes(host)) throw new Error(`El enlace de ${network} debe ser de ${HOSTS[network][0]}`);
  url.protocol = 'https:';
  url.hostname = host;
  url.hash = '';
  return url.toString().replace(/\/$/, '');
}

export function cleanSocialLinks(input: unknown): Partial<Record<SocialNetwork, string>> {
  if (input === null || input === undefined) return {};
  if (typeof input !== 'object' || Array.isArray(input)) throw new Error('Redes sociales inválidas');
  const out: Partial<Record<SocialNetwork, string>> = {};
  for (const [key, value] of Object.entries(input as Record<string, unknown>)) {
    if (!(SOCIAL_NETWORKS as readonly string[]).includes(key)) throw new Error(`Red social desconocida: ${key}`);
    const link = cleanSocialLink(key as SocialNetwork, value);
    if (link) out[key as SocialNetwork] = link;
  }
  return out;
}

/** Nuevo orden de la galería: deben ser exactamente las mismas fotos, sin repetir. */
export function reorderGallery(current: string[], next: string[]) {
  if (next.length !== current.length || new Set(next).size !== next.length || next.some((u) => !current.includes(u))) {
    throw new Error('El nuevo orden debe tener las mismas fotos');
  }
  return next;
}

/** Textos en inglés guardados aparte: { en: { heroTitle, ... } }. */
export function cleanTranslations(input: unknown): { en?: WebTexts } {
  if (input === null || input === undefined) return {};
  if (typeof input !== 'object' || Array.isArray(input)) throw new Error('Traducciones inválidas');
  const en = (input as Record<string, unknown>).en;
  if (en === undefined || en === null) return {};
  if (typeof en !== 'object' || Array.isArray(en)) throw new Error('Traducciones inválidas');
  const out: WebTexts = {};
  for (const [key, value] of Object.entries(en as Record<string, unknown>)) {
    if (!(WEB_TEXT_FIELDS as readonly string[]).includes(key)) throw new Error(`Campo desconocido: ${key}`);
    const v = cleanText(key as WebTextField, value);
    if (v) out[key as WebTextField] = v;
  }
  return Object.keys(out).length ? { en: out } : {};
}
