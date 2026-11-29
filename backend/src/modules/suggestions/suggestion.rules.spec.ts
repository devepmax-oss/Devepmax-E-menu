import { cleanPairingRules, cleanSuggestionRef, pickPairs, togetherIndex, type PairCandidate } from './suggestion.rules';

const products = new Map<string, PairCandidate>(
  [
    ['burger', 'mains', true],
    ['burger2', 'mains', true],
    ['fries', 'sides', true],
    ['rings', 'sides', true],
    ['soda', 'drinks', true],
    ['lemonade', 'drinks', true],
    ['flan', 'desserts', false],
    ['cake', 'desserts', true],
  ].map(([id, categoryId, usable]) => [id as string, { id: id as string, categoryId: categoryId as string, usable: usable as boolean }]),
);
const byCategory = new Map([
  ['drinks', ['lemonade', 'soda']],
  ['desserts', ['flan', 'cake']],
  ['sides', ['fries', 'rings']],
]);

describe('pickPairs', () => {
  it('usa primero lo elegido: un plato y el más pedido de una categoría', () => {
    const r = pickPairs(
      { id: 'burger', categoryId: 'mains', autoFill: false, rules: [{ productId: 'fries', categoryId: null }, { productId: null, categoryId: 'drinks' }] },
      products, byCategory, [], [],
    );
    expect(r).toEqual([{ productId: 'fries', kind: 'chosen' }, { productId: 'lemonade', kind: 'chosen' }]);
  });

  it('salta lo agotado y toma el siguiente de la categoría', () => {
    const r = pickPairs({ id: 'burger', categoryId: 'mains', autoFill: false, rules: [{ productId: null, categoryId: 'desserts' }] }, products, byCategory, [], []);
    expect(r).toEqual([{ productId: 'cake', kind: 'chosen' }]);
  });

  it('completa con lo que se pide junto (mínimo 3 órdenes, otra categoría) y luego lo más pedido', () => {
    const r = pickPairs(
      { id: 'burger', categoryId: 'mains', autoFill: true, rules: [{ productId: 'fries', categoryId: null }] },
      products, byCategory,
      [{ productId: 'fries', orders: 9 }, { productId: 'burger2', orders: 8 }, { productId: 'soda', orders: 5 }, { productId: 'rings', orders: 2 }],
      ['burger2', 'rings', 'cake'],
    );
    expect(r).toEqual([
      { productId: 'fries', kind: 'chosen' },
      { productId: 'soda', kind: 'together' },
      { productId: 'rings', kind: 'popular' },
    ]);
  });

  it('sin autocompletar solo da lo elegido; nunca el mismo plato', () => {
    const r = pickPairs({ id: 'fries', categoryId: 'sides', autoFill: false, rules: [{ productId: 'fries', categoryId: null }] }, products, byCategory, [], ['soda']);
    expect(r).toEqual([]);
  });

  it('máximo 3', () => {
    const r = pickPairs({ id: 'burger', categoryId: 'mains', autoFill: true, rules: [] }, products, byCategory, [], ['fries', 'rings', 'soda', 'cake']);
    expect(r).toHaveLength(3);
  });
});

describe('cleanPairingRules', () => {
  it('acepta platos y categorías', () => {
    expect(cleanPairingRules([{ productId: 'fries' }, { categoryId: 'drinks' }], 'burger')).toEqual([
      { productId: 'fries', categoryId: null },
      { productId: null, categoryId: 'drinks' },
    ]);
  });
  it('rechaza más de 3, repetidos, a sí mismo y filas sin uno de los dos', () => {
    expect(() => cleanPairingRules([{ productId: 'a' }, { productId: 'b' }, { productId: 'c' }, { productId: 'd' }], 'x')).toThrow('hasta 3');
    expect(() => cleanPairingRules([{ productId: 'a' }, { productId: 'a' }], 'x')).toThrow('repetida');
    expect(() => cleanPairingRules([{ productId: 'x' }], 'x')).toThrow('sí mismo');
    expect(() => cleanPairingRules([{ productId: 'a', categoryId: 'b' }], 'x')).toThrow('plato o una categoría');
    expect(() => cleanPairingRules([{}], 'x')).toThrow('plato o una categoría');
  });
});

describe('cleanSuggestionRef', () => {
  it('guarda solo tipos e ids válidos', () => {
    expect(cleanSuggestionRef({ kind: 'chosen', from: 'clx1234567890' })).toEqual({ kind: 'chosen', from: 'clx1234567890' });
    expect(cleanSuggestionRef({ kind: 'otro', from: 'clx1234567890' })).toEqual({ kind: null, from: null });
    expect(cleanSuggestionRef({ kind: 'combo', from: 'x; drop' })).toEqual({ kind: null, from: null });
    expect(cleanSuggestionRef(undefined)).toEqual({ kind: null, from: null });
  });
});

describe('togetherIndex', () => {
  it('ordena por órdenes', () => {
    const idx = togetherIndex([
      { base: 'a', other: 'b', orders: 2 },
      { base: 'a', other: 'c', orders: 7 },
    ]);
    expect(idx.get('a')).toEqual([{ productId: 'c', orders: 7 }, { productId: 'b', orders: 2 }]);
  });
});
