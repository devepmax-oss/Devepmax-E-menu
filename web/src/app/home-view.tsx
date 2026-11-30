'use client';

import { ArrowRight, Bike, ChevronLeft, ChevronRight, Clock, Gift, Lock, MapPin, Phone, Plus, Receipt, ShoppingBag, Store } from 'lucide-react';
import dynamic from 'next/dynamic';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { AccountButton } from '@/components/account-button';
import { LanguageSwitch, useLang, useT } from '@/components/i18n';
import { BrandMark, Notice } from '@/components/ui';
import { useAccount } from '@/lib/account';
import { cart, cartCount, cartSubtotal, saveCustomer, useCart, useCustomer, useLastOrder } from '@/lib/cart';
import { money, toNumber } from '@/lib/format';
import { hoursLabel, weekSchedule } from '@/lib/hours';
import { pick } from '@/lib/i18n';
import { promoBadge, promotionsByProduct } from '@/lib/promos';
import type { CarouselSlide, FulfillmentType, MenuProduct, OnlineConfig, PublicMenu, PublicPromotion, WebsiteContent } from '@/lib/types';
import { hasModule } from '@/lib/types';
import { modeInfo, orderingState } from './menu-view';
import { ProductSheet } from './product-sheet';

const PlaceMap = dynamic(() => import('@/components/place-map').then((m) => m.PlaceMap), { ssr: false });

const DAY_INDEX: Record<string, number> = { Sun: 0, Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6 };

/** Foto con texto encima: degradado oscuro de abajo hacia arriba para que se lea. */
function Shade({ strong = false }: { strong?: boolean }) {
  return <div aria-hidden className={`absolute inset-0 bg-gradient-to-t from-black/90 ${strong ? 'via-black/35' : 'via-black/10'} to-transparent`} />;
}

function Photo({ src, className = '' }: { src: string | null | undefined; className?: string }) {
  if (!src) return <div aria-hidden className={`absolute inset-0 bg-surface-3 ${className}`} />;
  // eslint-disable-next-line @next/next/no-img-element
  return <img src={src} alt="" loading="lazy" className={`absolute inset-0 size-full object-cover transition-transform duration-500 group-hover:scale-105 ${className}`} />;
}

function Eyebrow({ children }: { children: React.ReactNode }) {
  return <span className="text-[12.5px] font-extrabold tracking-[0.12em] text-accent-text uppercase">{children}</span>;
}

/**
 * Inicio del restaurante: portada con la caja para pedir, promociones, lo más pedido, el menú
 * por categorías, el club de puntos, cómo funciona, la historia, la galería y cómo llegar.
 * Todo sale de la configuración real (Staff → Página web y Ajustes).
 */
