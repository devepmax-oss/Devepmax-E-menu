/**
 * Prueba de humo del carrusel: anuncios (crear, validar, imagen, fechas, pausar), promociones con
 * imagen y "mostrar en el carrusel", plato agotado que oculta el anuncio y el orden.
 * Uso:  npm run smoke:carousel   (backend encendido y seed hecho)
 *
 * Todo lo de prueba se ve solo en la tablet de mesa (no en la app ni en la web) y se borra al final.
 */
import { randomInt } from 'node:crypto';

try {
  process.loadEnvFile();
} catch {
  // variables del sistema
}

const BASE = `http://localhost:${process.env.PORT ?? 3000}/api/v1`;
let failures = 0;
type Json = Record<string, any>;
const tag = String(randomInt(1000, 9999));
// Imagen PNG de 2×2 px para las pruebas de subida.
const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEklEQVR4nGP4XyX1v0qKAUIBAC+2Bk26KZ4mAAAAAElFTkSuQmCC', 'base64');

async function api(method: string, path: string, body?: unknown, token = '') {
  const res = await fetch(`${BASE}${path}`, {
    method,
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  return { status: res.status, data: text ? JSON.parse(text) : null } as { status: number; data: any };
}

async function upload(path: string, token: string) {
  const form = new FormData();
  form.append('file', new Blob([PNG], { type: 'image/png' }), 'prueba.png');
  const res = await fetch(`${BASE}${path}`, { method: 'POST', headers: { Authorization: `Bearer ${token}` }, body: form });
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

const slides = async (surface: string) => ((await api('GET', `/carousel/public?surface=${surface}`)).data?.slides ?? []) as Json[];
const ids = (list: Json[]) => list.map((s) => s.id);

async function main() {
  console.log(`\nPrueba del carrusel → ${BASE}\n`);
  const login = await api('POST', '/auth/login', { email: process.env.SEED_ADMIN_EMAIL, password: process.env.SEED_ADMIN_PASSWORD });
  if (login.status !== 200) {
    console.log('✗ No se pudo iniciar sesión. ¿Está encendido el backend?');
    process.exit(1);
  }
  const A = login.data.accessToken as string;
  const first = await api('GET', '/carousel', undefined, A);
  if (first.status === 404) {
    console.log('✗ El backend no tiene todavía el carrusel. Detenlo (Ctrl+C), corre "npx prisma migrate dev" y luego "npm run start:dev".');
    process.exit(1);
  }

  const name = (s: string) => `${s} ${tag}`;
  const banners: string[] = [];
  let promoId = '';
  let productId = '';
  let categoryId = '';
  const tabletOnly = { showApp: false, showWeb: false, showTablet: true };

  try {
    console.log('Preparación');
    const cat = (await api('POST', '/menu/categories', { name: name('Prueba carrusel'), visibleOnline: false }, A)).data as Json;
    categoryId = cat.id;
    const product = (await api('POST', '/menu/products', { categoryId, name: name('Mofongo prueba'), price: 18.99, visibleOnline: false }, A)).data as Json;
    productId = product.id;
    check('plato de prueba creado', !!productId, product);

    console.log('\nAnuncios');
    const created = await api('POST', '/carousel/banners', { title: name('Nuevo mofongo'), subtitle: 'Ya en el menú', linkType: 'PRODUCT', linkId: productId, ...tabletOnly, translations: { en: { title: 'New mofongo' } } }, A);
    const bannerA = (created.data?.items ?? []).find((i: Json) => i.title === name('Nuevo mofongo'));
    check('crear anuncio', created.status === 201 && !!bannerA, created.data);
    if (!bannerA) throw new Error('sin anuncio');
    banners.push(bannerA.id);
    check('el anuncio sabe qué plato abre', bannerA.linkName === name('Mofongo prueba') && bannerA.state === 'ACTIVE', bannerA);
    await api('PUT', '/carousel/order', { items: [{ kind: 'banner', id: bannerA.id }] }, A);

    const noWhere = await api('POST', '/carousel/banners', { title: 'x', showApp: false, showWeb: false, showTablet: false }, A);
    check('sin dónde se ve → 400', noWhere.status === 400 && /dónde se ve/.test(noWhere.data?.message), noWhere.data);
    const noTitle = await api('POST', '/carousel/banners', { title: '   ' }, A);
    check('sin título → 400', noTitle.status === 400, noTitle.data);
    const noTarget = await api('POST', '/carousel/banners', { title: 'x', linkType: 'CATEGORY' }, A);
    check('abrir categoría sin elegirla → 400', noTarget.status === 400 && /categoría/.test(noTarget.data?.message), noTarget.data);
    const ghost = await api('POST', '/carousel/banners', { title: 'x', linkType: 'PRODUCT', linkId: 'no-existe' }, A);
    check('plato que no existe → 400', ghost.status === 400 && /ya no existe/.test(ghost.data?.message), ghost.data);
    const badDates = await api('POST', '/carousel/banners', { title: 'x', startsAt: '2030-01-02T00:00:00Z', endsAt: '2030-01-01T00:00:00Z' }, A);
    check('fin antes del inicio → 400', badDates.status === 400, badDates.data);

    let tablet = await slides('tablet');
    const slideA = tablet.find((s) => s.id === bannerA.id);
    check('sale en la tablet con su enlace y traducción', slideA?.link?.type === 'PRODUCT' && slideA?.link?.id === productId && slideA?.translations?.en?.title === 'New mofongo', slideA);
    check('no sale en la web ni en la app', !ids(await slides('web')).includes(bannerA.id) && !ids(await slides('app')).includes(bannerA.id));

    await api('PATCH', `/menu/products/${productId}/availability`, { isAvailable: false }, A);
    check('plato agotado → el anuncio se oculta', !ids(await slides('tablet')).includes(bannerA.id));
    await api('PATCH', `/menu/products/${productId}/availability`, { isAvailable: true }, A);
    check('plato disponible otra vez → vuelve', ids(await slides('tablet')).includes(bannerA.id));

    console.log('\nImagen y texto encima');
    const img = await upload(`/carousel/banners/${bannerA.id}/image`, A);
    const withImg = (img.data?.items ?? []).find((i: Json) => i.id === bannerA.id);
    check('subir imagen', img.status === 200 && /\.webp$/.test(withImg?.imageUrl ?? ''), img.data);
    await api('PATCH', `/carousel/banners/${bannerA.id}`, { overlay: false }, A);
    tablet = await slides('tablet');
    check('texto encima apagado', tablet.find((s) => s.id === bannerA.id)?.overlay === false);
    await api('DELETE', `/carousel/banners/${bannerA.id}/image`, undefined, A);
    tablet = await slides('tablet');
    const noImg = tablet.find((s) => s.id === bannerA.id);
    check('sin imagen el texto vuelve a verse', noImg?.imageUrl === null && noImg?.overlay === true, noImg);

    console.log('\nFechas y pausa');
    const tomorrow = new Date(Date.now() + 86_400_000).toISOString();
    const later = await api('POST', '/carousel/banners', { title: name('Música en vivo'), ...tabletOnly, startsAt: tomorrow }, A);
    const bannerB = (later.data?.items ?? []).find((i: Json) => i.title === name('Música en vivo'));
    if (bannerB) banners.push(bannerB.id);
    check('programado para mañana', bannerB?.state === 'SCHEDULED', bannerB);
    check('todavía no sale', !ids(await slides('tablet')).includes(bannerB?.id));
    await api('PATCH', `/carousel/banners/${bannerA.id}`, { isActive: false }, A);
    check('pausado → no sale', !ids(await slides('tablet')).includes(bannerA.id));
    const paused = (await api('GET', '/carousel', undefined, A)).data?.items?.find((i: Json) => i.id === bannerA.id);
    check('en Staff queda como pausado', paused?.state === 'INACTIVE', paused);
    await api('PATCH', `/carousel/banners/${bannerA.id}`, { isActive: true }, A);

    console.log('\nPromociones');
    const promo = await api('POST', '/promotions', { name: name('10% mofongo'), type: 'PERCENT_OFF', value: 10, productIds: [productId], appliesOnline: false, appliesDineIn: true }, A);
    promoId = promo.data?.id ?? '';
    check('promoción de prueba creada', promo.status === 201 && !!promoId, promo.data);
    check('la promoción trae sus datos de carrusel', promo.data?.showInCarousel === true && promo.data?.bannerOverlay === true, promo.data);
    // Lo de prueba se compara entre sí: el restaurante puede tener otras promociones en el carrusel.
    const before = (list: Json[], a: string, b: string) => ids(list).includes(a) && ids(list).includes(b) && ids(list).indexOf(a) < ids(list).indexOf(b);
    await api('PUT', '/carousel/order', { items: [{ kind: 'banner', id: bannerA.id }, { kind: 'promotion', id: promoId }] }, A);
    tablet = await slides('tablet');
    check('orden de Staff: anuncio y luego promoción', before(tablet, bannerA.id, promoId), ids(tablet));
    await api('PUT', '/carousel/order', { items: [{ kind: 'promotion', id: promoId }, { kind: 'banner', id: bannerA.id }] }, A);
    tablet = await slides('tablet');
    check('al cambiar el orden: promoción y luego anuncio', before(tablet, promoId, bannerA.id), ids(tablet));
    const promoSlide = tablet.find((s) => s.id === promoId);
    check('la promoción abre la promoción', promoSlide?.kind === 'promotion' && promoSlide?.link?.type === 'PROMOTION', promoSlide);
    const pImg = await upload(`/carousel/promotions/${promoId}/image`, A);
    check('imagen en la promoción', pImg.status === 200 && /\.webp$/.test(pImg.data?.imageUrl ?? ''), pImg.data);
    check('la imagen llega a la tablet', /\.webp$/.test((await slides('tablet')).find((s) => s.id === promoId)?.imageUrl ?? ''));
    await api('PATCH', `/carousel/promotions/${promoId}`, { showInCarousel: false }, A);
    check('"Mostrar en el carrusel" apagado → no sale', !ids(await slides('tablet')).includes(promoId));
    await api('PATCH', `/carousel/promotions/${promoId}`, { showInCarousel: true }, A);
    check('promoción solo de mesa → no sale en la app', !ids(await slides('app')).includes(promoId));

    const dup = await api('PUT', '/carousel/order', { items: [{ kind: 'banner', id: bannerA.id }, { kind: 'banner', id: bannerA.id }] }, A);
    check('orden con repetidos → 400', dup.status === 400, dup.data);
    const noAuth = await api('GET', '/carousel');
    check('Staff requiere sesión', noAuth.status === 401, noAuth.data);
  } finally {
    for (const id of banners) await api('DELETE', `/carousel/banners/${id}`, undefined, A);
    if (promoId) await api('DELETE', `/carousel/promotions/${promoId}/image`, undefined, A);
    if (promoId) await api('DELETE', `/promotions/${promoId}`, undefined, A);
    if (productId) await api('PATCH', `/menu/products/${productId}`, { isActive: false }, A);
    if (categoryId) await api('PATCH', `/menu/categories/${categoryId}`, { isActive: false }, A);
  }

  console.log(failures === 0 ? '\n✅ Todo correcto\n' : `\n❌ ${failures} comprobación(es) fallaron\n`);
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((error) => {
  console.error('\n✗ Error inesperado:', error);
  process.exit(1);
});
