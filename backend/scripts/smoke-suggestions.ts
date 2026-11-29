/**
 * Prueba de humo de las sugerencias: "Va bien con" (elegidas, agotado, validaciones), "Hazlo combo"
 * en la cotización, líneas marcadas como sugerencia, "se mostró" y Panel → Sugerencias.
 * Uso:  npm run smoke:suggestions   (backend encendido y seed hecho)
 *
 * Crea platos y un combo de prueba (solo en el restaurante, no en la web) y al terminar los apaga.
 */
import { randomInt, randomUUID } from 'node:crypto';

try {
  process.loadEnvFile();
} catch {
  // variables del sistema
}

const BASE = `http://localhost:${process.env.PORT ?? 3000}/api/v1`;
let failures = 0;
type Json = Record<string, any>;
const tag = String(randomInt(1000, 9999));
const rid = () => randomUUID().replace(/-/g, '');
const num = (v: unknown) => Number(v ?? 0);

async function api(method: string, path: string, body?: unknown, token = '') {
  const res = await fetch(`${BASE}${path}`, {
    method,
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  return { status: res.status, data: text ? JSON.parse(text) : null } as { status: number; data: any };
}

function check(name: string, ok: boolean, detail?: unknown) {
  if (ok) console.log(`  ✓ ${name}`);
  else {
    failures++;
    console.log(`  ✗ ${name}`);
    if (detail !== undefined) console.log('    ', JSON.stringify(detail).slice(0, 500));
  }
}

async function main() {
  console.log(`\nPrueba de sugerencias y combos → ${BASE}\n`);
  const login = await api('POST', '/auth/login', { email: process.env.SEED_ADMIN_EMAIL, password: process.env.SEED_ADMIN_PASSWORD });
  if (login.status !== 200) {
    console.log('✗ No se pudo iniciar sesión. ¿Está encendido el backend?');
    process.exit(1);
  }
  const A = login.data.accessToken as string;
  const first = await api('GET', '/dashboard/suggestions', undefined, A);
  if (first.status === 404) {
    console.log('✗ El backend no tiene todavía las sugerencias. Detenlo (Ctrl+C), corre "npx prisma migrate dev" y luego "npm run start:dev".');
    process.exit(1);
  }
  const today = first.data?.period?.from as string;

  const categories: string[] = [];
  const products: string[] = [];
  let comboId = '';
  let burgerId = '';
  const name = (s: string) => `${s} ${tag}`;

  try {
    console.log('Preparación');
    const cat = async (label: string) => {
      const c = (await api('POST', '/menu/categories', { name: name(label), visibleOnline: false }, A)).data as Json;
      categories.push(c.id);
      return c;
    };
    const mains = await cat('Prueba hamburguesas');
    const sides = await cat('Prueba acompañantes');
    const drinks = await cat('Prueba bebidas');
    const make = async (label: string, categoryId: string, price: number) => {
      const p = (await api('POST', '/menu/products', { categoryId, name: name(label), price, visibleOnline: false }, A)).data as Json;
      products.push(p.id);
      return p;
    };
    const burger = await make('Hamburguesa', mains.id, 12.99);
    burgerId = burger.id;
    const fries = await make('Papas', sides.id, 3.99);
    const soda = await make('Refresco', drinks.id, 2.49);
    const lemonade = await make('Limonada', drinks.id, 3.25);
    check('se preparan 3 categorías y 4 platos', products.length === 4 && categories.length === 3);

    console.log('\nVa bien con');
    const set = await api('PUT', `/suggestions/products/${burger.id}`, { autoFill: false, items: [{ productId: fries.id }, { categoryId: drinks.id }] }, A);
    check('se guardan un plato y una categoría', set.status === 200 && set.data?.items?.length === 2 && set.data.autoFill === false, set.data);
    check('la categoría se muestra con su nombre', set.data?.items?.[1]?.kind === 'category' && set.data.items[1].name === drinks.name, set.data?.items);
    const tooMany = await api('PUT', `/suggestions/products/${burger.id}`, { autoFill: true, items: [{ productId: fries.id }, { productId: soda.id }, { productId: lemonade.id }, { categoryId: sides.id }] }, A);
    check('rechaza más de 3', tooMany.status === 400, tooMany.data);
    const self = await api('PUT', `/suggestions/products/${burger.id}`, { autoFill: true, items: [{ productId: burger.id }] }, A);
    check('rechaza sugerirse a sí mismo', self.status === 400, self.data);
    const ghost = await api('PUT', `/suggestions/products/${burger.id}`, { autoFill: true, items: [{ productId: 'clxnoexiste0000000000' }] }, A);
    check('rechaza un plato que no existe', ghost.status === 400, ghost.data);
    const both = await api('PUT', `/suggestions/products/${burger.id}`, { autoFill: true, items: [{ productId: fries.id, categoryId: drinks.id }] }, A);
    check('rechaza plato y categoría en la misma fila', both.status === 400, both.data);
    const anon = await api('PUT', `/suggestions/products/${burger.id}`, { autoFill: true, items: [] });
    check('sin sesión no se puede cambiar', anon.status === 401, anon.data);
    const stillThere = (await api('GET', `/suggestions/products/${burger.id}`, undefined, A)).data as Json;
    check('lo rechazado no cambió lo guardado', stillThere.items?.length === 2 && stillThere.autoFill === false, stillThere);

    const menuPairs = async () => {
      const menu = (await api('GET', '/menu?channel=dine_in', undefined, A)).data as Json;
      const all = (menu.categories as Json[]).flatMap((c) => c.products as Json[]);
      return (all.find((p) => p.id === burger.id)?.pairs ?? []) as Json[];
    };
    let pairs = await menuPairs();
    check('el menú trae las sugerencias del plato: papas y una bebida', pairs.length === 2 && pairs[0].productId === fries.id && [soda.id, lemonade.id].includes(pairs[1].productId) && pairs.every((p) => p.kind === 'chosen'), pairs);
    await api('PATCH', `/menu/products/${fries.id}/availability`, { isAvailable: false }, A);
    pairs = await menuPairs();
    check('un plato agotado no se sugiere', !pairs.some((p) => p.productId === fries.id) && pairs.length === 1, pairs);
    await api('PATCH', `/menu/products/${fries.id}/availability`, { isAvailable: true }, A);

    console.log('\nHazlo combo');
    const comboPrice = Math.round((12.99 + 3.99 + 2.49 - 2) * 100) / 100;
    const combo = await api('POST', '/promotions', {
      name: name('Combo Clásico'),
      type: 'COMBO_PRICE',
      comboPrice,
      appliesDineIn: true,
      appliesOnline: false,
      comboSlots: [
        { name: 'Hamburguesa', quantity: 1, productIds: [burger.id], categoryIds: [] },
        { name: 'Acompañante', quantity: 1, productIds: [fries.id], categoryIds: [] },
        { name: 'Bebida', quantity: 1, productIds: [], categoryIds: [drinks.id] },
      ],
    }, A);
    comboId = combo.data?.id ?? '';
    check('se crea el combo de prueba', combo.status === 201, combo.data);
    const quote = (items: Json[]) => api('POST', '/orders/quote', { items }, A);
    let q = (await quote([{ productId: burger.id, quantity: 1 }, { productId: fries.id, quantity: 1 }])).data as Json;
    const hint = (q.comboHints as Json[] | undefined)?.find((h) => h.promotionId === comboId);
    check('con hamburguesa y papas avisa que falta la bebida', !!hint && hint.slotName === 'Bebida', q.comboHints);
    const sodaHint = (hint?.candidates as Json[] | undefined)?.find((c) => c.productId === soda.id);
    check(`con refresco ahorra $2.00 (${sodaHint?.saving})`, num(sodaHint?.saving) === 2, hint);
    q = (await quote([{ productId: burger.id, quantity: 1 }])).data as Json;
    check('con solo la hamburguesa no avisa (faltan dos)', !(q.comboHints as Json[]).some((h) => h.promotionId === comboId), q.comboHints);
    q = (await quote([{ productId: burger.id, quantity: 1 }, { productId: fries.id, quantity: 1 }, { productId: soda.id, quantity: 1 }])).data as Json;
    check('con el combo completo dice "Combo aplicado" y ya no avisa', (q.combosApplied as Json[]).some((c) => c.promotionId === comboId && num(c.amount) === 2) && !(q.comboHints as Json[]).some((h) => h.promotionId === comboId), q);

    console.log('\nMedición');
    const order = await api('POST', '/orders', {
      clientRequestId: rid(),
      fulfillmentType: 'TAKEOUT',
      customerName: name('Prueba sugerencias'),
      items: [
        { productId: burger.id, quantity: 1 },
        { productId: fries.id, quantity: 1, suggestion: { kind: 'chosen', from: burger.id } },
        { productId: soda.id, quantity: 1, suggestion: { kind: 'combo', from: comboId } },
      ],
    }, A);
    check('se hace una orden con papas sugeridas y la bebida del combo', order.status === 201, order.data);
    const bad = await api('POST', '/orders', { clientRequestId: rid(), fulfillmentType: 'TAKEOUT', items: [{ productId: soda.id, quantity: 1, suggestion: { kind: 'otro', from: burger.id } }] }, A);
    check('rechaza un origen de sugerencia que no existe', bad.status === 400, bad.data);
    const seenStaff = await api('POST', '/suggestions/seen', { items: [{ kind: 'chosen', from: burger.id, productId: fries.id }, { kind: 'combo', from: comboId, productId: soda.id }] }, A);
    check('la Caja avisa qué sugerencias mostró', seenStaff.status === 204, seenStaff.data);
    const seenWeb = await api('POST', '/suggestions/seen', { items: [{ kind: 'chosen', from: burger.id, productId: fries.id }] });
    check('la web (sin sesión) también puede avisar', seenWeb.status === 204, seenWeb.data);
    const seenBad = await api('POST', '/suggestions/seen', { items: [{ kind: 'otro', from: burger.id, productId: fries.id }] });
    check('rechaza un aviso con tipo inválido', seenBad.status === 400, seenBad.data);

    const panel = (await api('GET', `/dashboard/suggestions?from=${today}&to=${today}`, undefined, A)).data as Json;
    const rows = (panel.rows ?? []) as Json[];
    const friesRow = rows.find((r) => r.kind === 'chosen' && r.baseId === burger.id && r.productId === fries.id);
    check(`Panel: papas con la hamburguesa, mostrada ${friesRow?.shown} y agregada ${friesRow?.added}`, friesRow?.shown >= 2 && friesRow?.added === 1 && friesRow.baseName === burger.name, friesRow);
    const comboRow = rows.find((r) => r.kind === 'combo' && r.baseId === comboId && r.productId === soda.id);
    check('Panel: la bebida del combo con el nombre del combo', comboRow?.added === 1 && comboRow.baseName === name('Combo Clásico'), comboRow);
    check(`Panel: combos completados (${panel.summary?.combosCompleted}) y su descuento ($${panel.summary?.comboDiscount})`, panel.summary?.combosCompleted >= 1 && panel.summary?.comboDiscount >= 2, panel.summary);
    check('Panel: vendido por sugerencias en Caja', panel.summary?.byChannel?.pos >= 3.99 && panel.summary?.sales >= 3.99, panel.summary);
    const noPerm = await api('GET', `/dashboard/suggestions?from=${today}&to=${today}`);
    check('el Panel requiere sesión', noPerm.status === 401, noPerm.data);
  } finally {
    if (burgerId) await api('PUT', `/suggestions/products/${burgerId}`, { autoFill: true, items: [] }, A);
    if (comboId) await api('DELETE', `/promotions/${comboId}`, undefined, A);
    for (const id of products) await api('PATCH', `/menu/products/${id}`, { isActive: false }, A);
    for (const id of categories) await api('PATCH', `/menu/categories/${id}`, { isActive: false }, A);
  }

  console.log(failures === 0 ? '\n✅ Todo correcto\n' : `\n❌ ${failures} comprobación(es) fallaron\n`);
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((error) => {
  console.error('\n✗ Error inesperado:', error);
  process.exit(1);
});
