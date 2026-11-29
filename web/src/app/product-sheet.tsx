'use client';

import { Check, Plus, X } from 'lucide-react';
import { useEffect, useId, useMemo, useRef, useState } from 'react';
import { useLang, useT } from '@/components/i18n';
import { Button, Pill, Stepper } from '@/components/ui';
import { allergenLabel, tagLabel } from '@/lib/diet';
import { pick, type Lang } from '@/lib/i18n';
import { cart, toOrderLines, useCart } from '@/lib/cart';
import { money, toNumber } from '@/lib/format';
import { pairsOf, quickAddable, reportSeen } from '@/lib/suggest';
import type { FulfillmentType, MenuModifierGroup, MenuProduct, OrderLineInput, SuggestionRef } from '@/lib/types';
import { useQuote } from '@/lib/use-quote';

function groupRule(g: MenuModifierGroup, lang: Lang) {
  const max = g.selectionType === 'SINGLE' ? 1 : g.maxSelect;
  if (g.minSelect > 0 && max === g.minSelect) return { text: pick(lang, `Elige ${g.minSelect}`, `Choose ${g.minSelect}`), required: true, max };
  if (g.minSelect > 0)
    return {
      text: pick(lang, `Elige al menos ${g.minSelect}${max ? ` (hasta ${max})` : ''}`, `Choose at least ${g.minSelect}${max ? ` (up to ${max})` : ''}`),
      required: true,
      max,
    };
  return { text: max ? pick(lang, `Opcional · hasta ${max}`, `Optional · up to ${max}`) : pick(lang, 'Opcional', 'Optional'), required: false, max };
}

function initialSelection(product: MenuProduct) {
  const selected: Record<string, string[]> = {};
  for (const g of product.modifierGroups) {
    const defaults = g.options.filter((o) => o.isDefault && o.isAvailable).map((o) => o.id);
    const max = g.selectionType === 'SINGLE' ? 1 : g.maxSelect ?? defaults.length;
    selected[g.id] = defaults.slice(0, max);
  }
  return selected;
}

