'use client';

import { request } from './api';
import type { CartLine } from './cart';
import { createStore } from './store';
import type { ComboHint, MenuProduct, Quote, SuggestionRef } from './types';

/** Un plato que se puede agregar sin elegir opciones. */
export const quickAddable = (p: MenuProduct) => p.isAvailable && !p.modifierGroups.some((g) => g.minSelect > 0);

/** "Va bien con" de un plato, resueltos contra el menú (nada agotado ni repetido). */
export function pairsOf(product: MenuProduct, byId: Map<string, MenuProduct>, exclude: Set<string> = new Set()) {
  const out: { product: MenuProduct; ref: SuggestionRef }[] = [];
  for (const pair of product.pairs ?? []) {
    const p = byId.get(pair.productId);
    if (!p || !p.isAvailable || exclude.has(p.id) || out.some((o) => o.product.id === p.id)) continue;
    out.push({ product: p, ref: { kind: pair.kind, from: product.id } });
  }
  return out;
}

export interface CartOffers {
  /** Lo que completa un combo (con lo que ahorra cada opción). */
  combo: { hint: ComboHint; options: { product: MenuProduct; saving: number; ref: SuggestionRef }[] } | null;
  /** "Va bien con" de lo que hay en el carrito, de lo último agregado a lo primero. */
  pairs: { product: MenuProduct; ref: SuggestionRef }[];
}

export function cartOffers(lines: CartLine[], byId: Map<string, MenuProduct>, quote: Quote | null, max = 3): CartOffers {
  const inCart = new Set(lines.map((l) => l.productId));
  let combo: CartOffers['combo'] = null;
  const hint = quote?.comboHints?.[0];
  if (hint) {
    const options = hint.candidates
      .map((c) => ({ product: byId.get(c.productId), saving: Number(c.saving) }))
      .filter((o): o is { product: MenuProduct; saving: number } => !!o.product && o.product.isAvailable)
      .slice(0, 3)
      .map((o) => ({ ...o, ref: { kind: 'combo' as const, from: hint.promotionId } }));
    if (options.length) combo = { hint, options };
  }
  const taken = new Set([...inCart, ...(combo?.options.map((o) => o.product.id) ?? [])]);
  const pairs: CartOffers['pairs'] = [];
  for (const line of [...lines].reverse()) {
    const product = byId.get(line.productId);
    if (!product) continue;
    for (const p of pairsOf(product, byId, taken)) {
      if (pairs.length >= max) break;
      taken.add(p.product.id);
      pairs.push(p);
    }
  }
  return { combo, pairs };
}

const seen = new Set<string>();

/** Avisa qué sugerencias se mostraron (una vez por visita a la página; si falla, no importa). */
export function reportSeen(items: { ref: SuggestionRef; productId: string }[]) {
  const fresh = items
    .map((i) => ({ kind: i.ref.kind, from: i.ref.from, productId: i.productId }))
    .filter((i) => {
      const key = `${i.kind}|${i.from}|${i.productId}`;
      if (seen.has(key)) return false;
      seen.add(key);
      return true;
    });
  if (fresh.length === 0) return;
  request<null>('/suggestions/seen', { method: 'POST', body: JSON.stringify({ items: fresh }) }).catch(() => undefined);
}

/** "No, gracias" en el carrito: no se vuelve a ofrecer en esta visita. */
const dismissedStore = createStore<{ pairs: boolean }>('dm-suggest-dismissed', { pairs: false }, { session: true });
export const useSuggestionsDismissed = () => dismissedStore.use().pairs;
export const dismissSuggestions = () => dismissedStore.set({ pairs: true });
