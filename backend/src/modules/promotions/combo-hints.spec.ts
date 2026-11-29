import { comboHints, type ComboCandidate } from './combo-hints';
import type { EngineLine, EnginePromotion } from './promotion.engine';

const combo: EnginePromotion = {
  id: 'combo1',
  name: 'Combo Clásico',
  type: 'COMBO_PRICE',
  value: null,
  buyQuantity: null,
  getQuantity: null,
  comboPrice: '17.47',
  priority: 0,
  targets: [],
  slots: [
    { name: 'Hamburguesa', quantity: 1, productIds: ['burger'], categoryIds: [] },
    { name: 'Acompañante', quantity: 1, productIds: ['fries'], categoryIds: [] },
    { name: 'Bebida', quantity: 1, productIds: [], categoryIds: ['drinks'] },
  ],
};
const candidates: ComboCandidate[] = [
  { productId: 'soda', categoryId: 'drinks', price: '2.49', needsOptions: false },
  { productId: 'lemonade', categoryId: 'drinks', price: '3.25', needsOptions: true },
  { productId: 'fries', categoryId: 'sides', price: '3.99', needsOptions: false },
  { productId: 'cake', categoryId: 'desserts', price: '5.50', needsOptions: false },
];
const line = (index: number, productId: string, categoryId: string, unitAmount: string, quantity = 1): EngineLine => ({ index, productId, categoryId, unitAmount, quantity });

describe('comboHints', () => {
  it('avisa la bebida que falta y cuánto ahorra cada una', () => {
    const hints = comboHints([line(0, 'burger', 'mains', '12.99'), line(1, 'fries', 'sides', '3.99')], [combo], candidates);
    expect(hints).toHaveLength(1);
    expect(hints[0].slotName).toBe('Bebida');
    // Con limonada: 12.99 + 3.99 + 3.25 = 20.23 → 2.76; con refresco: 19.47 → 2.00
    expect(hints[0].candidates.map((c) => [c.productId, c.saving.toFixed(2), c.needsOptions])).toEqual([
      ['lemonade', '2.76', true],
      ['soda', '2.00', false],
    ]);
    expect(hints[0].saving.toFixed(2)).toBe('2.76');
  });

  it('no avisa si faltan dos huecos o si el pedido no participa', () => {
    expect(comboHints([line(0, 'burger', 'mains', '12.99')], [combo], candidates)).toEqual([]);
    expect(comboHints([line(0, 'cake', 'desserts', '5.50')], [combo], candidates)).toEqual([]);
  });

  it('con el combo completo solo sugiere si arma otro', () => {
    const lines = [line(0, 'burger', 'mains', '12.99'), line(1, 'fries', 'sides', '3.99'), line(2, 'soda', 'drinks', '2.49')];
    expect(comboHints(lines, [combo], candidates)).toEqual([]);
    const two = [line(0, 'burger', 'mains', '12.99', 2), line(1, 'fries', 'sides', '3.99', 2), line(2, 'soda', 'drinks', '2.49')];
    const hints = comboHints(two, [combo], candidates);
    expect(hints[0].candidates[0].productId).toBe('lemonade');
  });

  it('sin combos no hace nada', () => {
    expect(comboHints([line(0, 'burger', 'mains', '12.99')], [{ ...combo, type: 'PERCENT_OFF', value: '10' }], candidates)).toEqual([]);
  });
});
