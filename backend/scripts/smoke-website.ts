/**
 * Prueba de humo del contenido de la página web: textos (y en inglés), redes, portada, galería,
 * "Lo más pedido", lo que recibe la web y permisos.
 * Uso:  npm run smoke:website   (backend encendido y seed hecho)
 *
 * Al terminar deja los textos, las redes y la galería como estaban. Si no había foto de
 * portada, prueba subir una y la quita; si ya había, no la toca.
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

async function main() {
  console.log(`\nPrueba de la página web → ${BASE}\n`);
  const login = await api('POST', '/auth/login', { email: process.env.SEED_ADMIN_EMAIL, password: process.env.SEED_ADMIN_PASSWORD });
  if (login.status !== 200) {
    console.log('✗ No se pudo iniciar sesión. ¿Está encendido el backend?');
    process.exit(1);
  }
  const A = login.data.accessToken as string;
  const first = await api('GET', '/website', undefined, A);
  if (first.status === 404) {
    console.log('✗ El backend no tiene todavía la página web. Detenlo (Ctrl+C), corre "npx prisma migrate dev" y luego "npm run start:dev".');
    process.exit(1);
  }
  const before = first.data as Json;
  const addedPhotos: string[] = [];
  let heroAdded = false;
  let employeeId = '';
  let productId = '';
  let categoryId = '';

  try {
    console.log('Textos y redes');
    check('responde con portada, historia, galería, redes y dirección', first.status === 200 && Array.isArray(before.gallery) && 'heroTitle' in before && 'address' in before, Object.keys(before ?? {}));
    const saved = await api('PATCH', '/website', {
      heroTitle: `  Picadera   de prueba ${tag} `,
      aboutText: 'Línea uno\nLínea dos',
      translations: { en: { heroTitle: `Test picadera ${tag}` } },
      socialLinks: { instagram: '@gopicadera', facebook: 'www.facebook.com/GoPicadera/' },
    }, A);
    check('guarda el título sin espacios de más', saved.status === 200 && saved.data?.heroTitle === `Picadera de prueba ${tag}`, saved.data);
    check('guarda el título en inglés', saved.data?.translations?.en?.heroTitle === `Test picadera ${tag}`, saved.data?.translations);
    check('arma los enlaces de las redes', saved.data?.socialLinks?.instagram === 'https://instagram.com/gopicadera' && saved.data?.socialLinks?.facebook === 'https://facebook.com/GoPicadera', saved.data?.socialLinks);
    check('un enlace de otro sitio no se acepta', (await api('PATCH', '/website', { socialLinks: { instagram: 'https://evil.example.com' } }, A)).status === 400);
    check('un título muy largo no se acepta', (await api('PATCH', '/website', { heroTitle: 'x'.repeat(91) }, A)).status === 400);
    check('un campo que no existe no se acepta', (await api('PATCH', '/website', { price: 1 }, A)).status === 400);

    console.log('\nPortada y galería');
    if (!before.heroImageUrl) {
      const hero = await upload('/website/hero', A);
      heroAdded = hero.status === 200;
      check('sube la foto de portada', heroAdded && typeof hero.data?.heroImageUrl === 'string', hero.data);
    } else console.log('  · ya hay foto de portada: no se toca');
    const g1 = await upload('/website/gallery', A);
    const g2 = await upload('/website/gallery', A);
    const after = (g2.data?.gallery ?? []) as string[];
    addedPhotos.push(...after.filter((u) => !before.gallery.includes(u)));
    check('agrega dos fotos a la galería', g1.status === 200 && g2.status === 200 && addedPhotos.length === 2, after);
    const reordered = await api('PATCH', '/website', { gallery: [...after].reverse() }, A);
    check('cambia el orden de la galería', reordered.status === 200 && reordered.data?.gallery?.[0] === after[after.length - 1], reordered.data?.gallery);
    check('un orden con fotos que no están no se acepta', (await api('PATCH', '/website', { gallery: ['https://x/y.webp'] }, A)).status === 400);
    const notImage = new FormData();
    notImage.append('file', new Blob([Buffer.from('hola')], { type: 'image/png' }), 'falsa.png');
    const bad = await fetch(`${BASE}/website/gallery`, { method: 'POST', headers: { Authorization: `Bearer ${A}` }, body: notImage });
    check('un archivo que no es imagen no se acepta', bad.status === 400, bad.status);

    console.log('\nLo que ve la web');
    const config = (await api('GET', '/online/config')).data as Json;
    check('la web recibe el título, la galería y las redes', config?.website?.heroTitle === `Picadera de prueba ${tag}` && Array.isArray(config?.website?.gallery) && config?.website?.gallery.length >= 2 && !!config?.website?.socialLinks?.instagram, config?.website);
    check('la web no recibe datos internos de la página', config?.website && !('maxGallery' in config.website) && !('address' in config.website));
    check('la web recibe cómo funciona el club de puntos', typeof config?.loyalty?.enabled === 'boolean' && typeof config?.loyalty?.rewardPoints === 'number', config?.loyalty);
    const popular = await api('GET', '/website/popular');
    check('"Lo más pedido" es público y trae solo el orden', popular.status === 200 && Array.isArray(popular.data?.productIds) && popular.data.productIds.length <= 12, popular.data);

    console.log('\nEtiquetas de los platos (filtros de la web)');
    const cat = await api('POST', '/menu/categories', { name: `Prueba web ${tag}`, visibleDineIn: false }, A);
    categoryId = cat.data?.id;
    const prod = await api('POST', '/menu/products', { categoryId, name: `Bowl prueba ${tag}`, price: 9.5, visibleDineIn: false, tags: ['vegan', 'spicy'] }, A);
    productId = prod.data?.id;
    check('un plato guarda sus etiquetas', prod.status === 201 && JSON.stringify(prod.data?.tags) === JSON.stringify(['vegan', 'spicy']), prod.data);
    check('una etiqueta que no existe no se acepta', (await api('PATCH', `/menu/products/${productId}`, { tags: ['keto'] }, A)).status === 400);
    const online = (await api('GET', '/menu?channel=online')).data;
    const seen = (online?.categories ?? []).flatMap((c: Json) => c.products ?? []).find((p: Json) => p.id === productId);
    check('la web recibe las etiquetas del plato', JSON.stringify(seen?.tags) === JSON.stringify(['vegan', 'spicy']), seen);

    console.log('\nPermisos');
    const mesero = ((await api('GET', '/roles', undefined, A)).data as Json[]).find((x) => x.name === 'Mesero');
    const emp = await api('POST', '/employees', { name: `Prueba web ${tag}`, roleId: mesero?.id }, A);
    employeeId = emp.data?.id;
    await api('PATCH', `/employees/${employeeId}`, { email: `prueba.web.${tag}@example.com`, password: `Pagina-${tag}-clave` }, A);
    const E = (await api('POST', '/auth/login', { email: `prueba.web.${tag}@example.com`, password: `Pagina-${tag}-clave` })).data?.accessToken;
    check('un mesero no edita la página', (await api('PATCH', '/website', { heroTitle: 'Hola' }, E)).status === 403);
    check('sin sesión no se sube nada', (await fetch(`${BASE}/website/gallery`, { method: 'POST' })).status === 401);
  } finally {
    if (productId) await api('PATCH', `/menu/products/${productId}`, { isActive: false }, A);
    if (categoryId) await api('PATCH', `/menu/categories/${categoryId}`, { isActive: false }, A);
    for (const url of addedPhotos) await api('POST', '/website/gallery/remove', { url }, A);
    if (heroAdded) await api('DELETE', '/website/hero', undefined, A);
    await api('PATCH', '/website', {
      heroTitle: before.heroTitle ?? '',
      heroSubtitle: before.heroSubtitle ?? '',
      aboutTitle: before.aboutTitle ?? '',
      aboutText: before.aboutText ?? '',
      aboutQuote: before.aboutQuote ?? '',
      aboutQuoteAuthor: before.aboutQuoteAuthor ?? '',
      translations: before.translations ?? {},
      socialLinks: before.socialLinks ?? {},
    }, A);
    if (employeeId) await api('PATCH', `/employees/${employeeId}`, { isActive: false, terminationReason: 'Empleado de prueba' }, A);
  }
  const end = (await api('GET', '/website', undefined, A)).data as Json;
  check('todo queda como estaba', JSON.stringify(end.gallery) === JSON.stringify(before.gallery) && end.heroTitle === before.heroTitle, { antes: before.gallery, despues: end.gallery });

  console.log(failures ? `\n❌ ${failures} fallas\n` : '\n✅ Todo correcto\n');
  process.exit(failures ? 1 : 0);
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