export function HomeView({
  config,
  website,
  menu,
  promotions,
  popularIds,
  slides,
}: {
  config: OnlineConfig;
  website: WebsiteContent | null;
  menu: PublicMenu;
  promotions: PublicPromotion[];
  popularIds: string[];
  /** null: el servidor todavía no tiene carrusel (se muestran las promociones como antes). */
  slides: CarouselSlide[] | null;
}) {
  const lang = useLang();
  const t = useT();
  const router = useRouter();
  const state = useCart();
  const customer = useCustomer();
  const lastOrder = useLastOrder();
  const { token } = useAccount();
  const { modes, canOrder, reason } = orderingState(config, lang);
  const mode: FulfillmentType = modes.includes(state.mode) ? state.mode : (modes[0] ?? 'PICKUP');
  const currency = config.currency;
  const [open, setOpen] = useState<MenuProduct | null>(null);
  const [bump, setBump] = useState(0);
  const [scrolled, setScrolled] = useState(false);
  const [now] = useState(() => Date.now());
  const promoRow = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > 40);
    onScroll();
    window.addEventListener('scroll', onScroll, { passive: true });
    return () => window.removeEventListener('scroll', onScroll);
  }, []);

  const products = useMemo(() => menu.categories.flatMap((c) => c.products.map((p) => ({ ...p, categoryId: c.id }))), [menu.categories]);
  const byId = useMemo(() => new Map(products.map((p) => [p.id, p])), [products]);
  const promosByProduct = useMemo(() => promotionsByProduct(menu.categories, promotions), [menu.categories, promotions]);
  const count = cartCount(state);
  const close = useCallback(() => setOpen(null), []);
  const added = useCallback(() => setBump((b) => b + 1), []);

  // Lo más pedido (ventas reales); sin ventas todavía, los primeros platos con foto.
  const ranked = popularIds.map((id) => byId.get(id)).filter((p): p is (typeof products)[number] => !!p);
  const popular = (ranked.length ? ranked : [...products.filter((p) => p.imageUrl), ...products.filter((p) => !p.imageUrl)]).slice(0, 4);
  const popularIsReal = ranked.length > 0;

  const heroImage = website?.heroImageUrl ?? popular.find((p) => p.imageUrl)?.imageUrl ?? null;
  const title = website?.heroTitle || pick(lang, `Pide en línea a ${config.name}`, `Order online from ${config.name}`);
  const subtitle =
    website?.heroSubtitle ||
    pick(lang, 'Hecho al momento. Pide para recoger o te lo llevamos a la puerta.', 'Made to order. Pick it up or we bring it to your door.');

  // Promociones y anuncios del carrusel (Staff → Promociones → Carrusel), en ese orden.
  const promoAction = (p: PublicPromotion | undefined): (() => void) => {
    if (!p) return () => router.push('/menu');
    const targets = menu.categories.flatMap((c) => c.products.filter((x) => p.productIds.includes(x.id) || p.categoryIds.includes(c.id)));
    if (targets.length === 1) return () => setOpen(targets[0]);
    const category = p.categoryIds.find((id) => menu.categories.some((c) => c.id === id));
    return () => router.push(category ? `/menu#cat-${category}` : '/menu');
  };
  const promoImage = (p: PublicPromotion | undefined) =>
    p ? (menu.categories.flatMap((c) => c.products.filter((x) => p.productIds.includes(x.id) || p.categoryIds.includes(c.id))).find((x) => x.imageUrl)?.imageUrl ?? null) : null;
  const promoLabel = (p: PublicPromotion | undefined) => {
    if (!p) return pick(lang, 'Promoción', 'Deal');
    const endsToday = p.endsAt && new Date(p.endsAt).getTime() - now < 24 * 3600_000;
    return endsToday ? pick(lang, 'Solo hoy', 'Today only') : promoBadge(p, currency);
  };
  type PromoCard = { key: string; title: string; subtitle: string | null; image: string | null; badge: string; showText: boolean; onClick: (() => void) | null };
  const promoCards: PromoCard[] = slides
    ? slides.map((s) => {
        const promo = promotions.find((p) => p.id === (s.kind === 'promotion' ? s.id : s.link?.type === 'PROMOTION' ? s.link.id : ''));
        let onClick: (() => void) | null = null;
        if (s.kind === 'promotion' || s.link?.type === 'PROMOTION') onClick = promoAction(promo);
        else if (s.link?.type === 'PRODUCT') {
          const product = byId.get(s.link.id);
          onClick = product ? () => setOpen(product) : null;
        } else if (s.link?.type === 'CATEGORY') {
          const id = s.link.id;
          onClick = () => router.push(`/menu#cat-${id}`);
        }
        return {
          key: `${s.kind}-${s.id}`,
          title: s.title,
          subtitle: s.subtitle,
          image: s.imageUrl ?? (s.kind === 'promotion' ? promoImage(promo) : null),
          badge: s.kind === 'promotion' ? promoLabel(promo) : pick(lang, 'Novedad', 'New'),
          showText: !s.imageUrl || s.overlay,
          onClick,
        };
      })
    : promotions.map((p) => ({ key: p.id, title: p.name, subtitle: p.description, image: promoImage(p), badge: promoLabel(p), showText: true, onClick: promoAction(p) }));
  const hasNews = !!slides?.some((s) => s.kind === 'banner');

  const categories = menu.categories
    .filter((c) => c.products.length)
    .map((c) => ({ id: c.id, name: c.name, count: c.products.length, image: c.imageUrl ?? c.products.find((p) => p.imageUrl)?.imageUrl ?? null }));

  const gallery = website?.gallery ?? [];
  const social = Object.entries(website?.socialLinks ?? config.socialLinks ?? {}).filter(([, url]) => typeof url === 'string' && url.startsWith('https://'));
  const instagram = social.find(([k]) => k === 'instagram')?.[1];
  const hasStory = !!(website?.aboutTitle || website?.aboutText);

  const { address } = config;
  const addressText = [address.line, address.city, [address.state, address.zipCode].filter(Boolean).join(' ')].filter(Boolean).join(', ');
  const lat = address.lat == null ? NaN : Number(address.lat);
  const lng = address.lng == null ? NaN : Number(address.lng);
  const hasPoint = Number.isFinite(lat) && Number.isFinite(lng);
  const directions = hasPoint
    ? `https://www.google.com/maps/dir/?api=1&destination=${lat},${lng}`
    : addressText
      ? `https://www.google.com/maps/dir/?api=1&destination=${encodeURIComponent(`${config.name} ${addressText}`)}`
      : null;
  const schedule = weekSchedule(config.openingHours, lang);
  const today = DAY_INDEX[new Intl.DateTimeFormat('en-US', { weekday: 'short', timeZone: config.timezone }).format(new Date(now))] ?? -1;
  const status = hoursLabel(config.openingHours, config.timezone, config.isOpenNow, new Date(now), lang);
  const loyalty = config.loyalty?.enabled ? config.loyalty : null;
  const recentOrder = lastOrder && now - new Date(lastOrder.placedAt).getTime() < 12 * 3600_000 ? lastOrder : null;
  const fee = toNumber(config.delivery.fee);
  const min = toNumber(config.delivery.minOrder);

  const quickAdd = (p: MenuProduct) => {
    if (p.modifierGroups.length > 0) return setOpen(p);
    cart.add({ productId: p.id, name: p.name, imageUrl: p.imageUrl, unitPrice: toNumber(p.price), quantity: 1, optionIds: [], optionLabels: [], notes: '' });
    added();
  };

  // Carrusel: avanza una tarjeta y al final vuelve al principio (también con las flechas).
  const stepPromos = useCallback((dir: 1 | -1) => {
    const row = promoRow.current;
    if (!row) return;
    const card = row.firstElementChild as HTMLElement | null;
    const step = card ? card.getBoundingClientRect().width + 16 : row.clientWidth * 0.9;
    const atEnd = row.scrollLeft + row.clientWidth >= row.scrollWidth - 8;
    const atStart = row.scrollLeft <= 8;
    if (dir === 1 && atEnd) row.scrollTo({ left: 0, behavior: 'smooth' });
    else if (dir === -1 && atStart) row.scrollTo({ left: row.scrollWidth, behavior: 'smooth' });
    else row.scrollBy({ left: dir * step, behavior: 'smooth' });
  }, []);
  const [promosPaused, setPromosPaused] = useState(false);
  const [promosTick, setPromosTick] = useState(0);
  const scrollPromos = (dir: 1 | -1) => {
    stepPromos(dir);
    setPromosTick((n) => n + 1); // vuelve a contar 5 s desde que el cliente tocó la flecha
  };
  const promoCount = promoCards.length;
  // Pasa solo cada 5 s; se detiene con el mouse encima, con el dedo, con el teclado dentro,
  // con la pestaña oculta o si el cliente pidió menos movimiento.
  useEffect(() => {
    if (promoCount < 2 || promosPaused) return;
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const id = window.setInterval(() => {
      if (!document.hidden) stepPromos(1);
    }, 5000);
    return () => window.clearInterval(id);
  }, [promoCount, promosPaused, promosTick, stepPromos]);

  return (
    <div className="min-h-dvh">
      {/* Barra superior: transparente sobre la portada, sólida al bajar */}
      <header className={`fixed inset-x-0 top-0 z-40 transition-colors duration-300 ${scrolled ? 'border-b border-line bg-bg/95 backdrop-blur' : 'bg-transparent'}`}>
        <div className="mx-auto flex max-w-[1240px] items-center gap-4 px-4 py-3 sm:px-7">
          <Link href="/" aria-label={config.name} className="shrink-0 no-underline">
            <BrandMark name={config.name} logoUrl={config.logoUrl} size={42} />
          </Link>
          <nav aria-label={t('Secciones', 'Sections')} className="hidden flex-1 items-center gap-6 text-[15px] font-semibold md:flex">
            <Link href="/menu" className="text-ink no-underline hover:text-brand-text">{t('Menú', 'Menu')}</Link>
            {promoCards.length ? <a href="#promos" className="text-soft no-underline hover:text-ink">{t('Promociones', 'Deals')}</a> : null}
            {loyalty ? <a href="#club" className="text-soft no-underline hover:text-ink">{t('Club de puntos', 'Rewards')}</a> : null}
            {addressText ? <a href="#ubicacion" className="text-soft no-underline hover:text-ink">{t('Ubicación', 'Location')}</a> : null}
          </nav>
          <div className="ml-auto flex items-center gap-2">
            {recentOrder ? (
              <Link href={`/pedido/${recentOrder.code}`} className="press hidden h-11 items-center gap-2 rounded-full border border-line-strong bg-surface px-4 text-sm font-bold text-ink no-underline sm:flex">
                <Receipt aria-hidden className="size-4 text-accent-text" /> #{recentOrder.number}
              </Link>
            ) : null}
            <LanguageSwitch offered={config.locales} />
            {hasModule(config, 'customers') ? <AccountButton /> : null}
            {count > 0 ? (
              <Link key={bump} href="/pedido" className={`press flex h-11 items-center gap-2 rounded-full bg-brand px-4 text-sm font-extrabold text-on-brand no-underline ${bump ? 'bump' : ''}`}>
                <ShoppingBag aria-hidden className="size-4" /> {count}
              </Link>
            ) : (
              <Link href="/menu" className="press hidden h-11 items-center rounded-full bg-brand px-5 text-sm font-extrabold text-on-brand no-underline sm:flex">
                {t('Ordenar ahora', 'Order now')}
              </Link>
            )}
          </div>
        </div>
      </header>

      <main>
        {/* PORTADA */}
        <section aria-labelledby="home-title" className="relative flex min-h-[640px] items-center overflow-hidden pt-24 pb-14 sm:min-h-[720px]">
          {heroImage ? (
            // eslint-disable-next-line @next/next/no-img-element
            <img src={heroImage} alt="" className="absolute inset-0 size-full object-cover" />
          ) : (
            <div aria-hidden className="absolute inset-0 bg-surface" />
          )}
          <div aria-hidden className="absolute inset-0 hidden md:block" style={{ background: 'linear-gradient(90deg, color-mix(in srgb, var(--bg) 96%, transparent) 0%, color-mix(in srgb, var(--bg) 82%, transparent) 40%, color-mix(in srgb, var(--bg) 12%, transparent) 74%)' }} />
          <div aria-hidden className="absolute inset-0 md:hidden" style={{ background: 'linear-gradient(180deg, color-mix(in srgb, var(--bg) 70%, transparent) 0%, color-mix(in srgb, var(--bg) 88%, transparent) 45%, var(--bg) 100%)' }} />
          <div aria-hidden className="absolute inset-x-0 bottom-0 h-40" style={{ background: 'linear-gradient(0deg, var(--bg), transparent)' }} />

          <div className="relative mx-auto flex w-full max-w-[1240px] flex-col gap-6 px-4 sm:px-7">
            <span className={`flex items-center gap-2 self-start rounded-full px-3.5 py-1.5 text-sm font-bold ${config.isOpenNow ? 'bg-success/15 text-success' : 'bg-danger/15 text-danger'}`}>
              <span aria-hidden className="size-2 rounded-full bg-current" />
              {status}
            </span>
            <h1 id="home-title" className="m-0 max-w-[760px] text-[44px] leading-[0.98] font-extrabold tracking-[-0.035em] sm:text-[64px] lg:text-[80px]">
              {title}
            </h1>
            <p className="m-0 max-w-[560px] text-lg leading-relaxed text-soft sm:text-[19px]">{subtitle}</p>

            <div className="flex max-w-[620px] flex-col gap-3 rounded-[26px] border border-line-strong bg-surface/95 p-3.5 shadow-float backdrop-blur">
              {modes.length > 1 ? (
                <div role="radiogroup" aria-label={t('Cómo quieres tu pedido', 'How do you want your order')} className="grid grid-cols-2 gap-1 rounded-full bg-surface-2 p-1">
                  {modes.map((m) => {
                    const on = m === mode;
                    return (
                      <button
                        key={m}
                        type="button"
                        role="radio"
                        aria-checked={on}
                        onClick={() => cart.setMode(m)}
                        className={`press flex h-11 cursor-pointer items-center justify-center gap-2 rounded-full border-0 text-[15px] ${on ? 'bg-ink font-extrabold text-bg' : 'bg-transparent font-semibold text-soft hover:text-ink'}`}
                      >
                        {m === 'PICKUP' ? <Store aria-hidden className="size-4" /> : <Bike aria-hidden className="size-4" />}
                        {m === 'PICKUP' ? 'Pickup' : 'Delivery'}
                      </button>
                    );
                  })}
                </div>
              ) : null}
              {mode === 'DELIVERY' ? (
                <div className="flex flex-wrap gap-2.5">
                  <label className="flex h-14 min-w-0 flex-[1_1_260px] items-center gap-2.5 rounded-[18px] border border-line-strong bg-bg px-4">
                    <MapPin aria-hidden className="size-5 shrink-0 text-accent-text" />
                    <span className="sr-only">{t('Dirección de entrega', 'Delivery address')}</span>
                    <input
                      value={customer.street}
                      onChange={(e) => saveCustomer({ ...customer, street: e.target.value })}
                      placeholder={t('Escribe tu dirección', 'Enter your address')}
                      autoComplete="street-address"
                      className="min-w-0 flex-1 border-0 bg-transparent text-base text-ink outline-none placeholder:text-muted"
                    />
                  </label>
                  <Link href="/menu" className="press flex h-14 items-center gap-2 rounded-[18px] bg-brand px-6 text-base font-extrabold text-on-brand no-underline">
                    {t('Ver el menú', 'See the menu')} <ArrowRight aria-hidden className="size-4" />
                  </Link>
                </div>
              ) : (
                <div className="flex flex-wrap items-center gap-2.5">
                  <div className="flex min-w-0 flex-[1_1_260px] flex-col gap-0.5 px-1.5">
                    <span className="font-bold">{address.line || config.name}</span>
                    <span className="text-[13.5px] text-muted">{t('Lo recoges en el mostrador, sin filas', 'Pick it up at the counter, no lines')}</span>
                  </div>
                  <Link href="/menu" className="press flex h-14 items-center gap-2 rounded-[18px] bg-brand px-6 text-base font-extrabold text-on-brand no-underline">
                    {t('Ver el menú', 'See the menu')} <ArrowRight aria-hidden className="size-4" />
                  </Link>
                </div>
              )}
              <div className="flex flex-wrap justify-between gap-2 px-1.5 text-[13.5px] text-muted">
                <span className="flex items-center gap-1.5">
                  <Clock aria-hidden className="size-3.5" /> {modeInfo(config, mode, lang)}
                  {mode === 'DELIVERY' && min > 0 ? ` · ${t('mínimo', 'minimum')} ${money(min, currency)}` : ''}
                </span>
                {config.scheduling?.enabled ? (
                  <Link href="/menu" className="font-bold no-underline">{t('Programar para más tarde →', 'Schedule for later →')}</Link>
                ) : null}
              </div>
            </div>
            {reason ? <div className="max-w-[620px]"><Notice tone="accent">{reason}</Notice></div> : null}

            <ul className="m-0 flex list-none flex-wrap gap-x-7 gap-y-2 p-0 text-[14.5px] text-soft">
              {config.payments.card ? (
                <li className="flex items-center gap-2"><Lock aria-hidden className="size-4 text-accent-text" />{t('Pago seguro · Apple Pay y Google Pay', 'Secure checkout · Apple Pay & Google Pay')}</li>
              ) : null}
              <li className="flex items-center gap-2"><MapPin aria-hidden className="size-4 text-accent-text" />{t('Sigue tu pedido en vivo', 'Track your order live')}</li>
              {loyalty ? <li className="flex items-center gap-2"><Gift aria-hidden className="size-4 text-accent-text" />{t('Gana puntos en cada pedido', 'Earn points on every order')}</li> : null}
              {mode === 'DELIVERY' && fee === 0 ? <li className="flex items-center gap-2"><Bike aria-hidden className="size-4 text-accent-text" />{t('Envío gratis', 'Free delivery')}</li> : null}
            </ul>
          </div>
        </section>

        {/* PROMOCIONES */}
        {promoCards.length ? (
          <section id="promos" aria-labelledby="h-promos" className="mx-auto flex max-w-[1240px] scroll-mt-20 flex-col gap-5 px-4 pt-10 sm:px-7">
            <div className="flex flex-wrap items-end gap-4">
              <div className="flex-1">
                <Eyebrow>{hasNews ? t('Promociones y novedades', 'Deals & news') : t('Promociones', 'Deals')}</Eyebrow>
                <h2 id="h-promos" className="m-0 mt-1.5 text-[32px] font-extrabold sm:text-[40px]">{t('Para pedir con antojo', 'Treat yourself')}</h2>
              </div>
              {promoCards.length > 1 ? (
                <div className="flex gap-2">
                  <button type="button" onClick={() => scrollPromos(-1)} aria-label={t('Promoción anterior', 'Previous deal')} className="press flex size-12 cursor-pointer items-center justify-center rounded-full border border-line-strong bg-surface text-ink"><ChevronLeft aria-hidden className="size-5" /></button>
                  <button type="button" onClick={() => scrollPromos(1)} aria-label={t('Siguiente promoción', 'Next deal')} className="press flex size-12 cursor-pointer items-center justify-center rounded-full border border-line-strong bg-surface text-ink"><ChevronRight aria-hidden className="size-5" /></button>
                </div>
              ) : null}
            </div>
            <div
              ref={promoRow}
              onMouseEnter={() => setPromosPaused(true)}
              onMouseLeave={() => setPromosPaused(false)}
              onTouchStart={() => setPromosPaused(true)}
              onTouchEnd={() => setPromosPaused(false)}
              // Solo con el teclado: un clic deja el foco en la tarjeta y no debe parar el carrusel.
              onFocus={(e) => (e.target as HTMLElement).matches(':focus-visible') && setPromosPaused(true)}
              onBlur={() => setPromosPaused(false)}
              className="no-scrollbar -mx-4 flex snap-x snap-mandatory gap-4 overflow-x-auto scroll-smooth px-4 sm:-mx-7 sm:px-7"
            >
              {promoCards.map((card) => {
                const body = (
                  <>
                    <Photo src={card.image} />
                    {card.showText ? (
                      <>
                        <Shade strong />
                        <div className="absolute inset-x-5 bottom-5 flex flex-col items-start gap-2">
                          <span className="rounded-full bg-accent px-3 py-1 text-[13px] font-extrabold text-on-accent">{card.badge}</span>
                          <span className="font-heading text-[26px] leading-[1.05] font-extrabold">{card.title}</span>
                          {card.subtitle ? <span className="line-clamp-2 text-sm text-white/85">{card.subtitle}</span> : null}
                        </div>
                      </>
                    ) : null}
                  </>
                );
                const className =
                  'group relative h-[240px] w-[86%] shrink-0 snap-start overflow-hidden rounded-[28px] border border-line p-0 text-left text-white sm:h-[260px] sm:w-[calc(50%-8px)] lg:w-[calc(33.333%-11px)]';
                return card.onClick ? (
                  <button key={card.key} type="button" onClick={card.onClick} aria-label={card.showText ? undefined : card.title} className={`press cursor-pointer ${className}`}>
                    {body}
                  </button>
                ) : (
                  <div key={card.key} role={card.showText ? undefined : 'img'} aria-label={card.showText ? undefined : card.title} className={className}>
                    {body}
                  </div>
                );
              })}
            </div>
          </section>
        ) : null}

        {/* LO MÁS PEDIDO */}
        {popular.length ? (
          <section aria-labelledby="h-pop" className="mx-auto flex max-w-[1240px] flex-col gap-5 px-4 pt-14 sm:px-7">
            <div className="flex flex-wrap items-end justify-between gap-4">
              <div>
                <Eyebrow>{popularIsReal ? t('Los favoritos', 'Fan favorites') : t('Para empezar', 'To get started')}</Eyebrow>
                <h2 id="h-pop" className="m-0 mt-1.5 text-[32px] font-extrabold sm:text-[40px]">
                  {popularIsReal ? t('Lo más pedido esta semana', 'Most ordered this week') : t('Recomendados de la casa', 'House favorites')}
                </h2>
              </div>
              <Link href="/menu" className="press flex h-11 items-center rounded-full border border-line-strong px-5 font-bold text-ink no-underline">{t('Ver todo el menú', 'See the full menu')}</Link>
            </div>
            <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
              {popular.map((p, i) => {
                const soldOut = !p.isAvailable;
                const badge = (promosByProduct.get(p.id) ?? [])[0];
                return (
                  <article key={p.id} className="group flex flex-col overflow-hidden rounded-[26px] border border-line bg-surface transition-[transform,border-color] duration-300 hover:-translate-y-1 hover:border-line-strong">
                    <button type="button" onClick={() => setOpen(p)} className="relative h-[200px] cursor-pointer overflow-hidden border-0 bg-surface-3 p-0" aria-label={p.name}>
                      <Photo src={p.imageUrl} className={soldOut ? 'grayscale' : ''} />
                      {popularIsReal ? (
                        <span className="absolute top-3 left-3 flex size-10 items-center justify-center rounded-xl bg-bg font-heading text-xl font-extrabold text-accent-text">{i + 1}</span>
                      ) : null}
                      {badge && !soldOut ? <span className="absolute top-3 right-3 rounded-full bg-accent px-2.5 py-1 text-xs font-extrabold text-on-accent">{promoBadge(badge, currency)}</span> : null}
                    </button>
                    <div className="flex flex-1 flex-col gap-1.5 p-4 pt-3.5">
                      <h3 className="m-0 font-body text-lg font-bold tracking-normal">{p.name}</h3>
                      {p.description ? <p className="m-0 line-clamp-2 text-sm leading-snug text-muted">{p.description}</p> : null}
                      <div className="mt-auto flex items-center justify-between gap-2 pt-2.5">
                        <span className="font-heading text-[22px] font-extrabold">{soldOut ? <span className="text-sm font-semibold text-muted">{t('Agotado', 'Sold out')}</span> : money(p.price, currency)}</span>
                        {!soldOut ? (
                          <button
                            type="button"
                            disabled={!canOrder}
                            onClick={() => quickAdd(p)}
                            aria-label={t(`Agregar ${p.name}`, `Add ${p.name}`)}
                            className="press flex h-11 cursor-pointer items-center gap-1.5 rounded-full border-0 bg-brand px-4 font-extrabold text-on-brand"
                          >
                            <Plus aria-hidden className="size-4" strokeWidth={2.8} /> {t('Agregar', 'Add')}
                          </button>
                        ) : null}
                      </div>
                    </div>
                  </article>
                );
              })}
            </div>
          </section>
        ) : null}

        {/* CATEGORÍAS */}
        {categories.length ? (
          <section aria-labelledby="h-cat" className="mx-auto flex max-w-[1240px] flex-col gap-5 px-4 pt-14 sm:px-7">
            <h2 id="h-cat" className="m-0 text-[32px] font-extrabold sm:text-[40px]">{t('Explora el menú', 'Explore the menu')}</h2>
            <div className="grid auto-rows-[150px] grid-cols-2 gap-3.5 sm:auto-rows-[190px] md:grid-cols-4">
              {categories.slice(0, 5).map((c, i) => (
                <Link
                  key={c.id}
                  href={`/menu#cat-${c.id}`}
                  className={`group relative overflow-hidden text-white no-underline ${i === 0 ? 'col-span-2 row-span-2 rounded-[28px]' : 'rounded-[24px]'}`}
                >
                  <Photo src={c.image} />
                  <Shade />
                  <div className={`absolute ${i === 0 ? 'bottom-5 left-6' : 'bottom-4 left-4'}`}>
                    <span className={`block font-heading font-extrabold ${i === 0 ? 'text-[34px]' : 'text-[21px]'}`}>{c.name}</span>
                    <span className="text-sm text-white/85">{t(`${c.count} platos`, `${c.count} items`)}{i === 0 ? ' →' : ''}</span>
                  </div>
                </Link>
              ))}
            </div>
            {categories.length > 5 ? (
              <div className="flex flex-wrap gap-2">
                {categories.slice(5).map((c) => (
                  <Link key={c.id} href={`/menu#cat-${c.id}`} className="press rounded-full border border-line-strong px-4 py-2 text-sm font-bold text-ink no-underline">{c.name}</Link>
                ))}
              </div>
            ) : null}
          </section>
        ) : null}

        {/* CLUB DE PUNTOS */}
        {loyalty ? (
          <section id="club" aria-labelledby="h-club" className="mx-auto max-w-[1240px] scroll-mt-20 px-4 pt-16 sm:px-7">
            <div className="grid items-center gap-9 rounded-[36px] bg-brand p-7 text-on-brand sm:p-11 lg:grid-cols-2">
              <div className="flex flex-col gap-4">
                <span className="text-[12.5px] font-extrabold tracking-[0.12em] uppercase">{t(`Club ${config.name} · gratis`, `${config.name} Rewards · free`)}</span>
                <h2 id="h-club" className="m-0 text-[36px] leading-none font-extrabold sm:text-[46px]">{t('Cada dólar suma.', 'Every dollar counts.')}</h2>
                <p className="m-0 max-w-[500px] text-[17px] leading-relaxed">
                  {t(
                    `Gana ${loyalty.pointsPerDollar} ${loyalty.pointsPerDollar === 1 ? 'punto' : 'puntos'} por cada dólar en la web, en la caja o en la mesa. Al juntar ${loyalty.rewardPoints} puntos te regalamos ${money(loyalty.rewardAmount, currency)} para tu próximo pedido.`,
                    `Earn ${loyalty.pointsPerDollar} ${loyalty.pointsPerDollar === 1 ? 'point' : 'points'} for every dollar online, at the counter or at your table. Reach ${loyalty.rewardPoints} points and get ${money(loyalty.rewardAmount, currency)} off your next order.`,
                  )}
                  {loyalty.birthday ? ` ${t('Y en tu cumpleaños, un regalo.', 'Plus a birthday gift.')}` : ''}
                </p>
                <div className="flex flex-wrap gap-2.5">
                  <Link href="/mi-cuenta" className="press flex h-[52px] items-center rounded-full bg-[var(--on-brand)] px-6 font-extrabold text-brand no-underline">
                    {token ? t('Ver mis puntos', 'See my points') : t('Únete con tu teléfono', 'Join with your phone')}
                  </Link>
                </div>
              </div>
              <div className="flex flex-col gap-4 rounded-[28px] bg-surface p-6 text-ink shadow-float">
                <div className="flex items-center justify-between"><span className="font-bold">{t('Así se ve tu progreso', 'Your progress looks like this')}</span><span className="text-[13px] text-muted">{t('Ejemplo', 'Example')}</span></div>
                <div className="flex items-baseline gap-2">
                  <span className="font-heading text-[56px] leading-none font-extrabold text-accent-text">{Math.round(loyalty.rewardPoints * 0.72)}</span>
                  <span className="text-muted">{t(`de ${loyalty.rewardPoints}`, `of ${loyalty.rewardPoints}`)}</span>
                </div>
                <div className="h-3 overflow-hidden rounded-full bg-surface-3"><div className="h-full w-[72%] rounded-full bg-accent" /></div>
                <span className="text-sm text-soft">{t(`Al llegar a ${loyalty.rewardPoints} puntos recibes un cupón de ${money(loyalty.rewardAmount, currency)}.`, `At ${loyalty.rewardPoints} points you get a ${money(loyalty.rewardAmount, currency)} coupon.`)}</span>
                {loyalty.birthday ? (
                  <div className="flex items-center gap-3 rounded-[18px] bg-surface-2 p-3">
                    <span className="flex size-10 items-center justify-center rounded-xl bg-surface-3"><Gift aria-hidden className="size-5 text-accent-text" /></span>
                    <span className="flex-1 text-sm"><b>{t('Regalo de cumpleaños', 'Birthday gift')}</b><br /><span className="text-muted">{t('Llega el mes de tu cumpleaños', 'Arrives in your birthday month')}</span></span>
                  </div>
                ) : null}
              </div>
            </div>
          </section>
        ) : null}

        {/* CÓMO FUNCIONA */}
        <section aria-labelledby="h-how" className="mx-auto flex max-w-[1240px] flex-col gap-5 px-4 pt-16 sm:px-7">
          <h2 id="h-how" className="m-0 text-[32px] font-extrabold sm:text-[40px]">{t('Así de fácil', 'This easy')}</h2>
          <ol className="m-0 grid list-none gap-4 p-0 md:grid-cols-3">
            {[
              [t('Elige tus platos', 'Pick your dishes'), t('Agrega opciones y notas para la cocina.', 'Add options and notes for the kitchen.')],
              [
                t('Paga en segundos', 'Pay in seconds'),
                config.payments.card
                  ? t('Tarjeta, Apple Pay o Google Pay', 'Card, Apple Pay or Google Pay') + (config.channels.pickup && config.payments.payAtPickup ? t('; o pagas al recoger.', '; or pay at pickup.') : '.')
                  : t('Pagas al recoger tu pedido.', 'Pay when you pick it up.'),
              ],
              [
                t('Síguelo en vivo', 'Track it live'),
                config.channels.delivery
                  ? t('Ves cuando entra a cocina, cuando sale y al repartidor en el mapa.', 'See when it hits the kitchen, when it leaves and your driver on the map.')
                  : t('Ves cuando entra a cocina y cuando está listo.', 'See when it hits the kitchen and when it is ready.'),
              ],
            ].map(([head, body], i) => (
              <li key={head} className="flex flex-col gap-2.5 rounded-[26px] border border-line bg-surface p-6">
                <span className="font-heading text-[44px] leading-none font-extrabold text-brand-text">{i + 1}</span>
                <span className="font-heading text-[21px] font-extrabold">{head}</span>
                <span className="leading-relaxed text-muted">{body}</span>
              </li>
            ))}
          </ol>
        </section>

        {/* HISTORIA */}
        {hasStory ? (
          <section id="nosotros" aria-labelledby="h-about" className={`mx-auto grid max-w-[1240px] items-center gap-12 px-4 pt-20 sm:px-7 ${gallery.length ? 'lg:grid-cols-2' : ''}`}>
            {gallery.length ? (
              <div className="grid auto-rows-[170px] grid-cols-2 gap-3.5 sm:auto-rows-[220px]">
                <div className="relative row-span-2 overflow-hidden rounded-[28px]"><Photo src={gallery[0]} /></div>
                <div className="relative overflow-hidden rounded-[24px]"><Photo src={gallery[1] ?? gallery[0]} /></div>
                <div className="relative overflow-hidden rounded-[24px]"><Photo src={gallery[2] ?? gallery[1] ?? gallery[0]} /></div>
              </div>
            ) : null}
            <div className="flex flex-col gap-4">
              <Eyebrow>{t('Nuestra historia', 'Our story')}</Eyebrow>
              {website?.aboutTitle ? <h2 id="h-about" className="m-0 text-[36px] leading-[1.02] font-extrabold sm:text-[46px]">{website.aboutTitle}</h2> : <h2 id="h-about" className="sr-only">{t('Nuestra historia', 'Our story')}</h2>}
              {website?.aboutText ? <p className="m-0 text-[17px] leading-[1.65] whitespace-pre-line text-soft">{website.aboutText}</p> : null}
              {website?.aboutQuote ? (
                <blockquote className="m-0 border-l-[3px] border-brand py-1 pl-4 font-heading text-xl leading-snug font-semibold">
                  “{website.aboutQuote}”
                  {website.aboutQuoteAuthor ? <span className="mt-2 block font-body text-sm font-medium text-muted">— {website.aboutQuoteAuthor}</span> : null}
                </blockquote>
              ) : null}
              {social.length ? (
                <div className="flex flex-wrap gap-2.5 pt-1">
                  {social.map(([name, url]) => (
                    <a key={name} href={url} target="_blank" rel="noreferrer" className="press flex h-11 items-center rounded-full border border-line-strong px-4 font-bold text-ink capitalize no-underline">{name === 'x' ? 'X' : name}</a>
                  ))}
                </div>
              ) : null}
            </div>
          </section>
        ) : null}

        {/* GALERÍA */}
        {gallery.length >= 4 ? (
          <section aria-labelledby="h-gal" className="mx-auto flex max-w-[1240px] flex-col gap-5 px-4 pt-20 sm:px-7">
            <div className="flex flex-wrap items-end justify-between gap-3">
              <h2 id="h-gal" className="m-0 text-[32px] font-extrabold sm:text-[40px]">{t('En la mesa', 'At the table')}</h2>
              {instagram ? <a href={instagram} target="_blank" rel="noreferrer" className="font-bold no-underline">{t('Síguenos en Instagram →', 'Follow us on Instagram →')}</a> : null}
            </div>
            <div className="grid auto-rows-[150px] grid-cols-2 gap-3.5 sm:auto-rows-[180px] md:grid-cols-4">
              {gallery.slice(0, 8).map((src, i) => (
                <div key={src} className={`relative overflow-hidden rounded-[24px] ${i === 0 ? 'row-span-2' : i === 2 || i === 3 ? 'md:col-span-2' : ''}`}>
                  <Photo src={src} />
                </div>
              ))}
            </div>
          </section>
        ) : null}

        {/* UBICACIÓN */}
        {addressText ? (
          <section id="ubicacion" aria-labelledby="h-loc" className="mx-auto max-w-[1240px] scroll-mt-20 px-4 pt-20 sm:px-7">
            <div className="relative flex min-h-[460px] flex-col overflow-hidden rounded-[36px] border border-line md:flex-row md:items-center md:p-8">
              <div className="relative h-[260px] md:absolute md:inset-0 md:h-auto">
                {hasPoint ? <PlaceMap lat={lat} lng={lng} label={t(`Mapa con la ubicación de ${config.name}`, `Map showing ${config.name}`)} offsetX={180} /> : <div className="absolute inset-0 bg-surface-2" />}
              </div>
              <div className="relative z-10 flex w-full flex-col gap-4 bg-surface p-6 md:w-[420px] md:rounded-[28px] md:border md:border-line-strong md:shadow-float">
                <h2 id="h-loc" className="m-0 text-[30px] font-extrabold">{t('Visítanos', 'Visit us')}</h2>
                <div className="flex flex-col gap-0.5">
                  <span className="font-bold">{address.line}</span>
                  <span className="text-[14.5px] text-muted">{[address.city, [address.state, address.zipCode].filter(Boolean).join(' ')].filter(Boolean).join(', ')}</span>
                </div>
                {config.openingHours.length ? (
                  <dl className="m-0 grid grid-cols-[1fr_auto] gap-x-4 gap-y-1.5 text-[14.5px]">
                    {schedule.map((d, i) => (
                      <div key={d.name} className={`contents ${i === today ? 'font-bold text-ink' : 'text-muted'}`}>
                        <dt className="capitalize">{d.name}{i === today ? t(' · hoy', ' · today') : ''}</dt>
                        <dd className="m-0 text-right">{d.windows.length ? d.windows.join(' · ') : t('Cerrado', 'Closed')}</dd>
                      </div>
                    ))}
                  </dl>
                ) : null}
                <div className="flex flex-wrap gap-2.5">
                  {directions ? (
                    <a href={directions} target="_blank" rel="noreferrer" className="press flex h-12 items-center gap-2 rounded-full bg-brand px-5 font-extrabold text-on-brand no-underline">
                      <MapPin aria-hidden className="size-4" /> {t('Cómo llegar', 'Directions')}
                    </a>
                  ) : null}
                  {config.phone ? (
                    <a href={`tel:${config.phone}`} className="press flex h-12 items-center gap-2 rounded-full border border-line-strong px-5 font-bold text-ink no-underline">
                      <Phone aria-hidden className="size-4" /> {t('Llamar', 'Call')}
                    </a>
                  ) : null}
                </div>
              </div>
            </div>
          </section>
        ) : null}

        {/* LLAMADO FINAL */}
        <section className="mx-auto max-w-[1240px] px-4 py-20 sm:px-7">
          <div className="flex flex-wrap items-center justify-between gap-6 rounded-[36px] border border-line bg-surface p-8 sm:p-11">
            <div>
              <h2 className="m-0 text-[34px] leading-none font-extrabold sm:text-[44px]">
                {t('¿Con hambre? ', 'Hungry? ')}<span className="text-brand-text">{t('Pide en 2 minutos.', 'Order in 2 minutes.')}</span>
              </h2>
              <p className="m-0 mt-2.5 text-muted">
                {[modes.includes('DELIVERY') ? 'Delivery' : null, modes.includes('PICKUP') ? 'Pickup' : null].filter(Boolean).join(t(' o ', ' or '))}
                {config.scheduling?.enabled ? t(', ahora o para más tarde.', ', now or for later.') : '.'}
              </p>
            </div>
            <Link href="/menu" className="press flex h-[60px] items-center rounded-full bg-brand px-8 text-[17px] font-extrabold text-on-brand no-underline">{t('Ordenar ahora', 'Order now')}</Link>
          </div>
        </section>
      </main>

      <footer className={`border-t border-line ${count > 0 ? 'pb-24' : ''}`}>
        <div className="mx-auto grid max-w-[1240px] gap-8 px-4 pt-11 pb-7 text-[14.5px] sm:grid-cols-2 sm:px-7 lg:grid-cols-4">
          <div className="flex flex-col gap-2.5">
            <span className="font-heading text-[22px] font-extrabold">{config.name}</span>
            {addressText ? <span className="leading-relaxed text-muted">{addressText}</span> : null}
            {config.phone ? <a href={`tel:${config.phone}`} className="text-soft no-underline">{config.phone}</a> : null}
          </div>
          <div className="flex flex-col gap-2.5">
            <span className="font-extrabold">{t('Pedir', 'Order')}</span>
            <Link href="/menu" className="text-soft no-underline">{t('Menú', 'Menu')}</Link>
            {promoCards.length ? <a href="#promos" className="text-soft no-underline">{t('Promociones', 'Deals')}</a> : null}
            {recentOrder ? <Link href={`/pedido/${recentOrder.code}`} className="text-soft no-underline">{t('Seguir mi pedido', 'Track my order')}</Link> : null}
          </div>
          {hasModule(config, 'customers') ? (
            <div className="flex flex-col gap-2.5">
              <span className="font-extrabold">{t('Tu cuenta', 'Your account')}</span>
              <Link href="/mi-cuenta" className="text-soft no-underline">{token ? t('Mi cuenta', 'My account') : t('Entrar', 'Sign in')}</Link>
              {loyalty ? <a href="#club" className="text-soft no-underline">{t('Club de puntos', 'Rewards')}</a> : null}
            </div>
          ) : null}
          <div className="flex flex-col gap-2.5">
            <span className="font-extrabold">{t('Síguenos', 'Follow us')}</span>
            {social.length ? social.map(([name, url]) => (
              <a key={name} href={url} target="_blank" rel="noreferrer" className="text-soft capitalize no-underline">{name === 'x' ? 'X' : name}</a>
            )) : <span className="text-muted">—</span>}
          </div>
        </div>
        <div className="mx-auto flex max-w-[1240px] flex-wrap justify-between gap-3 border-t border-line px-4 pt-4 pb-8 text-[13px] text-muted sm:px-7">
          <span>© {new Date(now).getFullYear()} {config.name}</span>
          <span>{config.payments.card ? t('Pagos seguros con Stripe · ', 'Secure payments by Stripe · ') : ''}{t('Pedidos en línea con Devepmax E‑Menu', 'Online ordering by Devepmax E‑Menu')}</span>
        </div>
      </footer>

      {count > 0 ? (
        <div className="fixed inset-x-3.5 bottom-[max(1rem,env(safe-area-inset-bottom))] z-30 mx-auto max-w-[520px]">
          <Link key={bump} href="/pedido" className={`press flex h-[62px] items-center gap-3 rounded-[20px] bg-brand pr-5 pl-2.5 text-on-brand no-underline shadow-float ${bump ? 'bump' : ''}`}>
            <span className="flex h-[42px] min-w-[42px] items-center justify-center rounded-[14px] bg-black/15 px-2 text-[17px] font-extrabold">{count}</span>
            <span className="flex-1 text-[17px] font-extrabold">{t('Ver mi pedido', 'View my order')}</span>
            <span className="font-heading text-[19px] font-extrabold">{money(cartSubtotal(state), currency)}</span>
          </Link>
        </div>
      ) : null}

      {open ? <ProductSheet product={open} badges={(promosByProduct.get(open.id) ?? []).map((p) => promoBadge(p, currency))} currency={currency} canOrder={canOrder} onClose={close} onAdded={added} /> : null}
    </div>
  );
}
