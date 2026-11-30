'use client';

import { Bike, Clock, Plus, RotateCcw, Search, ShoppingBag, Store, X } from 'lucide-react';
import Link from 'next/link';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { AccountButton } from '@/components/account-button';
import { LanguageSwitch, useLang, useT } from '@/components/i18n';
import { BrandMark, Notice } from '@/components/ui';
import { account, reorderLines, useAccount } from '@/lib/account';
import { cart, cartCount, cartSubtotal, toOrderLines, useCart, type CartLine } from '@/lib/cart';
import { DIET_TAGS, fold, tagLabel } from '@/lib/diet';
import { money, plural, toNumber } from '@/lib/format';
import { hoursLabel } from '@/lib/hours';
import { pick, type Lang } from '@/lib/i18n';
import { promoBadge, promotionsByProduct } from '@/lib/promos';
import { cartOffers, dismissSuggestions, reportSeen, useSuggestionsDismissed } from '@/lib/suggest';
import type { FulfillmentType, MenuProduct, OnlineConfig, PublicMenu, PublicPromotion, Quote, SuggestionRef } from '@/lib/types';
import { hasModule } from '@/lib/types';
import { useQuote } from '@/lib/use-quote';
import { CartLines } from './cart-panel';
import { ProductSheet } from './product-sheet';

export function orderingState(config: OnlineConfig, lang: Lang = 'es') {
  const modes: FulfillmentType[] = [];
  if (config.channels.pickup) modes.push('PICKUP');
  if (config.channels.delivery) modes.push('DELIVERY');
  const canSchedule = !!config.scheduling?.enabled;
  const blocked = config.channels.onlineOrderingPaused || modes.length === 0 || (!config.isOpenNow && !canSchedule);
  const reason = config.channels.onlineOrderingPaused
    ? pick(lang, 'Ahora mismo no estamos recibiendo pedidos en línea.', 'We are not taking online orders right now.')
    : modes.length === 0
      ? pick(lang, 'Los pedidos en línea no están disponibles.', 'Online ordering is not available.')
      : !config.isOpenNow
        ? canSchedule
          ? pick(lang, 'Estamos cerrados. Puedes programar tu pedido para cuando abramos.', 'We are closed. You can schedule your order for when we open.')
          : pick(lang, 'Estamos cerrados. Puedes ver el menú y pedir cuando abramos.', 'We are closed. You can browse the menu and order when we open.')
        : null;
  /** scheduleOnly: cerrado, pero se puede programar. */
  return { modes, canOrder: !blocked, reason, scheduleOnly: !blocked && !config.isOpenNow };
}

export function modeInfo(config: OnlineConfig, mode: FulfillmentType, lang: Lang = 'es') {
  const prep = config.prepTimeMinutes;
  if (mode === 'PICKUP') return pick(lang, `Recoges en el local · listo en ${prep}–${prep + 5} min`, `Pickup at the restaurant · ready in ${prep}–${prep + 5} min`);
  const eta = config.delivery.etaMinutes;
  const fee = toNumber(config.delivery.fee);
  const feeText = fee > 0 ? pick(lang, `envío ${money(fee, config.currency)}`, `${money(fee, config.currency)} delivery fee`) : pick(lang, 'envío gratis', 'free delivery');
  return pick(lang, `A domicilio · llega en ${eta}–${eta + 10} min · ${feeText}`, `Delivery · arrives in ${eta}–${eta + 10} min · ${feeText}`);
}

export function ModeToggle({ modes, mode, compact = false }: { modes: FulfillmentType[]; mode: FulfillmentType; compact?: boolean }) {
  const t = useT();
  if (modes.length < 2) return null;
  return (
    <div role="radiogroup" aria-label={t('Cómo quieres tu pedido', 'How do you want your order')} className="grid grid-cols-2 gap-1 rounded-full border border-line bg-surface p-1">
      {modes.map((m) => {
        const on = m === mode;
        return (
          <button
            key={m}
            type="button"
            role="radio"
            aria-checked={on}
            onClick={() => cart.setMode(m)}
            className={`press flex ${compact ? 'h-9 px-3' : 'h-11'} cursor-pointer items-center justify-center gap-2 rounded-full border-0 text-[15px] ${on ? 'bg-ink font-bold text-bg' : 'bg-transparent font-semibold text-soft hover:text-ink'}`}
          >
            {m === 'PICKUP' ? <Store aria-hidden className="size-4" /> : <Bike aria-hidden className="size-4" />}
            {m === 'PICKUP' ? 'Pickup' : 'Delivery'}
          </button>
        );
      })}
    </div>
  );
}

