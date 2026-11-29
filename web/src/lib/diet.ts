import { pick, type Lang } from './i18n';

/** Etiquetas de los platos (Staff → Menú → plato) para los filtros de la web. */
export const DIET_TAGS = ['vegetarian', 'vegan', 'spicy', 'gluten_free'] as const;
export type DietTag = (typeof DIET_TAGS)[number];

const TAGS: Record<DietTag, [string, string]> = {
  vegetarian: ['Vegetariano', 'Vegetarian'],
  vegan: ['Vegano', 'Vegan'],
  spicy: ['Picante', 'Spicy'],
  gluten_free: ['Sin gluten', 'Gluten-free'],
};

const ALLERGENS: Record<string, [string, string]> = {
  milk: ['lácteos', 'milk'],
  eggs: ['huevo', 'eggs'],
  fish: ['pescado', 'fish'],
  shellfish: ['mariscos', 'shellfish'],
  tree_nuts: ['nueces', 'tree nuts'],
  peanuts: ['maní', 'peanuts'],
  wheat: ['trigo / gluten', 'wheat / gluten'],
  soybeans: ['soya', 'soy'],
  sesame: ['ajonjolí', 'sesame'],
};

export const tagLabel = (tag: string, lang: Lang) => {
  const l = TAGS[tag as DietTag];
  return l ? pick(lang, l[0], l[1]) : tag;
};

export const allergenLabel = (key: string, lang: Lang) => {
  const l = ALLERGENS[key];
  return l ? pick(lang, l[0], l[1]) : key;
};

/** Para buscar sin importar mayúsculas ni acentos. */
export const fold = (s: string) => s.normalize('NFD').replace(/\p{Diacritic}/gu, '').toLowerCase();
