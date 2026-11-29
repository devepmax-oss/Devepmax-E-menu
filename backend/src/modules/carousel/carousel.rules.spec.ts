import {
  BannerRow,
  LinkTargets,
  MAX_SLIDES,
  PromoRow,
  bannerState,
  buildCarousel,
  channelFor,
  cleanBannerTranslations,
  cleanLink,
  cleanSubtitle,
  cleanTitle,
  orderPlan,
  assertSurfaces,
} from './carousel.rules';

const now = new Date('2026-12-04T15:00:00Z');
const day = 86_400_000;

function banner(over: Partial<BannerRow> = {}): BannerRow {
  return {
    id: 'b1',
    title: 'Nuevo: mofongo de camarón',
    subtitle: 'Ya está en el menú',
    translations: { en: { title: 'New: shrimp mofongo' } },
    imageUrl: 'https://cdn/x.webp',
    overlay: true,
    linkType: 'NONE',
    linkId: null,
    showApp: true,
    showWeb: true,
    showTablet: true,
    startsAt: null,
    endsAt: null,
    isActive: true,
    carouselOrder: 0,
    createdAt: new Date(now.getTime() - day),
    ...over,
  };
}

function promo(over: Partial<PromoRow> = {}): PromoRow {
  return {
    id: 'p1',
    name: 'Combo Clásico',
    description: 'Hamburguesa, papas y refresco',
    translations: { en: { name: 'Classic Combo', description: '' } },
    bannerImageUrl: null,
    bannerOverlay: false,
    carouselOrder: 0,
    priority: 0,
    createdAt: new Date(now.getTime() - 2 * day),
    ...over,
  };
}

const targets: LinkTargets = { products: new Set(['mofongo']), categories: new Set(['mariscos']), promotions: new Set(['p1']) };

describe('estado del anuncio', () => {
  it('pausado, programado, terminado y activo', () => {
    expect(bannerState(banner({ isActive: false }), now)).toBe('INACTIVE');
    expect(bannerState(banner({ startsAt: new Date(now.getTime() + 1000) }), now)).toBe('SCHEDULED');
    expect(bannerState(banner({ endsAt: now }), now)).toBe('EXPIRED');
    expect(bannerState(banner({ startsAt: new Date(now.getTime() - 1000), endsAt: new Date(now.getTime() + 1000) }), now)).toBe('ACTIVE');
  });

  it('la tablet usa las promociones de mesa', () => {
    expect(channelFor('tablet')).toBe('dine_in');
    expect(channelFor('app')).toBe('online');
    expect(channelFor('web')).toBe('online');
  });
});