type Product = MenuProduct & { categoryId: string };

/**
 * Menú para pedir: buscador, filtros, lo más pedido, categorías y el carrito que se desliza
 * desde la derecha (abajo en el celular) con "¿Algo más?".
 */
export function MenuView({ config, menu, promotions, popularIds = [] }: { config: OnlineConfig; menu: PublicMenu; promotions: PublicPromotion[]; popularIds?: string[] }) {
  const state = useCart();
  const lang = useLang();
  const t = useT();
  const { token } = useAccount();
  const { modes, canOrder, reason } = orderingState(config, lang);
  const mode: FulfillmentType = modes.includes(state.mode) ? state.mode : (modes[0] ?? 'PICKUP');
  const currency = config.currency;
  const [open, setOpen] = useState<MenuProduct | null>(null);
  /** Si la ficha se abrió desde una sugerencia. */
  const [openRef, setOpenRef] = useState<SuggestionRef | undefined>(undefined);
  const [cartOpen, setCartOpen] = useState(false);
  const [bump, setBump] = useState(0);
  const [query, setQuery] = useState('');
  const [filters, setFilters] = useState<string[]>([]);
  const [activeCat, setActiveCat] = useState(menu.categories[0]?.id ?? '');
  const [reorder, setReorder] = useState<{ lines: CartLine[]; label: string } | null>(null);
  const [now] = useState(() => Date.now());

  const products = useMemo<Product[]>(() => menu.categories.flatMap((c) => c.products.map((p) => ({ ...p, categoryId: c.id }))), [menu.categories]);
  const byId = useMemo(() => new Map(products.map((p) => [p.id, p])), [products]);
  const promosByProduct = useMemo(() => promotionsByProduct(menu.categories, promotions), [menu.categories, promotions]);
  const badgeFor = (id: string) => {
    const p = (promosByProduct.get(id) ?? [])[0];
    return p ? promoBadge(p, currency) : null;
  };
  const availableTags = DIET_TAGS.filter((tag) => products.some((p) => p.tags?.includes(tag)));

  const items = toOrderLines(state);
  const { quote } = useQuote(mode, items, canOrder);
  const count = cartCount(state);
  const close = useCallback(() => {
    setOpen(null);
    setOpenRef(undefined);
  }, []);
  const added = useCallback(() => setBump((b) => b + 1), []);

  // "Pide otra vez" solo con la sesión iniciada: el último pedido de su cuenta.
  useEffect(() => {
    if (!token) return;
    let cancelled = false;
    account
      .history()
      .then((history) => {
        if (cancelled) return;
        const last = history.find((h) => h.items.length);
        if (!last) return;
        const { lines } = reorderLines(last, menu);
        if (lines.length) setReorder({ lines, label: lines.map((l) => (l.quantity > 1 ? `${l.quantity} ${l.name}` : l.name)).join(' + ') });
      })
      .catch(() => undefined);
    return () => {
      cancelled = true;
    };
  }, [token, menu]);
  const reorderShown = token ? reorder : null;

  // Filtro y búsqueda.
  const q = fold(query.trim());
  const matches = (p: Product) =>
    filters.every((f) => p.tags?.includes(f)) && (!q || fold(`${p.name} ${p.description ?? ''}`).includes(q));
  const filtering = !!q || filters.length > 0;
  const visibleCategories = menu.categories.map((c) => ({ ...c, products: c.products.filter((p) => matches({ ...p, categoryId: c.id })) })).filter((c) => c.products.length);
  const resultCount = visibleCategories.reduce((n, c) => n + c.products.length, 0);

  const popular = popularIds.map((id) => byId.get(id)).filter((p): p is Product => !!p && p.isAvailable).slice(0, 8);

  // Categoría visible mientras se desplaza el menú.
  useEffect(() => {
    const sections = visibleCategories.map((c) => document.getElementById(`cat-${c.id}`)).filter(Boolean) as HTMLElement[];
    const observer = new IntersectionObserver(
      (entries) => {
        const visible = entries.filter((e) => e.isIntersecting).sort((a, b) => a.boundingClientRect.top - b.boundingClientRect.top)[0];
        if (visible) setActiveCat(visible.target.id.slice(4));
      },
      { rootMargin: '-130px 0px -60% 0px' },
    );
    sections.forEach((s) => observer.observe(s));
    return () => observer.disconnect();
    // Se vuelve a observar cuando cambian los resultados.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [menu.categories, q, filters.join()]);

  useEffect(() => {
    document.getElementById(`chip-${activeCat}`)?.scrollIntoView({ behavior: 'smooth', inline: 'center', block: 'nearest' });
  }, [activeCat]);

  const quickAdd = (p: MenuProduct, ref?: SuggestionRef) => {
    if (p.modifierGroups.length > 0) {
      setOpenRef(ref);
      return setOpen(p);
    }
    cart.add({ productId: p.id, name: p.name, imageUrl: p.imageUrl, unitPrice: toNumber(p.price), quantity: 1, optionIds: [], optionLabels: [], notes: '', ...(ref ? { suggestion: ref } : {}) });
    added();
  };

  const goTo = (id: string) => document.getElementById(`cat-${id}`)?.scrollIntoView({ behavior: 'smooth' });
  const toggleFilter = (tag: string) => setFilters((f) => (f.includes(tag) ? f.filter((x) => x !== tag) : [...f, tag]));
  const status = hoursLabel(config.openingHours, config.timezone, config.isOpenNow, new Date(now), lang);
  const shownSubtotal = quote ? toNumber(quote.totals.subtotal) - toNumber(quote.totals.discountTotal) : cartSubtotal(state);

  return (
    <div className="min-h-dvh">
      <header className="sticky top-0 z-30 border-b border-line bg-bg/95 backdrop-blur">
        <div className="mx-auto flex max-w-[1320px] flex-wrap items-center gap-3 px-4 py-2.5 sm:px-6">
          <Link href="/" aria-label={config.name} className="shrink-0 no-underline">
            <BrandMark name={config.name} logoUrl={config.logoUrl} size={38} />
          </Link>
          <div className="hidden md:block">
            <ModeToggle modes={modes} mode={mode} compact />
          </div>
          <label className="order-last flex h-11 min-w-0 flex-[1_1_100%] items-center gap-2.5 rounded-full border border-line-strong bg-surface px-4 md:order-none md:flex-[1_1_260px]">
            <Search aria-hidden className="size-4 shrink-0 text-muted" />
            <span className="sr-only">{t('Buscar en el menú', 'Search the menu')}</span>
            <input
              type="search"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              placeholder={t('Buscar en el menú', 'Search the menu')}
              className="min-w-0 flex-1 border-0 bg-transparent text-[15px] text-ink outline-none placeholder:text-muted"
            />
            {query ? (
              <button type="button" onClick={() => setQuery('')} aria-label={t('Borrar búsqueda', 'Clear search')} className="flex size-7 cursor-pointer items-center justify-center rounded-full border-0 bg-surface-3 text-ink">
                <X aria-hidden className="size-3.5" />
              </button>
            ) : null}
          </label>
          <div className="ml-auto flex items-center gap-2">
            <LanguageSwitch offered={config.locales} />
            {hasModule(config, 'customers') ? <AccountButton /> : null}
            <button
              key={bump}
              type="button"
              onClick={() => setCartOpen(true)}
              aria-label={t(`Ver mi pedido, ${plural(count, 'producto', 'productos')}`, `View my order, ${plural(count, 'item', 'items')}`)}
              className={`press flex h-11 cursor-pointer items-center gap-2 rounded-full border-0 bg-brand px-4 text-sm font-extrabold text-on-brand ${bump ? 'bump' : ''}`}
            >
              <ShoppingBag aria-hidden className="size-4" />
              {count}
              <span className="hidden sm:inline">· {money(shownSubtotal, currency)}</span>
            </button>
          </div>
        </div>
        {/* Categorías en el celular */}
        <nav aria-label={t('Categorías', 'Categories')} className="no-scrollbar flex gap-2 overflow-x-auto px-4 pb-2.5 lg:hidden">
          {visibleCategories.map((c) => {
            const on = c.id === activeCat;
            return (
              <button
                key={c.id}
                id={`chip-${c.id}`}
                type="button"
                aria-current={on ? 'true' : undefined}
                onClick={() => goTo(c.id)}
                className={`press h-10 shrink-0 cursor-pointer rounded-full px-4 text-sm whitespace-nowrap ${on ? 'border-0 bg-brand font-bold text-on-brand' : 'border border-line-strong bg-surface font-semibold text-soft'}`}
              >
                {c.name}
              </button>
            );
          })}
        </nav>
      </header>

      <div className="mx-auto max-w-[1320px] px-4 pt-5 pb-36 sm:px-6 lg:grid lg:grid-cols-[210px_minmax(0,1fr)] lg:gap-10 lg:pb-16">
        {/* Categorías en la computadora */}
        <nav aria-label={t('Categorías', 'Categories')} className="sticky top-24 hidden flex-col gap-1 self-start lg:flex">
          {visibleCategories.map((c) => {
            const on = c.id === activeCat;
            return (
              <button
                key={c.id}
                type="button"
                aria-current={on ? 'true' : undefined}
                onClick={() => goTo(c.id)}
                className={`cursor-pointer rounded-[14px] border-0 px-3.5 py-2.5 text-left text-[15px] ${on ? 'bg-surface-2 font-extrabold text-ink' : 'bg-transparent font-semibold text-muted hover:text-ink'}`}
              >
                {c.name}
              </button>
            );
          })}
        </nav>

        <main className="flex min-w-0 flex-col gap-6">
          <div className="flex flex-col gap-3">
            <div className="md:hidden"><ModeToggle modes={modes} mode={mode} /></div>
            <div className="flex flex-wrap items-center gap-x-5 gap-y-1.5 text-sm text-soft">
              <span className={`flex items-center gap-1.5 font-bold ${config.isOpenNow ? 'text-success' : 'text-danger'}`}>
                <span aria-hidden className="size-2 rounded-full bg-current" /> {status}
              </span>
              <span className="flex items-center gap-1.5"><Clock aria-hidden className="size-4 text-accent-text" /> {modeInfo(config, mode, lang)}</span>
              {mode === 'DELIVERY' && toNumber(config.delivery.minOrder) > 0 ? <span>{t('Mínimo', 'Minimum')} {money(config.delivery.minOrder, currency)}</span> : null}
              {config.scheduling?.enabled ? <span>{t('Puedes programarlo al pagar', 'You can schedule it at checkout')}</span> : null}
            </div>
            {reason ? <Notice tone="accent">{reason}</Notice> : null}
          </div>

          {reorderShown && count === 0 && canOrder && !filtering ? (
            <div className="flex items-center gap-3 rounded-[22px] border border-line bg-surface py-3.5 pr-3.5 pl-4">
              <span className="flex size-11 shrink-0 items-center justify-center rounded-2xl bg-brand-soft text-brand-text">
                <RotateCcw aria-hidden className="size-5" />
              </span>
              <div className="flex min-w-0 flex-1 flex-col gap-0.5">
                <span className="font-bold">{t('Pide otra vez', 'Order again')}</span>
                <span className="truncate text-sm text-muted">{reorderShown.label}</span>
              </div>
              <button
                type="button"
                onClick={() => {
                  cart.replace(reorderShown.lines);
                  added();
                  setCartOpen(true);
                }}
                className="press h-11 cursor-pointer rounded-full border-0 bg-ink px-4 text-sm font-bold text-bg"
              >
                {t('Repetir', 'Reorder')}
              </button>
            </div>
          ) : null}

          {availableTags.length ? (
            <div role="group" aria-label={t('Filtros', 'Filters')} className="flex flex-wrap gap-2">
              {availableTags.map((tag) => {
                const on = filters.includes(tag);
                return (
                  <button
                    key={tag}
                    type="button"
                    aria-pressed={on}
                    onClick={() => toggleFilter(tag)}
                    className={`press h-10 cursor-pointer rounded-full px-4 text-sm font-bold ${on ? 'border border-accent bg-accent text-on-accent' : 'border border-line-strong bg-transparent text-soft hover:text-ink'}`}
                  >
                    {tagLabel(tag, lang)}
                  </button>
                );
              })}
              {filters.length ? (
                <button type="button" onClick={() => setFilters([])} className="h-10 cursor-pointer border-0 bg-transparent px-2 text-sm font-bold text-accent-text">
                  {t('Quitar filtros', 'Clear filters')}
                </button>
              ) : null}
            </div>
          ) : null}

          {filtering ? (
            <p className="m-0 text-sm text-muted" aria-live="polite">
              {resultCount
                ? t(`${plural(resultCount, 'plato', 'platos')}${q ? ` para “${query.trim()}”` : ''}`, `${plural(resultCount, 'dish', 'dishes')}${q ? ` for “${query.trim()}”` : ''}`)
                : t('No encontramos platos con eso. Prueba con otra palabra o quita los filtros.', 'No dishes match. Try another word or clear the filters.')}
            </p>
          ) : null}

          {!filtering && popular.length >= 3 ? (
            <section aria-labelledby="h-popular" className="flex flex-col gap-3">
              <div className="flex items-end justify-between">
                <h2 id="h-popular" className="m-0 text-[26px] font-extrabold">{t('Lo más pedido', 'Most ordered')}</h2>
                <span className="text-sm text-muted">{t('Esta semana', 'This week')}</span>
              </div>
              <div className="no-scrollbar -mx-4 flex snap-x gap-3.5 overflow-x-auto px-4 sm:mx-0 sm:grid sm:grid-cols-2 sm:overflow-visible sm:px-0 xl:grid-cols-4">
                {popular.slice(0, 4).map((p) => (
                  <article key={p.id} className="group w-[62%] shrink-0 snap-start overflow-hidden rounded-[22px] border border-line bg-surface transition-[border-color,transform] duration-300 hover:-translate-y-0.5 hover:border-line-strong sm:w-auto">
                    <button type="button" onClick={() => setOpen(p)} aria-label={p.name} className="relative block h-36 w-full cursor-pointer overflow-hidden border-0 bg-surface-3 p-0">
                      {p.imageUrl ? (
                        // eslint-disable-next-line @next/next/no-img-element
                        <img src={p.imageUrl} alt="" loading="lazy" className="size-full object-cover transition-transform duration-500 group-hover:scale-105" />
                      ) : null}
                      {badgeFor(p.id) ? <span className="absolute top-2 left-2 rounded-full bg-accent px-2 py-0.5 text-[11.5px] font-extrabold text-on-accent">{badgeFor(p.id)}</span> : null}
                    </button>
                    <div className="flex items-center gap-2.5 p-3">
                      <div className="min-w-0 flex-1">
                        <h3 className="m-0 truncate font-body text-[15px] font-bold tracking-normal">{p.name}</h3>
                        <span className="text-sm text-soft">{money(p.price, currency)}</span>
                      </div>
                      <button type="button" disabled={!canOrder} onClick={() => quickAdd(p)} aria-label={t(`Agregar ${p.name}`, `Add ${p.name}`)} className="press flex size-11 shrink-0 cursor-pointer items-center justify-center rounded-full border-0 bg-brand text-on-brand">
                        <Plus aria-hidden className="size-5" strokeWidth={2.6} />
                      </button>
                    </div>
                  </article>
                ))}
              </div>
            </section>
          ) : null}

          {visibleCategories.map((c) => (
            <section key={c.id} id={`cat-${c.id}`} aria-labelledby={`h-${c.id}`} className="flex scroll-mt-32 flex-col gap-3 lg:scroll-mt-24">
              <h2 id={`h-${c.id}`} className="m-0 text-[26px] font-extrabold">{c.name}</h2>
              <div className="grid gap-3.5 md:grid-cols-2">
                {c.products.map((p) => (
                  <ProductCard key={p.id} product={p} badge={badgeFor(p.id)} lang={lang} currency={currency} canOrder={canOrder} onOpen={() => setOpen(p)} onAdd={() => quickAdd(p)} />
                ))}
              </div>
            </section>
          ))}

          {menu.categories.length === 0 ? <Notice>{t('Todavía no hay productos en el menú en línea.', 'There are no products on the online menu yet.')}</Notice> : null}
        </main>
      </div>

      {/* Barra del celular: abre el carrito */}
      {count > 0 && !cartOpen ? (
        <div className="fixed inset-x-3.5 bottom-[max(1rem,env(safe-area-inset-bottom))] z-30 lg:hidden">
          <button
            key={bump}
            type="button"
            onClick={() => setCartOpen(true)}
            className={`press flex h-[62px] w-full cursor-pointer items-center gap-3 rounded-[20px] border-0 bg-brand pr-5 pl-2.5 text-on-brand shadow-float ${bump ? 'bump' : ''}`}
          >
            <span className="flex h-[42px] min-w-[42px] items-center justify-center rounded-[14px] bg-black/15 px-2 text-[17px] font-extrabold">{count}</span>
            <span className="flex-1 text-left text-[17px] font-extrabold">{t('Ver mi pedido', 'View my order')}</span>
            <span className="font-heading text-[19px] font-extrabold">{money(shownSubtotal, currency)}</span>
          </button>
          <span className="sr-only" aria-live="polite">{t(`${plural(count, 'producto', 'productos')} en tu pedido`, `${plural(count, 'item', 'items')} in your order`)}</span>
        </div>
      ) : null}

      {cartOpen ? (
        <CartDrawer
          config={config}
          mode={mode}
          quote={quote}
          canOrder={canOrder}
          byId={byId}
          onAdd={quickAdd}
          onClose={() => setCartOpen(false)}
        />
      ) : null}

      {open ? (
        <ProductSheet
          product={open}
          badges={badgeFor(open.id) ? [badgeFor(open.id)!] : []}
          currency={currency}
          canOrder={canOrder}
          onClose={close}
          onAdded={added}
          byId={byId}
          mode={mode}
          suggestion={openRef}
        />
      ) : null}
    </div>
  );
}

function CartDrawer({
  config,
  mode,
  quote,
  canOrder,
  byId,
  onAdd,
  onClose,
}: {
  config: OnlineConfig;
  mode: FulfillmentType;
  quote: Quote | null;
  canOrder: boolean;
  byId: Map<string, MenuProduct>;
  onAdd: (p: MenuProduct, ref?: SuggestionRef) => void;
  onClose: () => void;
}) {
  const t = useT();
  const state = useCart();
  const currency = config.currency;
  const panel = useRef<HTMLDivElement>(null);
  const count = cartCount(state);
  const dismissed = useSuggestionsDismissed();
  const offers = useMemo(() => cartOffers(state.lines, byId, quote), [state.lines, byId, quote]);
  const pairs = dismissed ? [] : offers.pairs;
  const combo = offers.combo;
  // Todas las sugerencias del carrito salen de un mismo plato: se dice cuál.
  const pairBase = pairs.length && pairs.every((p) => p.ref.from === pairs[0].ref.from) ? byId.get(pairs[0].ref.from) : undefined;
  const shownKey = [...(combo?.options ?? []), ...pairs].map((o) => `${o.ref.kind}:${o.product.id}`).join(',');
  useEffect(() => {
    const shown = [...(combo?.options ?? []), ...pairs];
    if (shown.length) reportSeen(shown.map((o) => ({ ref: o.ref, productId: o.product.id })));
    // Se avisa cuando cambia lo que se muestra.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [shownKey]);

  useEffect(() => {
    const previous = document.activeElement as HTMLElement | null;
    panel.current?.focus();
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onClose();
    const overflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    window.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('keydown', onKey);
      document.body.style.overflow = overflow;
      previous?.focus?.();
    };
  }, [onClose]);

  const subtotal = quote ? toNumber(quote.totals.subtotal) : cartSubtotal(state);
  const discounts = quote ? toNumber(quote.totals.discountTotal) : 0;
  const belowMin = mode === 'DELIVERY' && quote && !quote.meetsMinimum;
  const missing = belowMin ? toNumber(quote.minOrder) - (subtotal - discounts) : 0;

  return (
    <div className="fade-in fixed inset-0 z-50 bg-black/60" onClick={onClose}>
      <div
        ref={panel}
        role="dialog"
        aria-modal="true"
        aria-label={t('Tu pedido', 'Your order')}
        tabIndex={-1}
        onClick={(e) => e.stopPropagation()}
        className="drawer-in absolute inset-x-0 bottom-0 flex max-h-[92dvh] flex-col rounded-t-[28px] bg-surface shadow-float outline-none sm:inset-y-0 sm:right-0 sm:left-auto sm:max-h-none sm:w-[440px] sm:rounded-none sm:rounded-l-[28px]"
      >
        <div className="flex items-center gap-3 px-5 pt-5 pb-3">
          <h2 className="m-0 flex-1 text-[26px] font-extrabold">{t('Tu pedido', 'Your order')}</h2>
          <button type="button" onClick={onClose} aria-label={t('Cerrar', 'Close')} className="press flex size-11 cursor-pointer items-center justify-center rounded-full border border-line-strong bg-transparent text-ink">
            <X aria-hidden className="size-5" />
          </button>
        </div>

        <div className="no-scrollbar flex-1 overflow-y-auto px-5">
          {count === 0 ? (
            <div className="flex flex-col items-center gap-3 py-12 text-center text-muted">
              <span className="flex size-16 items-center justify-center rounded-2xl bg-surface-2"><ShoppingBag aria-hidden className="size-7" /></span>
              <p className="m-0">{t('Tu pedido está vacío. Agrega platos del menú.', 'Your order is empty. Add dishes from the menu.')}</p>
            </div>
          ) : (
            <CartLines lines={state.lines} currency={currency} />
          )}

          {combo && count > 0 ? (
            <div role="status" className="mt-5 flex flex-col gap-2.5 rounded-2xl border border-dashed border-accent/70 bg-surface-2 p-3.5">
              <div className="flex items-center gap-3">
                <span aria-hidden className="flex size-9 shrink-0 items-center justify-center rounded-xl bg-accent font-extrabold text-on-accent">%</span>
                <p className="m-0 text-sm leading-snug">
                  <strong className="block">
                    {t(
                      `Te falta ${combo.hint.slotName ? combo.hint.slotName.toLowerCase() : 'poco'} para el ${combo.hint.name}`,
                      `Add ${combo.hint.slotName ? combo.hint.slotName.toLowerCase() : 'one more item'} for the ${combo.hint.name}`,
                    )}
                  </strong>
                  <span className="text-soft">{t(`Agrega uno y ahorras hasta ${money(combo.hint.saving, currency)}`, `Add one and save up to ${money(combo.hint.saving, currency)}`)}</span>
                </p>
              </div>
              <div className="flex flex-wrap gap-2">
                {combo.options.map((o) => (
                  <button
                    key={o.product.id}
                    type="button"
                    disabled={!canOrder}
                    onClick={() => onAdd(o.product, o.ref)}
                    className="press h-10 cursor-pointer rounded-full border border-line-strong bg-surface px-3.5 text-[13.5px] font-bold text-ink"
                  >
                    + {o.product.name} {money(o.product.price, currency)}
                  </button>
                ))}
              </div>
            </div>
          ) : null}

          {pairs.length && count > 0 ? (
            <div className="flex flex-col gap-3 pt-6 pb-2">
              <div className="flex items-center justify-between gap-3">
                <h3 className="m-0 text-[19px] font-extrabold">
                  {pairBase ? t(`Va bien con tu ${pairBase.name.toLowerCase()}`, `Goes well with your ${pairBase.name}`) : t('¿Algo más?', 'Anything else?')}
                </h3>
                <button type="button" onClick={dismissSuggestions} className="min-h-10 cursor-pointer border-0 bg-transparent px-1 text-sm font-semibold text-muted">
                  {t('No, gracias', 'No, thanks')}
                </button>
              </div>
              <div className="grid grid-cols-3 gap-2.5">
                {pairs.map(({ product: p, ref }) => (
                  <div key={p.id} className="flex flex-col gap-1.5 rounded-2xl bg-surface-2 p-2">
                    <div className="relative h-[72px] overflow-hidden rounded-xl bg-surface-3">
                      {p.imageUrl ? (
                        // eslint-disable-next-line @next/next/no-img-element
                        <img src={p.imageUrl} alt="" loading="lazy" className="size-full object-cover" />
                      ) : null}
                    </div>
                    <span className="line-clamp-2 min-h-[2.5em] text-[13px] leading-tight font-bold">{p.name}</span>
                    <button
                      type="button"
                      disabled={!canOrder}
                      onClick={() => onAdd(p, ref)}
                      aria-label={t(`Agregar ${p.name}`, `Add ${p.name}`)}
                      className="press h-9 cursor-pointer rounded-full border-0 bg-surface-3 text-[13px] font-extrabold text-ink"
                    >
                      + {money(p.price, currency)}
                    </button>
                  </div>
                ))}
              </div>
            </div>
          ) : null}
        </div>

        {count > 0 ? (
          <div className="flex flex-col gap-2.5 border-t border-line px-5 pt-4 pb-[max(1.25rem,env(safe-area-inset-bottom))]">
            <div className="flex justify-between text-soft"><span>Subtotal</span><span className="font-semibold text-ink tabular-nums">{money(subtotal, currency)}</span></div>
            {quote?.promotions.map((p) => (
              <div key={p.promotionId} className="flex justify-between font-semibold text-success"><span>{p.name}</span><span className="tabular-nums">−{money(p.amount, currency)}</span></div>
            ))}
            <span className="text-[13px] text-muted">{t('Impuestos, envío y propina se calculan al pagar.', 'Tax, delivery and tip are calculated at checkout.')}</span>
            {belowMin ? (
              <span className="text-sm font-semibold text-danger">
                {t(`Te faltan ${money(missing, currency)} para el mínimo de delivery.`, `Add ${money(missing, currency)} more to reach the delivery minimum.`)}
              </span>
            ) : null}
            <Link
              href="/pedido"
              aria-disabled={!canOrder || !!belowMin}
              className={`press mt-1 flex h-[58px] items-center justify-center rounded-[18px] bg-brand text-[17px] font-extrabold text-on-brand no-underline ${canOrder && !belowMin ? '' : 'pointer-events-none opacity-50'}`}
            >
              {t('Ir a pagar', 'Go to checkout')} · {money(subtotal - discounts, currency)}
            </Link>
          </div>
        ) : null}
      </div>
    </div>
  );
}

function ProductCard({
  product: p,
  badge,
  lang,
  currency,
  canOrder,
  onOpen,
  onAdd,
}: {
  product: MenuProduct;
  badge: string | null;
  lang: Lang;
  currency: string;
  canOrder: boolean;
  onOpen: () => void;
  onAdd: () => void;
}) {
  const soldOut = !p.isAvailable;
  const t = useT();
  return (
    <article className={`group relative flex gap-3.5 rounded-[22px] border border-line bg-surface p-3 transition-colors hover:border-line-strong ${soldOut ? 'opacity-60' : ''}`}>
      <div className="flex min-w-0 flex-1 flex-col gap-1.5 py-1 pl-1">
        {badge || p.tags?.length ? (
          <div className="flex flex-wrap gap-1.5">
            {badge && !soldOut ? <span className="rounded-full bg-accent px-2 py-0.5 text-[11.5px] font-extrabold text-on-accent">{badge}</span> : null}
            {(p.tags ?? []).map((tag) => (
              <span key={tag} className="rounded-full bg-surface-3 px-2 py-0.5 text-[11.5px] font-bold text-soft">{tagLabel(tag, lang)}</span>
            ))}
          </div>
        ) : null}
        <h3 className="m-0 font-body text-[16.5px] font-bold tracking-normal">
          {/* El botón cubre la tarjeta: toda ella abre el plato */}
          <button type="button" onClick={onOpen} className="cursor-pointer border-0 bg-transparent p-0 text-left font-bold text-ink after:absolute after:inset-0 after:rounded-[22px] after:content-['']">
            {p.name}
          </button>
        </h3>
        {p.description ? <p className="m-0 line-clamp-2 text-[13.5px] leading-snug text-muted">{p.description}</p> : null}
        <span className="mt-auto pt-1 font-heading text-lg font-extrabold">
          {soldOut ? <span className="text-sm font-semibold text-muted">{t('Agotado', 'Sold out')}</span> : money(p.price, currency)}
        </span>
      </div>
      <div className="relative size-[124px] shrink-0 overflow-hidden rounded-2xl bg-surface-2 sm:size-[132px]">
        {p.imageUrl ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img src={p.imageUrl} alt="" loading="lazy" className={`size-full object-cover transition-transform duration-500 group-hover:scale-105 ${soldOut ? 'grayscale' : ''}`} />
        ) : (
          <span aria-hidden className="flex size-full items-center justify-center font-heading text-3xl font-extrabold text-muted">{p.name.slice(0, 1)}</span>
        )}
        {!soldOut ? (
          <button
            type="button"
            aria-label={t(`Agregar ${p.name}`, `Add ${p.name}`)}
            disabled={!canOrder}
            onClick={onAdd}
            className="press absolute right-2 bottom-2 z-10 flex size-11 cursor-pointer items-center justify-center rounded-full border-0 bg-ink text-bg shadow-float"
          >
            <Plus aria-hidden className="size-5" strokeWidth={2.6} />
          </button>
        ) : null}
      </div>
    </article>
  );
}
