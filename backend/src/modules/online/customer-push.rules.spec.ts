import { addEntry, pushEntry, splitEntry, stageMessage } from './customer-push.rules';

const TOKEN = 'dX1abcDEF_ghi-jkl:mno.pqrstuvwxyz0123456789';

describe('avisos al cliente', () => {
  it('guarda el idioma con el token y rechaza tokens raros', () => {
    expect(pushEntry(TOKEN, 'en')).toBe(`en|${TOKEN}`);
    expect(pushEntry(TOKEN, 'fr')).toBe(`es|${TOKEN}`);
    expect(() => pushEntry('corto', 'es')).toThrow('inválido');
    expect(() => pushEntry(`${TOKEN} <script>`, 'es')).toThrow('inválido');
    expect(splitEntry(`en|${TOKEN}`)).toEqual({ lang: 'en', token: TOKEN });
  });

  it('un pedido lo siguen hasta 3 teléfonos, sin repetir', () => {
    const a = `es|${TOKEN}a`;
    const b = `es|${TOKEN}b`;
    const c = `es|${TOKEN}c`;
    const d = `en|${TOKEN}d`;
    expect(addEntry([a, b], `en|${TOKEN}a`)).toEqual([b, `en|${TOKEN}a`]);
    expect(addEntry([a, b, c], d)).toEqual([b, c, d]);
  });

  it('dice lo que corresponde en cada paso', () => {
    expect(stageMessage('received', 'PICKUP', 7, 'GoPicadera', 'es')).toBeNull();
    expect(stageMessage('preparing', 'PICKUP', 7, 'GoPicadera', 'es')?.body).toBe('Tu pedido #7 está en la cocina.');
    expect(stageMessage('ready', 'PICKUP', 7, 'GoPicadera', 'es')?.body).toContain('Pasa a recogerlo');
    expect(stageMessage('ready', 'DELIVERY', 7, 'GoPicadera', 'en')?.body).toContain('will leave shortly');
    expect(stageMessage('on_the_way', 'DELIVERY', 7, 'GoPicadera', 'es')?.body).toContain('va en camino');
    expect(stageMessage('completed', 'PICKUP', 7, 'GoPicadera', 'es')).toBeNull();
    expect(stageMessage('completed', 'DELIVERY', 7, 'GoPicadera', 'es')?.body).toContain('entregado');
    expect(stageMessage('cancelled', 'PICKUP', 7, 'GoPicadera', 'es')?.title).toBe('GoPicadera');
  });
});
