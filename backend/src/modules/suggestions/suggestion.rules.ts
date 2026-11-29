/**
 * Reglas de las sugerencias ("Va bien con", "Complétalo con"): qué platos se ofrecen junto a otro.
 * Funciones puras: el servicio les pasa el menú y el historial ya leídos de la base de datos.
 */

export const SUGGESTION_KINDS = ['chosen', 'together', 'popular', 'combo'] as const;
export type SuggestionKind = (typeof SUGGESTION_KINDS)[number];

/** Máximo de sugerencias por plato (en la ficha, el carrito y la Caja). */
export const MAX_PAIRS = 3;
/** Para "se pide junto" hacen falta al menos estas órdenes con los dos platos. */
export const TOGETHER_MIN_ORDERS = 3;
/** Historial que se usa para "se pide junto". */
export const TOGETHER_DAYS = 90;

export interface PairingRule {
  productId: string | null;
  categoryId: string | null;
}

export interface PairCandidate {
  id: string;
  categoryId: string;
  /** Activo, visible en el canal, en una categoría visible y no agotado. */
  usable: boolean;
}

export interface PairBase {
  id: string;
  categoryId: string;
  autoFill: boolean;
  rules: PairingRule[];
}

export interface PairPick {
  productId: string;
  kind: Exclude<SuggestionKind, 'combo'>;
}

/**
 * Elige hasta 3 sugerencias para un plato:
 * 1) las que eligió el restaurante (un plato, o el más pedido de una categoría);
 * 2) si faltan y está permitido, lo que la gente pide junto (de otra categoría);
 * 3) si aún faltan, lo más pedido (de otra categoría).
 * Nunca el mismo plato, nada repetido y nada que no se pueda pedir ahora.
 */
export function pickPairs(
  base: PairBase,
  products: Map<string, PairCandidate>,
  popularByCategory: Map<string, string[]>,
  together: { productId: string; orders: number }[],
  popular: string[],
  max = MAX_PAIRS,
): PairPick[] {
  const out: PairPick[] = [];
  const seen = new Set<string>([base.id]);
  const add = (id: string, kind: PairPick['kind'], otherCategory: boolean) => {
    if (out.length >= max || seen.has(id)) return false;
    const p = products.get(id);
    if (!p || !p.usable) return false;
    if (otherCategory && p.categoryId === base.categoryId) return false;
    seen.add(id);
    out.push({ productId: id, kind });
    return true;
  };

  for (const rule of base.rules) {
    if (rule.productId) add(rule.productId, 'chosen', false);
    else if (rule.categoryId) {
      for (const id of popularByCategory.get(rule.categoryId) ?? []) if (add(id, 'chosen', false)) break;
    }
  }
  if (base.autoFill) {
    for (const t of together) if (t.orders >= TOGETHER_MIN_ORDERS) add(t.productId, 'together', true);
    for (const id of popular) add(id, 'popular', true);
  }
  return out;
}

/**
 * Valida lo que el restaurante eligió para un plato: cada fila es un plato o una categoría,
 * sin el mismo plato, sin repetidos y hasta 3.
 */
export function cleanPairingRules(input: { productId?: string | null; categoryId?: string | null }[], baseId: string): PairingRule[] {
  if (input.length > MAX_PAIRS) throw new Error(`Puedes elegir hasta ${MAX_PAIRS}`);
  const out: PairingRule[] = [];
  const keys = new Set<string>();
  for (const row of input) {
    const productId = row.productId?.trim() || null;
    const categoryId = row.categoryId?.trim() || null;
    if ((productId ? 1 : 0) + (categoryId ? 1 : 0) !== 1) throw new Error('Cada sugerencia es un plato o una categoría');
    if (productId === baseId) throw new Error('Un plato no se puede sugerir a sí mismo');
    const key = productId ? `p:${productId}` : `c:${categoryId}`;
    if (keys.has(key)) throw new Error('Hay una sugerencia repetida');
    keys.add(key);
    out.push({ productId, categoryId });
  }
  return out;
}

/** Origen de una línea agregada desde una sugerencia (se guarda para medirla). */
export function cleanSuggestionRef(ref: { kind?: string; from?: string } | undefined | null) {
  if (!ref || !ref.kind || !ref.from) return { kind: null, from: null };
  if (!(SUGGESTION_KINDS as readonly string[]).includes(ref.kind)) return { kind: null, from: null };
  const from = ref.from.trim();
  if (!/^[a-z0-9]{8,40}$/i.test(from)) return { kind: null, from: null };
  return { kind: ref.kind as SuggestionKind, from };
}

/** De "a quién se pidió con quién" (órdenes) saca, por plato, lo que más se pide junto. */
export function togetherIndex(rows: { base: string; other: string; orders: number }[]) {
  const map = new Map<string, { productId: string; orders: number }[]>();
  for (const r of rows) {
    const list = map.get(r.base) ?? [];
    list.push({ productId: r.other, orders: r.orders });
    map.set(r.base, list);
  }
  for (const list of map.values()) list.sort((a, b) => b.orders - a.orders || a.productId.localeCompare(b.productId));
  return map;
}