export function ProductSheet({
  product,
  badges,
  currency,
  canOrder,
  onClose,
  onAdded,
  byId,
  mode,
  suggestion,
}: {
  product: MenuProduct;
  badges: string[];
  currency: string;
  canOrder: boolean;
  onClose: () => void;
  onAdded: () => void;
  /** Todo el menú, para "Complétalo con" y "Hazlo combo" (sin él no se muestran). */
  byId?: Map<string, MenuProduct>;
  mode?: FulfillmentType;
  /** Si se abrió desde una sugerencia. */
  suggestion?: SuggestionRef;
}) {
  const lang = useLang();
  const t = useT();
  const [selected, setSelected] = useState(() => initialSelection(product));
  const [quantity, setQuantity] = useState(1);
  const [notes, setNotes] = useState('');
  const [showErrors, setShowErrors] = useState(false);
  const titleId = useId();
  const dialogRef = useRef<HTMLDivElement>(null);
  const cartState = useCart();
  /** Platos de "Complétalo con" elegidos, con de dónde salieron. */
  const [picked, setPicked] = useState<{ id: string; ref: SuggestionRef }[]>([]);

  useEffect(() => {
    const previous = document.activeElement as HTMLElement | null;
    dialogRef.current?.focus();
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

  const optionsById = useMemo(() => new Map(product.modifierGroups.flatMap((g) => g.options.map((o) => [o.id, { option: o, group: g }] as const))), [product]);
  const optionIds = Object.values(selected).flat();
  const unitPrice = toNumber(product.price) + optionIds.reduce((sum, id) => sum + toNumber(optionsById.get(id)?.option.priceAdjustment), 0);

  const problems = product.modifierGroups
    .map((g) => ({ g, count: selected[g.id]?.length ?? 0 }))
    .filter(({ g, count }) => count < g.minSelect)
    .map(({ g }) => g.id);

  // "Complétalo con": solo lo que se agrega sin elegir opciones (lo demás se ofrece en el carrito).
  const inCart = useMemo(() => new Set(cartState.lines.map((l) => l.productId)), [cartState.lines]);
  const pairs = useMemo(
    () => (byId ? pairsOf(product, byId, inCart).filter((p) => quickAddable(p.product)) : []),
    [byId, product, inCart],
  );
  const pairKey = pairs.map((p) => p.product.id).join(',');
  useEffect(() => {
    if (pairs.length) reportSeen(pairs.map((p) => ({ ref: p.ref, productId: p.product.id })));
    // Se avisa una vez por plato y por lo que se mostró.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [product.id, pairKey]);

  // "Hazlo combo": cotiza el carrito con este plato y lo elegido para ver si completa (o casi) un combo.
  const items = useMemo<OrderLineInput[]>(
    () => [
      ...toOrderLines(cartState),
      { productId: product.id, quantity, optionIds },
      ...picked.map((p) => ({ productId: p.id, quantity: 1, optionIds: [] })),
    ],
    // optionIds cambia de identidad en cada render: se compara por su contenido.
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [cartState, product.id, quantity, optionIds.join(','), picked],
  );
  const { quote } = useQuote(mode ?? 'PICKUP', items, !!byId && !!mode && canOrder && product.isAvailable && problems.length === 0);
  const hint = quote?.comboHints?.[0];
  const hintOptions = hint && byId
    ? hint.candidates
        .map((c) => byId.get(c.productId))
        .filter((p): p is MenuProduct => !!p && quickAddable(p) && !picked.some((x) => x.id === p.id))
        .slice(0, 3)
    : [];
  const applied = picked.length ? quote?.combosApplied?.[0] : undefined;
  useEffect(() => {
    if (hint && hintOptions.length) reportSeen(hintOptions.map((p) => ({ ref: { kind: 'combo', from: hint.promotionId }, productId: p.id })));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [hint?.promotionId, hintOptions.map((p) => p.id).join(',')]);

  const isPicked = (id: string) => picked.some((p) => p.id === id);
  const togglePick = (p: MenuProduct, ref: SuggestionRef) =>
    setPicked((prev) => (prev.some((x) => x.id === p.id) ? prev.filter((x) => x.id !== p.id) : [...prev, { id: p.id, ref }]));
  const pickedTotal = picked.reduce((s, x) => s + toNumber(byId?.get(x.id)?.price), 0);

  const toggle = (g: MenuModifierGroup, optionId: string) => {
    setSelected((prev) => {
      const current = prev[g.id] ?? [];
      if (g.selectionType === 'SINGLE') return { ...prev, [g.id]: current[0] === optionId && g.minSelect === 0 ? [] : [optionId] };
      if (current.includes(optionId)) return { ...prev, [g.id]: current.filter((id) => id !== optionId) };
      if (g.maxSelect && current.length >= g.maxSelect) return prev;
      return { ...prev, [g.id]: [...current, optionId] };
    });
  };

  const add = () => {
    if (problems.length) {
      setShowErrors(true);
      document.getElementById(`grupo-${problems[0]}`)?.scrollIntoView({ behavior: 'smooth', block: 'center' });
      return;
    }
    cart.add({
      productId: product.id,
      name: product.name,
      imageUrl: product.imageUrl,
      unitPrice,
      quantity,
      optionIds,
      optionLabels: optionIds.map((id) => optionsById.get(id)?.option.name ?? '').filter(Boolean),
      notes: notes.trim(),
      ...(suggestion ? { suggestion } : {}),
    });
    for (const x of picked) {
      const p = byId?.get(x.id);
      if (!p) continue;
      cart.add({ productId: p.id, name: p.name, imageUrl: p.imageUrl, unitPrice: toNumber(p.price), quantity: 1, optionIds: [], optionLabels: [], notes: '', suggestion: x.ref });
    }
    onAdded();
    onClose();
  };

  return (
    <div className="fade-in fixed inset-0 z-50 flex items-end justify-center bg-black/60 sm:items-center sm:p-6" onClick={onClose}>
      <div
        ref={dialogRef}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        tabIndex={-1}
        onClick={(e) => e.stopPropagation()}
        className="sheet-in relative flex max-h-[92dvh] w-full max-w-lg flex-col overflow-hidden rounded-t-[30px] bg-surface shadow-float outline-none sm:rounded-[30px]"
      >
        <button
          type="button"
          onClick={onClose}
          aria-label={t('Cerrar', 'Close')}
          className="press absolute top-3 right-3 z-10 flex size-11 cursor-pointer items-center justify-center rounded-full border border-line-strong bg-bg/80 text-ink backdrop-blur"
        >
          <X aria-hidden className="size-5" />
        </button>

        <div className="no-scrollbar flex-1 overflow-y-auto">
          {product.imageUrl ? (
            <div className="relative h-64 w-full bg-surface-2 sm:h-72">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img src={product.imageUrl} alt="" className="size-full object-cover" />
              <div className="absolute inset-0 bg-gradient-to-b from-transparent from-50% to-surface" />
            </div>
          ) : (
            <div className="h-14" />
          )}

          <div className="flex flex-col gap-5 px-5 pt-2 pb-6">
            <div className="flex flex-col gap-2">
              {badges.length ? (
                <div className="flex gap-1.5">
                  {badges.map((b) => (
                    <Pill key={b}>{b}</Pill>
                  ))}
                </div>
              ) : null}
              <h2 id={titleId} className="m-0 text-3xl leading-tight font-extrabold">
                {product.name}
              </h2>
              {product.description ? <p className="m-0 leading-relaxed text-soft">{product.description}</p> : null}
              <span className="font-heading text-xl font-bold">{money(product.price, currency)}</span>
              {product.tags?.length ? <span className="flex flex-wrap gap-1.5">{product.tags.map((tag) => <span key={tag} className="rounded-full bg-surface-3 px-2 py-0.5 text-[11.5px] font-bold text-soft">{tagLabel(tag, lang)}</span>)}</span> : null}
              {product.allergens.length ? <span className="text-xs text-muted">{t('Contiene', 'Contains')}: {product.allergens.map((a) => allergenLabel(a, lang)).join(', ')}</span> : null}
            </div>

            {product.modifierGroups.map((g) => {
              const rule = groupRule(g, lang);
              const count = selected[g.id]?.length ?? 0;
              const missing = showErrors && problems.includes(g.id);
              return (
                <fieldset key={g.id} id={`grupo-${g.id}`} className="m-0 flex scroll-mt-24 flex-col gap-2 border-0 p-0">
                  <legend className="mb-2 flex w-full items-center justify-between gap-3 p-0">
                    <span className="text-lg font-bold">{g.name}</span>
                    <span className={`rounded-full px-2.5 py-1 text-xs font-bold ${missing ? 'bg-danger text-white' : rule.required ? (count >= g.minSelect ? 'bg-success/15 text-success' : 'bg-surface-3 text-soft') : 'text-muted'}`}>
                      {rule.required && count >= g.minSelect ? t('Listo', 'Done') : rule.text}
                    </span>
                  </legend>
                  {g.options.map((o) => {
                    const on = selected[g.id]?.includes(o.id) ?? false;
                    const full = !on && g.selectionType === 'MULTIPLE' && !!g.maxSelect && count >= g.maxSelect;
                    const disabled = !o.isAvailable || full;
                    return (
                      <button
                        key={o.id}
                        type="button"
                        role={g.selectionType === 'SINGLE' ? 'radio' : 'checkbox'}
                        aria-checked={on}
                        disabled={disabled}
                        onClick={() => toggle(g, o.id)}
                        className={`press flex min-h-14 w-full cursor-pointer items-center gap-3 rounded-2xl border px-4 text-left ${on ? 'border-brand bg-brand-soft' : 'border-line bg-surface-2'}`}
                      >
                        <span
                          aria-hidden
                          className={`flex size-6 shrink-0 items-center justify-center border-2 ${g.selectionType === 'SINGLE' ? 'rounded-full' : 'rounded-lg'} ${on ? 'border-brand bg-brand text-on-brand' : 'border-line-strong'}`}
                        >
                          {on ? <Check className="size-4" strokeWidth={3} /> : null}
                        </span>
                        <span className="flex-1 font-semibold text-ink">{o.name}</span>
                        <span className="text-sm text-soft">
                          {!o.isAvailable ? t('Agotado', 'Sold out') : toNumber(o.priceAdjustment) ? `+${money(o.priceAdjustment, currency)}` : ''}
                        </span>
                      </button>
                    );
                  })}
                </fieldset>
              );
            })}

            {pairs.length ? (
              <section aria-labelledby={`${titleId}-pairs`} className="flex flex-col gap-2.5">
                <div className="flex items-baseline justify-between gap-3">
                  <h3 id={`${titleId}-pairs`} className="m-0 text-lg font-bold">{t('Complétalo con', 'Make it a meal')}</h3>
                  <span className="text-xs text-muted">{t('Opcional', 'Optional')}</span>
                </div>
                <div className="grid grid-cols-3 gap-2">
                  {pairs.map(({ product: p, ref }) => {
                    const on = isPicked(p.id);
                    return (
                      <button
                        key={p.id}
                        type="button"
                        aria-pressed={on}
                        onClick={() => togglePick(p, ref)}
                        className={`press relative flex cursor-pointer flex-col overflow-hidden rounded-2xl border p-0 pb-2.5 text-left ${on ? 'border-2 border-brand bg-brand-soft' : 'border-line bg-surface-2'}`}
                      >
                        <span className="block h-[74px] w-full bg-surface-3">
                          {p.imageUrl ? (
                            // eslint-disable-next-line @next/next/no-img-element
                            <img src={p.imageUrl} alt="" loading="lazy" className="size-full object-cover" />
                          ) : null}
                        </span>
                        <span aria-hidden className={`absolute top-2 right-2 flex size-[30px] items-center justify-center rounded-full ${on ? 'bg-brand text-on-brand' : 'bg-bg/80 text-ink'}`}>
                          {on ? <Check className="size-4" strokeWidth={3} /> : <Plus className="size-4" strokeWidth={3} />}
                        </span>
                        <span className="line-clamp-2 px-2.5 pt-2 text-[13.5px] leading-tight font-bold text-ink">{p.name}</span>
                        <span className="px-2.5 pt-0.5 text-[13px] text-soft">+{money(p.price, currency)}</span>
                      </button>
                    );
                  })}
                </div>
              </section>
            ) : null}

            {applied ? (
              <div role="status" className="rounded-2xl border border-dashed border-accent bg-accent/10 px-4 py-3 text-sm">
                <strong className="block">{t(`${applied.name} aplicado`, `${applied.name} applied`)}</strong>
                <span className="text-soft">{t(`Ahorras ${money(applied.amount, currency)}.`, `You save ${money(applied.amount, currency)}.`)}</span>
              </div>
            ) : hint && hintOptions.length ? (
              <div role="status" className="flex flex-col gap-2.5 rounded-2xl border border-dashed border-line-strong bg-surface-2 px-4 py-3 text-sm">
                <div>
                  <strong className="block">{t(`Te falta poco para el ${hint.name}`, `You're close to the ${hint.name}`)}</strong>
                  <span className="text-soft">
                    {t(
                      `Agrega ${hint.slotName ? hint.slotName.toLowerCase() : 'lo que falta'} y ahorras hasta ${money(hint.saving, currency)}.`,
                      `Add ${hint.slotName ? hint.slotName.toLowerCase() : 'the missing item'} and save up to ${money(hint.saving, currency)}.`,
                    )}
                  </span>
                </div>
                <div className="flex flex-wrap gap-2">
                  {hintOptions.map((p) => (
                    <button
                      key={p.id}
                      type="button"
                      onClick={() => togglePick(p, { kind: 'combo', from: hint.promotionId })}
                      className="press h-10 cursor-pointer rounded-full border border-line-strong bg-surface px-3.5 text-[13.5px] font-bold text-ink"
                    >
                      + {p.name} {money(p.price, currency)}
                    </button>
                  ))}
                </div>
              </div>
            ) : null}

            <label className="flex flex-col gap-2">
              <span className="text-lg font-bold">{t('Instrucciones especiales', 'Special instructions')}</span>
              <textarea
                value={notes}
                onChange={(e) => setNotes(e.target.value)}
                maxLength={200}
                rows={2}
                placeholder={t('Ej.: sin cebolla, salsa aparte', 'E.g. no onions, sauce on the side')}
                className="resize-none rounded-2xl border border-line bg-surface-2 px-4 py-3 text-ink placeholder:text-muted"
              />
            </label>
          </div>
        </div>

        <div className="flex items-center gap-3 border-t border-line bg-surface px-5 pt-4 pb-[max(1rem,env(safe-area-inset-bottom))]">
          <Stepper value={quantity} onChange={setQuantity} min={1} label={product.name} />
          <Button className="h-14 flex-1 text-base" onClick={add} disabled={!canOrder || !product.isAvailable}>
            {!product.isAvailable
              ? t('Agotado', 'Sold out')
              : !canOrder
                ? t('Pedidos cerrados', 'Ordering closed')
                : `${picked.length ? t(`Agregar ${picked.length + 1}`, `Add ${picked.length + 1}`) : t('Agregar', 'Add')} · ${money(unitPrice * quantity + pickedTotal, currency)}`}
          </Button>
        </div>
      </div>
    </div>
  );
}