describe('buildCarousel', () => {
  it('junta anuncios y promociones en el orden de Staff', () => {
    const slides = buildCarousel(
      [banner({ id: 'a', carouselOrder: 2 }), banner({ id: 'b', carouselOrder: 0 })],
      [promo({ id: 'p1', carouselOrder: 1 })],
      'app',
      targets,
      now,
    );
    expect(slides.map((s) => s.id)).toEqual(['b', 'p1', 'a']);
    expect(slides[1]).toMatchObject({ kind: 'promotion', title: 'Combo Clásico', link: { type: 'PROMOTION', id: 'p1' } });
  });

  it('con el mismo orden: más prioridad y luego lo más nuevo primero', () => {
    const slides = buildCarousel(
      [banner({ id: 'viejo', createdAt: new Date(now.getTime() - 5 * day) }), banner({ id: 'nuevo' })],
      [promo({ id: 'importante', priority: 5 })],
      'web',
      targets,
      now,
    );
    expect(slides.map((s) => s.id)).toEqual(['importante', 'nuevo', 'viejo']);
  });

  it('respeta dónde se ve cada anuncio', () => {
    const b = banner({ showTablet: false });
    expect(buildCarousel([b], [], 'tablet', targets, now)).toHaveLength(0);
    expect(buildCarousel([b], [], 'web', targets, now)).toHaveLength(1);
  });

  it('no muestra anuncios fuera de fecha ni pausados', () => {
    const slides = buildCarousel(
      [banner({ id: 'futuro', startsAt: new Date(now.getTime() + day) }), banner({ id: 'pasado', endsAt: new Date(now.getTime() - 1) }), banner({ id: 'pausado', isActive: false })],
      [],
      'app',
      targets,
      now,
    );
    expect(slides).toEqual([]);
  });

  it('oculta el anuncio si lo que abre no está disponible', () => {
    const slides = buildCarousel(
      [
        banner({ id: 'ok', linkType: 'PRODUCT', linkId: 'mofongo' }),
        banner({ id: 'agotado', linkType: 'PRODUCT', linkId: 'chimi' }),
        banner({ id: 'cat', linkType: 'CATEGORY', linkId: 'mariscos' }),
        banner({ id: 'promoVencida', linkType: 'PROMOTION', linkId: 'p9' }),
      ],
      [],
      'app',
      targets,
      now,
    );
    expect(slides.map((s) => s.id)).toEqual(['ok', 'cat']);
    expect(slides[0].link).toEqual({ type: 'PRODUCT', id: 'mofongo' });
  });

  it('sin imagen el texto siempre va visible', () => {
    const [b] = buildCarousel([banner({ imageUrl: null, overlay: false })], [], 'app', targets, now);
    expect(b.overlay).toBe(true);
    const [p] = buildCarousel([], [promo({ bannerImageUrl: 'https://cdn/p.webp', bannerOverlay: false })], 'app', targets, now);
    expect(p).toMatchObject({ imageUrl: 'https://cdn/p.webp', overlay: false });
  });

  it('traducciones con los mismos nombres para anuncios y promociones', () => {
    const slides = buildCarousel([banner()], [promo({ carouselOrder: 1 })], 'app', targets, now);
    expect(slides[0].translations).toEqual({ en: { title: 'New: shrimp mofongo' } });
    expect(slides[1].translations).toEqual({ en: { title: 'Classic Combo' } });
  });

  it(`máximo ${MAX_SLIDES}`, () => {
    const many = Array.from({ length: 12 }, (_, i) => banner({ id: `b${i}`, carouselOrder: i }));
    const slides = buildCarousel(many, [], 'app', targets, now);
    expect(slides).toHaveLength(MAX_SLIDES);
    expect(slides[0].id).toBe('b0');
  });
});

describe('lo que escribe Staff', () => {
  it('título y texto corto', () => {
    expect(cleanTitle('  Domingo:   música en vivo ')).toBe('Domingo: música en vivo');
    expect(() => cleanTitle('   ')).toThrow('Escribe el título');
    expect(() => cleanTitle('x'.repeat(61))).toThrow('máximo de 60');
    expect(cleanSubtitle('  ')).toBeNull();
    expect(() => cleanSubtitle('x'.repeat(91))).toThrow('máximo de 90');
  });

  it('traducciones vacías se quitan', () => {
    expect(cleanBannerTranslations({ en: { title: ' Live music ', subtitle: '' } })).toEqual({ en: { title: 'Live music' } });
    expect(cleanBannerTranslations({ en: { title: '', subtitle: ' ' } })).toBeNull();
    expect(cleanBannerTranslations({ english: { title: 'x' } })).toBeNull();
  });

  it('enlace: sin destino no se puede guardar', () => {
    expect(cleanLink('NONE', 'algo')).toEqual({ linkType: 'NONE', linkId: null });
    expect(cleanLink('PRODUCT', ' mofongo ')).toEqual({ linkType: 'PRODUCT', linkId: 'mofongo' });
    expect(() => cleanLink('CATEGORY', '')).toThrow('la categoría');
  });

  it('al menos una superficie', () => {
    expect(() => assertSurfaces({ showApp: false, showWeb: false, showTablet: false })).toThrow('dónde se ve');
    expect(() => assertSurfaces({ showApp: false, showWeb: false, showTablet: true })).not.toThrow();
  });

  it('orden sin repetidos', () => {
    expect(orderPlan([{ kind: 'banner', id: 'a' }, { kind: 'promotion', id: 'a' }])).toEqual([
      { kind: 'banner', id: 'a', order: 0 },
      { kind: 'promotion', id: 'a', order: 1 },
    ]);
    expect(() => orderPlan([{ kind: 'banner', id: 'a' }, { kind: 'banner', id: 'a' }])).toThrow('repetidos');
  });
});
