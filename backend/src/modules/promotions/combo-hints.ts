import { Decimal } from '@prisma/client/runtime/library';
import { applyPromotions, type EngineLine, type EnginePromotion } from './promotion.engine';

/** Un plato que podría completar un combo (precio base; si tiene opciones obligatorias se abre su ficha). */
export interface ComboCandidate {
  productId: string;
  categoryId: string;
  price: Decimal.Value;
  needsOptions: boolean;
}

export interface ComboHint {
  promotionId: string;
  name: string;
  /** Nombre del hueco que falta ("Bebida"). */
  slotName: string;
  /** Lo más que ahorra el cliente al agregar uno de los candidatos. */
  saving: Decimal;
  candidates: { productId: string; saving: Decimal; needsOptions: boolean }[];
}

const MAX_CANDIDATES_TRIED = 30;
const MIN = new Decimal('0.01');

const total = (allocs: { amount: Decimal }[]) => allocs.reduce((s, a) => s.plus(a.amount), new Decimal(0));
const inSlot = (p: { productId: string; categoryId: string }, slot: EnginePromotion['slots'][number]) =>
  slot.productIds.includes(p.productId) || slot.categoryIds.includes(p.categoryId);

/**
 * "Hazlo combo": para cada combo en el que el pedido ya participa, prueba agregar UN plato más
 * y se queda con los que hacen que ese combo se aplique (o se aplique otra vez) y ahorren dinero.
 * El ahorro es la diferencia real del motor de promociones, no una estimación.
 */
export function comboHints(
  lines: EngineLine[],
  promotions: EnginePromotion[],
  candidates: ComboCandidate[],
  max = 2,
): ComboHint[] {
  const combos = promotions.filter((p) => p.type === 'COMBO_PRICE' && p.comboPrice !== null && p.slots.length > 0);
  if (combos.length === 0 || lines.length === 0) return [];

  const base = applyPromotions(lines, promotions);
  const baseTotal = total(base);
  const baseFor = (id: string, allocs = base) => total(allocs.filter((a) => a.promotionId === id));
  const linesOf = (id: string, allocs = base) => new Set(allocs.filter((a) => a.promotionId === id).flatMap((a) => [...a.perLine.keys()]));

  const hints: ComboHint[] = [];
  for (const combo of combos) {
    const participates = lines.some((l) => combo.slots.some((s) => inSlot(l, s)));
    if (!participates) continue;
    const before = baseFor(combo.id);
    const covered = linesOf(combo.id);
    const tried = candidates
      .filter((c) => combo.slots.some((s) => inSlot(c, s)))
      .sort((a, b) => new Decimal(a.price).comparedTo(new Decimal(b.price)))
      .slice(0, MAX_CANDIDATES_TRIED);

    const found: { c: ComboCandidate; saving: Decimal }[] = [];
    for (const c of tried) {
      const next = applyPromotions(
        [...lines, { index: lines.length, productId: c.productId, categoryId: c.categoryId, unitAmount: c.price, quantity: 1 }],
        promotions,
      );
      const saving = total(next).minus(baseTotal);
      // Debe completar un combo más: el plato nuevo entra y nada de lo que ya estaba en el combo sale
      // (cambiar el refresco por una limonada no es "completar", es otra venta).
      const now = linesOf(combo.id, next);
      const completes = now.has(lines.length) && [...covered].every((i) => now.has(i));
      if (saving.gte(MIN) && completes && baseFor(combo.id, next).gt(before)) found.push({ c, saving });
    }
    if (found.length === 0) continue;
    found.sort((a, b) => b.saving.comparedTo(a.saving) || new Decimal(a.c.price).comparedTo(new Decimal(b.c.price)));
    const top = found.slice(0, 3);
    const slot = combo.slots.find((s) => inSlot(top[0].c, s));
    hints.push({
      promotionId: combo.id,
      name: combo.name,
      slotName: slot?.name ?? '',
      saving: top[0].saving,
      candidates: top.map((f) => ({ productId: f.c.productId, saving: f.saving, needsOptions: f.c.needsOptions })),
    });
  }
  return hints.sort((a, b) => b.saving.comparedTo(a.saving)).slice(0, max);
}
