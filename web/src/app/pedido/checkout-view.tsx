'use client';

import { CalendarClock, Check, ChevronLeft, CreditCard, MapPin, Store, TicketPercent, Wallet, X, Zap } from 'lucide-react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useEffect, useMemo, useRef, useState } from 'react';
import { useLang, useT } from '@/components/i18n';
import { SuccessMark, SwipeButton } from '@/components/swipe-button';
import { Button, Notice } from '@/components/ui';
import { account, pendingCoupon, useAccount, type LoyaltyReward } from '@/lib/account';
import { api, ApiError } from '@/lib/api';
import { cart, cartCount, saveCustomer, saveLastOrder, toOrderLines, useCart, useCustomer, type CustomerInfo } from '@/lib/cart';
import { money, round2, toNumber } from '@/lib/format';
import { prettyTime } from '@/lib/hours';
import type { Lang } from '@/lib/i18n';
import type { CreatedOrder, FulfillmentType, OnlineConfig, ScheduleSlots } from '@/lib/types';
import { hasModule } from '@/lib/types';
import { useQuote } from '@/lib/use-quote';
import { CartLines, TotalsSummary } from '../cart-panel';
import { ModeToggle, modeInfo, orderingState } from '../menu-view';
import { StripePay } from './stripe-pay';

type Pay = 'card' | 'pay_at_pickup';
type Step = 1 | 2 | 3;
type Tip = { kind: 'percent'; value: number } | { kind: 'custom'; value: string } | { kind: 'none' };

const PHONE = /^[0-9+()\-.\s]{7,20}$/;
const ZIP = /^\d{5}(-\d{4})?$/;
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

const newRequestId = () =>
  typeof crypto !== 'undefined' && 'randomUUID' in crypto ? crypto.randomUUID().replace(/-/g, '') : `${Date.now()}${Math.random().toString(36).slice(2)}`;

function Field({
  label,
  error,
  hint,
  className = '',
  ...input
}: React.InputHTMLAttributes<HTMLInputElement> & { label: string; error?: string; hint?: string }) {
  const id = input.id ?? input.name;
  return (
    <label htmlFor={id} className={`flex flex-col gap-1.5 ${className}`}>
      <span className="text-sm font-semibold text-soft">{label}</span>
      <input
        {...input}
        id={id}
        aria-invalid={!!error}
        aria-describedby={error ? `${id}-error` : undefined}
        className={`h-13 min-h-12 rounded-2xl border bg-surface-2 px-4 text-base text-ink placeholder:text-muted ${error ? 'border-danger' : 'border-line'}`}
      />
      {error ? (
        <span id={`${id}-error`} className="text-sm text-danger">
          {error}
        </span>
      ) : hint ? (
        <span className="text-xs text-muted">{hint}</span>
      ) : null}
    </label>
  );
}

/** "Hoy", "Mañana" o "vie, 27 nov" para un día AAAA-MM-DD del restaurante. */
function dayLabel(day: string, timezone: string, lang: Lang) {
  const today = new Intl.DateTimeFormat('en-CA', { timeZone: timezone }).format(new Date());
  const next = new Date(`${today}T12:00:00Z`);
  next.setUTCDate(next.getUTCDate() + 1);
  if (day === today) return lang === 'en' ? 'Today' : 'Hoy';
  if (day === next.toISOString().slice(0, 10)) return lang === 'en' ? 'Tomorrow' : 'Mañana';
  return new Intl.DateTimeFormat(lang === 'en' ? 'en-US' : 'es-US', { weekday: 'short', day: 'numeric', month: 'short', timeZone: 'UTC' }).format(
    new Date(`${day}T12:00:00Z`),
  );
}

/** Pantalla de "¡Pedido confirmado!" que aparece al terminar, antes del seguimiento. */
function OrderPlaced({ number, scheduled, onTrack }: { number: number; scheduled: boolean; onTrack: () => void }) {
  const t = useT();
  return (
    <main className="fade-in fixed inset-0 z-50 flex items-end justify-center bg-gradient-to-b from-brand/30 via-bg to-bg sm:items-center sm:p-6">
      <section
        role="dialog"
        aria-modal="true"
        aria-labelledby="placed-title"
        className="sheet-in w-full max-w-md rounded-t-[34px] border border-line bg-surface px-6 pt-10 pb-8 text-center shadow-float sm:rounded-[34px]"
      >
        <div className="flex justify-center">
          <SuccessMark />
        </div>
        <h1 id="placed-title" className="m-0 mt-7 text-3xl font-extrabold">
          {scheduled ? t('¡Pedido programado!', 'Order scheduled!') : t('¡Pedido confirmado!', 'Order confirmed!')}
        </h1>
        <p className="m-0 mt-2 text-[15px] leading-relaxed text-soft">
          {scheduled
            ? t(`Tu pedido #${number} quedó programado. Lo empezamos a preparar a tiempo.`, `Your order #${number} is scheduled. We will start cooking right on time.`)
            : t(`Tu pedido #${number} fue confirmado y ya está en la cocina.`, `Your order #${number} is confirmed and already in the kitchen.`)}
        </p>
        <div className="mt-8 flex flex-col gap-3">
          <button type="button" autoFocus onClick={onTrack} className="press h-14 cursor-pointer rounded-full border-0 bg-brand text-base font-bold text-on-brand">
            {t('Seguir mi pedido', 'Track my order')}
          </button>
          <Link href="/menu" className="press flex h-14 items-center justify-center rounded-full bg-surface-2 text-base font-bold text-ink no-underline">
            {t('Volver al menú', 'Back to the menu')}
          </Link>
        </div>
      </section>
    </main>
  );
}

function Section({ title, children, id }: { title: string; children: React.ReactNode; id?: string }) {
  return (
    <section id={id} className="flex scroll-mt-6 flex-col gap-4 rounded-[26px] border border-line bg-surface p-5">
      <h2 className="m-0 text-xl font-bold">{title}</h2>
      {children}
    </section>
  );
}

export function CheckoutView({ config }: { config: OnlineConfig }) {
  const router = useRouter();
  const state = useCart();
  const saved = useCustomer();
  const currency = config.currency;
  const lang = useLang();
  const t = useT();
  const { modes, canOrder, reason, scheduleOnly } = orderingState(config, lang);
  const mode: FulfillmentType = modes.includes(state.mode) ? state.mode : (modes[0] ?? 'PICKUP');
  const delivery = mode === 'DELIVERY';

  const { token, profile } = useAccount();
  const [draft, setDraft] = useState<Partial<CustomerInfo>>({});
  const [saveAddress, setSaveAddress] = useState(true);
  const fromAccount: Partial<CustomerInfo> = profile
    ? { name: profile.name || saved.name, phone: profile.phone ?? saved.phone, email: profile.email ?? saved.email }
    : {};
  const info: CustomerInfo = { ...saved, ...fromAccount, ...draft };
  const signedIn = !!token && !!profile;
  const knownAddress = profile?.addresses.some(
    (a) => a.street.toLowerCase() === info.street.trim().toLowerCase() && a.zipCode === info.zipCode.trim(),
  );
  const set = (field: keyof CustomerInfo) => (e: React.ChangeEvent<HTMLInputElement>) => setDraft((d) => ({ ...d, [field]: e.target.value }));
  const [notes, setNotes] = useState('');
  const [tipChoice, setTipChoice] = useState<Tip | null>(null);
  const [payChoice, setPayChoice] = useState<Pay | null>(null);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [submitError, setSubmitError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);
  const [created, setCreated] = useState<CreatedOrder | null>(null);
  const [leaving, setLeaving] = useState(false);
  const [placed, setPlaced] = useState<{ code: string; number: number; scheduled: boolean } | null>(null);
  const requestRef = useRef<{ key: string; id: string } | null>(null);
  const [step, setStep] = useState<Step>(1);
  const [reached, setReached] = useState<Step>(1);

  // ¿Para cuándo? Lo antes posible o programado (cerrado: solo programado).
  const canSchedule = !!config.scheduling?.enabled;
  const [whenChoice, setWhen] = useState<'asap' | 'later' | null>(null);
  const when: 'asap' | 'later' = scheduleOnly ? 'later' : (whenChoice ?? 'asap');
  const [slots, setSlots] = useState<ScheduleSlots | null>(null);
  const [slotDay, setSlotDay] = useState<string | null>(null);
  const [slotAt, setSlotAt] = useState<string | null>(null);
  useEffect(() => {
    if (!canSchedule || !canOrder) return;
    let cancelled = false;
    api
      .slots(mode)
      .then((s) => !cancelled && setSlots(s))
      .catch(() => !cancelled && setSlots({ enabled: false, asap: config.isOpenNow, days: [] }));
    return () => {
      cancelled = true;
    };
  }, [mode, canSchedule, canOrder, config.isOpenNow]);
  const scheduled = canSchedule && when === 'later';
  const days = slots?.days ?? [];
  const slotDayView = days.find((d) => d.day === slotDay) ?? days[0] ?? null;
  const slot = slotDayView?.times.find((x) => x.at === slotAt) ?? null;
  const whenLabel = slotDayView && slot ? `${dayLabel(slotDayView.day, config.timezone, lang)} · ${prettyTime(slot.time, lang)}` : '';

  const items = useMemo(() => toOrderLines(state), [state]);
  const [couponOpen, setCouponOpen] = useState(false);
  const [couponInput, setCouponInput] = useState('');
  const [typedCode, setCouponCode] = useState('');
  // Un premio elegido en Mi cuenta ("Usar") llega ya puesto.
  const pending = pendingCoupon.use();
  const couponCode = typedCode || pending.code;
  const { quote, error: quoteError } = useQuote(mode, items, canOrder, { couponCode, phone: info.phone, customerToken: signedIn ? token : undefined });
  const couponOk = !!couponCode && !!quote?.coupon;
  const [rewards, setRewards] = useState<LoyaltyReward[]>([]);
  useEffect(() => {
    if (!signedIn) return;
    let cancelled = false;
    account
      .loyalty()
      .then((d) => !cancelled && setRewards(d.rewards))
      .catch(() => undefined);
    return () => {
      cancelled = true;
    };
  }, [signedIn]);

  // Propina: sugerida en delivery, opcional en pickup.
  const presets = config.tipPresets.length ? config.tipPresets : [15, 18, 20];
  const tip: Tip = tipChoice ?? (delivery ? { kind: 'percent', value: presets[Math.floor(presets.length / 2)] } : { kind: 'none' });
  const tipBase = quote ? toNumber(quote.totals.subtotal) - toNumber(quote.totals.discountTotal) : 0;
  const tipAmount = tip.kind === 'percent' ? round2((tipBase * tip.value) / 100) : tip.kind === 'custom' ? Math.max(0, round2(toNumber(tip.value))) : 0;

  // Pago: con tarjeta si Stripe está activo; delivery siempre con tarjeta.
  const payOptions: Pay[] = [...(config.payments.card ? (['card'] as Pay[]) : []), ...(!delivery && config.payments.payAtPickup ? (['pay_at_pickup'] as Pay[]) : [])];
  const pay: Pay | null = payChoice && payOptions.includes(payChoice) ? payChoice : (payOptions[0] ?? null);
  const total = quote ? toNumber(quote.totals.total) + tipAmount : 0;

  if (leaving) {
    return (
      <main className="flex min-h-dvh items-center justify-center text-soft" aria-live="polite">
        {t('Abriendo tu pedido…', 'Opening your order…')}
      </main>
    );
  }

  if (placed) {
    return (
      <OrderPlaced
        number={placed.number}
        scheduled={placed.scheduled}
        onTrack={() => {
          setLeaving(true);
          router.push(`/pedido/${placed.code}`);
        }}
      />
    );
  }

  if (cartCount(state) === 0 && !created) {
    return (
      <main className="mx-auto flex min-h-dvh max-w-md flex-col items-center justify-center gap-5 px-6 text-center">
        <h1 className="m-0 text-3xl font-extrabold">{t('Tu pedido está vacío', 'Your order is empty')}</h1>
        <p className="m-0 text-soft">{t('Elige algo rico del menú y vuelve aquí para pagar.', 'Pick something tasty from the menu and come back here to pay.')}</p>
        <Link href="/menu" className="press rounded-full bg-brand px-6 py-3 font-bold text-on-brand no-underline">
          {t('Ver el menú', 'See the menu')}
        </Link>
      </main>
    );
  }

  // Pasos: 1 tus datos · 2 entrega · 3 pago. Se puede volver a un paso ya visto.
  const detailErrors = () => {
    const e: Record<string, string> = {};
    if (info.name.trim().length < 2) e.name = t('Escribe tu nombre', 'Enter your name');
    if (!PHONE.test(info.phone.trim())) e.phone = t('Escribe un teléfono válido', 'Enter a valid phone number');
    if (info.email.trim() && !EMAIL.test(info.email.trim())) e.email = t('Revisa el email', 'Check the email');
    return e;
  };
  const deliveryErrors = () => {
    const e: Record<string, string> = {};
    if (delivery) {
      if (info.street.trim().length < 3) e.street = t('Escribe la dirección', 'Enter the address');
      if (info.city.trim().length < 2) e.city = t('Escribe la ciudad', 'Enter the city');
      if (info.state.trim().length < 2) e.state = t('Escribe el estado', 'Enter the state');
      if (!ZIP.test(info.zipCode.trim())) e.zipCode = t('Código postal de 5 dígitos', '5-digit ZIP code');
    }
    if (scheduled && !slot) e.slot = t('Elige el día y la hora de tu pedido', 'Choose the day and time for your order');
    return e;
  };
  const show = (e: Record<string, string>, to: Step) => {
    setErrors(e);
    const first = Object.keys(e)[0];
    if (!first) return true;
    setStep(to);
    setTimeout(() => document.getElementById(first)?.focus(), 30);
    return false;
  };
  const next = () => {
    if (step === 1 && !show(detailErrors(), 1)) return;
    if (step === 2 && !show(deliveryErrors(), 2)) return;
    const to = (step + 1) as Step;
    setStep(to);
    setReached((r) => (to > r ? to : r));
    window.scrollTo({ top: 0, behavior: 'smooth' });
  };

  const submit = async () => {
    setSubmitError(null);
    if (!show(detailErrors(), 1) || !show(deliveryErrors(), 2) || !quote || !pay) return;
    const clean: CustomerInfo = Object.fromEntries(Object.entries(info).map(([k, v]) => [k, String(v).trim()])) as unknown as CustomerInfo;
    const body = {
      fulfillmentType: mode,
      paymentMethod: pay,
      items,
      tipAmount: tipAmount || undefined,
      notes: notes.trim() || undefined,
      customer: { name: clean.name, phone: clean.phone, ...(clean.email ? { email: clean.email } : {}) },
      ...(delivery
        ? { deliveryAddress: { street: clean.street, city: clean.city, state: clean.state.toUpperCase(), zipCode: clean.zipCode, ...(clean.instructions ? { instructions: clean.instructions } : {}) } }
        : {}),
      ...(delivery && signedIn && saveAddress && !knownAddress ? { saveAddress: true } : {}),
      ...(couponOk ? { couponCode } : {}),
      ...(scheduled && slot ? { scheduledFor: slot.at } : {}),
    };
    // Mismo pedido → misma clave (tocar dos veces no duplica); pedido distinto → clave nueva.
    const key = JSON.stringify(body);
    if (requestRef.current?.key !== key) requestRef.current = { key, id: newRequestId() };
    setSubmitting(true);
    try {
      const result = await api.createOrder({ ...body, clientRequestId: requestRef.current.id }, signedIn ? token : undefined);
      saveCustomer(clean);
      saveLastOrder({ code: result.order.publicCode, number: result.order.number, placedAt: new Date().toISOString() });
      if (result.payment) {
        setCreated(result);
        setTimeout(() => document.getElementById('pago')?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 50);
      } else {
        finish(result.order.publicCode, result.order.number);
      }
    } catch (e) {
      setSubmitError(e instanceof ApiError ? e.message : t('No pudimos enviar tu pedido. Intenta de nuevo.', 'We could not send your order. Please try again.'));
    } finally {
      setSubmitting(false);
    }
  };

  const finish = (code: string, number: number) => {
    cart.clear();
    pendingCoupon.clear();
    setPlaced({ code, number, scheduled });
    router.prefetch(`/pedido/${code}`);
  };

  const paid = async () => {
    if (!created) return;
    try {
      await api.confirmPayment(created.order.publicCode);
    } catch {
      // El webhook de Stripe también lo confirma; el seguimiento lo mostrará.
    }
    finish(created.order.publicCode, created.order.number);
  };

  const locked = !!created;
  const publishableKey = created?.payment?.publishableKey ?? config.payments.publishableKey;
  const steps: { n: Step; label: string }[] = [
    { n: 1, label: t('Tus datos', 'Your details') },
    { n: 2, label: delivery ? t('Entrega', 'Delivery') : t('Recoger', 'Pickup') },
    { n: 3, label: t('Pago', 'Payment') },
  ];
  const continueButton = (label: string) => (
    <div className="flex flex-wrap items-center justify-between gap-3 pt-1">
      {step > 1 ? (
        <Button type="button" tone="ghost" className="h-[52px]" onClick={() => setStep((step - 1) as Step)}>
          {t('Atrás', 'Back')}
        </Button>
      ) : (
        <span />
      )}
      <Button type="button" className="h-[52px] px-7 text-base" onClick={next}>
        {label}
      </Button>
    </div>
  );

  return (
    <div className="mx-auto w-full max-w-6xl px-4 pb-16 sm:px-6">
      <header className="flex items-center gap-3 py-4">
        <Link href="/menu" aria-label={t('Seguir pidiendo', 'Keep ordering')} className="press flex h-11 items-center gap-1.5 rounded-full border border-line-strong bg-surface pr-4 pl-3 text-sm font-bold text-ink no-underline">
          <ChevronLeft aria-hidden className="size-5" /> <span className="hidden sm:inline">{t('Seguir pidiendo', 'Keep ordering')}</span>
        </Link>
        <h1 className="m-0 flex-1 text-center text-2xl font-extrabold sm:text-3xl">{t('Finalizar pedido', 'Checkout')}</h1>
        <span className="hidden w-[150px] sm:block" />
      </header>

      <div className="grid gap-5 lg:grid-cols-[minmax(0,1fr)_400px] lg:items-start lg:gap-8">
        <div className="flex min-w-0 flex-col gap-5">
          {reason ? <Notice tone="accent">{reason}</Notice> : null}

          <ol aria-label={t('Pasos del pedido', 'Checkout steps')} className="m-0 grid list-none grid-cols-3 gap-2.5 p-0">
            {steps.map((s) => {
              const now = s.n === step;
              const done = s.n < step || (s.n <= reached && s.n !== step);
              const can = !locked && s.n <= reached && s.n !== step;
              return (
                <li key={s.n}>
                  <button
                    type="button"
                    disabled={!can}
                    aria-current={now ? 'step' : undefined}
                    onClick={() => setStep(s.n)}
                    className={`flex w-full cursor-pointer flex-col items-start gap-2 border-0 bg-transparent p-0 text-left disabled:cursor-default ${now || done ? 'text-ink' : 'text-muted'}`}
                  >
                    <span className={`h-1.5 w-full rounded-full ${now || done ? 'bg-brand' : 'bg-surface-3'}`} />
                    <span className="flex items-center gap-2 text-sm font-extrabold sm:text-[15px]">
                      <span className={`flex size-6 items-center justify-center rounded-full text-xs ${now || done ? 'bg-brand text-on-brand' : 'bg-surface-3 text-muted'}`}>
                        {done && !now ? <Check aria-hidden className="size-3.5" strokeWidth={3} /> : s.n}
                      </span>
                      {s.label}
                    </span>
                  </button>
                </li>
              );
            })}
          </ol>

          {step === 1 ? (
            <Section title={t('¿A nombre de quién?', 'Who is it for?')} id="datos">
              {!signedIn ? (
                !hasModule(config, 'customers') ? null : <div className="flex flex-wrap items-center justify-between gap-3 rounded-2xl bg-surface-2 px-4 py-3">
                  <span className="text-sm text-soft">{t('¿Tienes cuenta? Entra para usar tus datos, tus direcciones y tus puntos.', 'Have an account? Sign in to use your details, addresses and points.')}</span>
                  <Link href="/mi-cuenta?volver=/pedido" className="press flex h-10 items-center rounded-full bg-ink px-4 text-sm font-bold text-bg no-underline">
                    {t('Entrar', 'Sign in')}
                  </Link>
                </div>
              ) : (
                <p className="m-0 text-sm text-soft">{t('Tomamos tus datos de tu cuenta. Puedes cambiarlos solo para este pedido.', 'We filled in your account details. You can change them for this order.')}</p>
              )}
              <div className="grid gap-4 sm:grid-cols-2">
                <Field label={t('Nombre', 'Name')} name="name" autoComplete="name" value={info.name} onChange={set('name')} error={errors.name} />
                <Field label={t('Teléfono', 'Phone')} name="phone" type="tel" autoComplete="tel" inputMode="tel" value={info.phone} onChange={set('phone')} error={errors.phone} hint={t('Te avisamos si hay algún cambio', 'We will let you know if anything changes')} />
                <Field label={t('Email (opcional)', 'Email (optional)')} name="email" type="email" autoComplete="email" value={info.email} onChange={set('email')} error={errors.email} hint={t('Para enviarte el recibo', 'To send you the receipt')} className="sm:col-span-2" />
              </div>
              {continueButton(delivery ? t('Continuar a la entrega', 'Continue to delivery') : t('Continuar', 'Continue'))}
            </Section>
          ) : null}

          {step === 2 ? (
            <>
              <Section title={t('¿Cómo lo quieres?', 'How do you want it?')}>
                <ModeToggle modes={modes} mode={mode} />
                <p className="m-0 text-sm text-soft">{modeInfo(config, mode, lang)}</p>
                {!delivery && config.address.line ? (
                  <p className="m-0 text-sm text-soft">
                    {t('Recoges en', 'Pick up at')} <span className="font-semibold text-ink">{[config.address.line, config.address.city].filter(Boolean).join(', ')}</span>
                  </p>
                ) : null}
                {delivery ? (
                  <>
                    {profile?.addresses.length ? (
                      <div role="radiogroup" aria-label={t('Direcciones guardadas', 'Saved addresses')} className="flex flex-wrap gap-2">
                        {profile.addresses.map((a) => {
                          const on = a.street.toLowerCase() === info.street.trim().toLowerCase() && a.zipCode === info.zipCode.trim();
                          return (
                            <button
                              key={a.id}
                              type="button"
                              role="radio"
                              aria-checked={on}
                              onClick={() => setDraft((d) => ({ ...d, street: a.street, city: a.city, state: a.state, zipCode: a.zipCode, instructions: a.instructions ?? '' }))}
                              className={`press flex cursor-pointer items-center gap-2 rounded-full border px-4 py-2 text-sm font-bold ${on ? 'border-brand bg-brand-soft text-ink' : 'border-line bg-surface-2 text-soft'}`}
                            >
                              <MapPin aria-hidden className="size-4" /> {a.label ?? a.street}
                            </button>
                          );
                        })}
                      </div>
                    ) : null}
                    <div className="grid gap-4 sm:grid-cols-6">
                      <Field label={t('Dirección', 'Street address')} name="street" autoComplete="address-line1" value={info.street} onChange={set('street')} error={errors.street} placeholder="123 Main St, Apt 4" className="sm:col-span-6" />
                      <Field label={t('Ciudad', 'City')} name="city" autoComplete="address-level2" value={info.city} onChange={set('city')} error={errors.city} className="sm:col-span-3" />
                      <Field label={t('Estado', 'State')} name="state" autoComplete="address-level1" value={info.state} onChange={set('state')} error={errors.state} placeholder="FL" maxLength={50} className="sm:col-span-1" />
                      <Field label={t('Código postal', 'ZIP code')} name="zipCode" autoComplete="postal-code" inputMode="numeric" value={info.zipCode} onChange={set('zipCode')} error={errors.zipCode} className="sm:col-span-2" />
                      <Field label={t('Instrucciones para el repartidor (opcional)', 'Instructions for the driver (optional)')} name="instructions" value={info.instructions} onChange={set('instructions')} placeholder={t('Portón azul, timbre 2', 'Blue gate, buzzer 2')} maxLength={300} className="sm:col-span-6" />
                    </div>
                    {signedIn && !knownAddress ? (
                      <label className="flex cursor-pointer items-center gap-3 text-sm text-soft">
                        <input type="checkbox" checked={saveAddress} onChange={(e) => setSaveAddress(e.target.checked)} className="size-5 accent-[var(--brand)]" />
                        {t('Guardar esta dirección en mi cuenta', 'Save this address to my account')}
                      </label>
                    ) : null}
                  </>
                ) : null}
              </Section>

              {canSchedule ? (
                <Section title={t('¿Para cuándo?', 'When?')}>
                  <div role="radiogroup" aria-label={t('Para cuándo', 'When')} className="grid grid-cols-2 gap-2">
                    {(
                      [
                        { id: 'asap', icon: Zap, label: t('Lo antes posible', 'As soon as possible'), sub: scheduleOnly ? t('Estamos cerrados ahora', 'We are closed now') : modeInfo(config, mode, lang).split('·')[1]?.trim() ?? '' },
                        { id: 'later', icon: CalendarClock, label: t('Programar', 'Schedule'), sub: t(`Hasta ${config.scheduling?.maxDays ?? 7} días antes`, `Up to ${config.scheduling?.maxDays ?? 7} days ahead`) },
                      ] as const
                    ).map((o) => {
                      const on = when === o.id;
                      const off = o.id === 'asap' && scheduleOnly;
                      const OptionIcon = o.icon;
                      return (
                        <button
                          key={o.id}
                          type="button"
                          role="radio"
                          aria-checked={on}
                          disabled={off}
                          onClick={() => setWhen(o.id)}
                          className={`press flex min-h-16 cursor-pointer items-center gap-3 rounded-2xl border px-4 text-left disabled:cursor-not-allowed disabled:opacity-50 ${on ? 'border-brand bg-brand-soft' : 'border-line bg-surface-2'}`}
                        >
                          <OptionIcon aria-hidden className="size-5 shrink-0 text-accent-text" />
                          <span className="flex flex-col">
                            <span className="font-bold text-ink">{o.label}</span>
                            <span className="text-xs text-muted">{o.sub}</span>
                          </span>
                        </button>
                      );
                    })}
                  </div>
                  {scheduled ? (
                    days.length === 0 ? (
                      <Notice tone="accent">{slots ? t('No hay horas disponibles en los próximos días.', 'There are no times available in the next few days.') : t('Buscando horas…', 'Loading times…')}</Notice>
                    ) : (
                      <>
                        <div role="radiogroup" aria-label={t('Día', 'Day')} className="no-scrollbar -mx-1 flex gap-2 overflow-x-auto px-1">
                          {days.map((d) => {
                            const on = d.day === slotDayView?.day;
                            return (
                              <button
                                key={d.day}
                                type="button"
                                role="radio"
                                aria-checked={on}
                                onClick={() => {
                                  setSlotDay(d.day);
                                  setSlotAt(null);
                                }}
                                className={`press shrink-0 cursor-pointer rounded-full border px-4 py-2 text-sm font-bold capitalize ${on ? 'border-brand bg-brand-soft text-ink' : 'border-line bg-surface-2 text-soft'}`}
                              >
                                {dayLabel(d.day, config.timezone, lang)}
                              </button>
                            );
                          })}
                        </div>
                        <label htmlFor="slot" className="flex flex-col gap-1.5">
                          <span className="text-sm font-semibold text-soft">{t('Hora', 'Time')}</span>
                          <select id="slot" value={slot?.at ?? ''} onChange={(e) => setSlotAt(e.target.value)} aria-invalid={!!errors.slot} className="h-13 min-h-12 rounded-2xl border border-line bg-surface-2 px-4 text-base text-ink">
                            <option value="" disabled>
                              {t('Elige la hora', 'Choose a time')}
                            </option>
                            {slotDayView?.times.map((x) => (
                              <option key={x.at} value={x.at}>
                                {prettyTime(x.time, lang)}
                              </option>
                            ))}
                          </select>
                        </label>
                        {errors.slot && !slot ? <span className="text-sm text-danger">{errors.slot}</span> : null}
                        {slot ? (
                          <p className="m-0 text-sm text-soft">
                            {delivery ? t('Te lo llevamos:', 'We deliver it:') : t('Lo tendremos listo para recoger:', 'Ready for pickup:')} <span className="font-semibold text-ink capitalize">{whenLabel}</span>
                          </p>
                        ) : null}
                      </>
                    )
                  ) : null}
                </Section>
              ) : null}

              <Section title={t('Nota para la cocina', 'Note for the kitchen')}>
                <textarea
                  value={notes}
                  onChange={(e) => setNotes(e.target.value)}
                  maxLength={500}
                  rows={2}
                  placeholder={t('Opcional: alergias, cubiertos, etc.', 'Optional: allergies, utensils, etc.')}
                  className="resize-none rounded-2xl border border-line bg-surface-2 px-4 py-3 text-base text-ink placeholder:text-muted"
                />
                {continueButton(t('Continuar al pago', 'Continue to payment'))}
              </Section>
            </>
          ) : null}

          {step === 3 ? (
            <>
              {!locked ? (
                <Section title={t('Propina para el equipo', 'Tip for the team')}>
                  <div role="radiogroup" aria-label={t('Propina', 'Tip')} className="grid grid-cols-3 gap-2 sm:grid-cols-5">
                    {[
                      ...presets.map((p) => ({ id: `p${p}`, label: `${p}%`, sub: money(round2((tipBase * p) / 100), currency), choice: { kind: 'percent', value: p } as Tip })),
                      { id: 'custom', label: t('Otra', 'Other'), sub: t('monto', 'amount'), choice: { kind: 'custom', value: tip.kind === 'custom' ? tip.value : '' } as Tip },
                      { id: 'none', label: t('Sin', 'No'), sub: t('propina', 'tip'), choice: { kind: 'none' } as Tip },
                    ].map((o) => {
                      const on = o.choice.kind === tip.kind && (o.choice.kind !== 'percent' || (tip.kind === 'percent' && o.choice.value === tip.value));
                      return (
                        <button
                          key={o.id}
                          type="button"
                          role="radio"
                          aria-checked={on}
                          onClick={() => setTipChoice(o.choice)}
                          className={`press flex h-16 cursor-pointer flex-col items-center justify-center rounded-2xl border ${on ? 'border-brand bg-brand-soft text-ink' : 'border-line bg-surface-2 text-soft'}`}
                        >
                          <span className="font-bold text-ink">{o.label}</span>
                          <span className="text-xs">{o.sub}</span>
                        </button>
                      );
                    })}
                  </div>
                  {tip.kind === 'custom' ? (
                    <Field label={t('Monto de propina', 'Tip amount')} name="tip" inputMode="decimal" value={tip.value} onChange={(e) => setTipChoice({ kind: 'custom', value: e.target.value.replace(/[^0-9.]/g, '') })} placeholder="0.00" />
                  ) : null}
                  <p className="m-0 text-xs text-muted">{delivery ? t('El 100 % de la propina es para quien te lleva el pedido.', '100% of the tip goes to your driver.') : t('El 100 % de la propina es para el equipo.', '100% of the tip goes to the team.')}</p>
                </Section>
              ) : null}

              <Section title={t('Forma de pago', 'Payment method')} id="pago">
                {!locked ? (
                  payOptions.length ? (
                    <div role="radiogroup" aria-label={t('Forma de pago', 'Payment method')} className="flex flex-col gap-2">
                      {payOptions.map((p) => {
                        const on = p === pay;
                        return (
                          <button
                            key={p}
                            type="button"
                            role="radio"
                            aria-checked={on}
                            onClick={() => setPayChoice(p)}
                            className={`press flex min-h-16 cursor-pointer items-center gap-3 rounded-2xl border px-4 text-left ${on ? 'border-brand bg-brand-soft' : 'border-line bg-surface-2'}`}
                          >
                            <span className="flex size-11 shrink-0 items-center justify-center rounded-2xl bg-surface-3">
                              {p === 'card' ? <CreditCard aria-hidden className="size-5 text-accent-text" /> : <Wallet aria-hidden className="size-5 text-accent-text" />}
                            </span>
                            <span className="flex flex-1 flex-col">
                              <span className="font-bold text-ink">{p === 'card' ? t('Pagar ahora', 'Pay now') : t('Pagar al recoger', 'Pay at pickup')}</span>
                              <span className="text-xs text-muted">{p === 'card' ? t('Tarjeta, Apple Pay o Google Pay', 'Card, Apple Pay or Google Pay') : t('En efectivo o tarjeta en el local', 'Cash or card at the restaurant')}</span>
                            </span>
                            {on ? (
                              <span aria-hidden className="flex size-6 shrink-0 items-center justify-center rounded-full bg-brand text-on-brand">
                                <Check className="size-4" strokeWidth={3} />
                              </span>
                            ) : (
                              <span aria-hidden className="size-6 shrink-0 rounded-full border-2 border-line-strong" />
                            )}
                          </button>
                        );
                      })}
                    </div>
                  ) : (
                    <Notice tone="accent">{delivery ? t('El delivery se paga en línea y el pago con tarjeta aún no está activo. Elige Pickup.', 'Delivery is paid online and card payments are not active yet. Choose Pickup.') : t('No hay formas de pago disponibles.', 'No payment methods available.')}</Notice>
                  )
                ) : null}

                {!locked && hasModule(config, 'coupons') ? (
                  couponOk ? (
                    <div className="flex items-center gap-2 rounded-2xl bg-success/10 px-4 py-3 text-sm font-semibold text-success">
                      <TicketPercent aria-hidden className="size-4" />
                      <span className="flex-1">
                        {t('Cupón', 'Coupon')} {quote!.coupon!.code}
                      </span>
                      <button
                        type="button"
                        aria-label={t('Quitar cupón', 'Remove coupon')}
                        onClick={() => {
                          setCouponCode('');
                          setCouponInput('');
                          pendingCoupon.clear();
                        }}
                        className="press flex size-8 cursor-pointer items-center justify-center rounded-full border-0 bg-transparent text-success"
                      >
                        <X aria-hidden className="size-4" />
                      </button>
                    </div>
                  ) : couponOpen || couponCode ? (
                    <form
                      className="flex flex-col gap-2"
                      onSubmit={(e) => {
                        e.preventDefault();
                        setCouponCode(couponInput.trim());
                      }}
                    >
                      <div className="flex gap-2">
                        <input
                          value={couponInput}
                          onChange={(e) => setCouponInput(e.target.value.toUpperCase())}
                          aria-label={t('Código del cupón', 'Coupon code')}
                          placeholder={t('Código del cupón', 'Coupon code')}
                          autoCapitalize="characters"
                          autoComplete="off"
                          maxLength={30}
                          className="h-12 min-w-0 flex-1 rounded-2xl border border-line bg-surface-2 px-4 font-semibold tracking-wider text-ink uppercase placeholder:font-normal placeholder:tracking-normal placeholder:normal-case placeholder:text-muted"
                        />
                        <Button type="submit" tone="ink" className="h-12" disabled={couponInput.trim().length < 3}>
                          {t('Aplicar', 'Apply')}
                        </Button>
                      </div>
                      {couponCode && quote?.couponError ? <span className="text-sm text-danger">{quote.couponError}</span> : null}
                    </form>
                  ) : (
                    <div className="flex flex-col gap-2">
                      {rewards.map((r) => (
                        <button
                          key={r.code}
                          type="button"
                          onClick={() => {
                            setCouponInput(r.code);
                            setCouponCode(r.code);
                          }}
                          className="press flex cursor-pointer items-center gap-2 rounded-2xl border border-brand/40 bg-brand-soft px-4 py-3 text-left text-sm font-bold text-ink"
                        >
                          <TicketPercent aria-hidden className="size-4 text-brand-text" />
                          <span className="flex-1">
                            {t('Usar mi premio', 'Use my reward')} {r.type === 'AMOUNT' && r.value ? money(r.value, currency) : ''} · {r.code}
                          </span>
                        </button>
                      ))}
                      <button type="button" onClick={() => setCouponOpen(true)} className="flex cursor-pointer items-center gap-2 self-start border-0 bg-transparent p-0 text-sm font-bold text-accent-text">
                        <TicketPercent aria-hidden className="size-4" /> {t('¿Tienes un cupón?', 'Have a coupon?')}
                      </button>
                    </div>
                  )
                ) : null}

                {submitError ? <Notice tone="danger">{submitError}</Notice> : null}

                {created?.payment && publishableKey ? (
                  <div className="flex flex-col gap-3">
                    <p className="m-0 text-sm text-soft">
                      {t('Pedido', 'Order')} <span className="font-bold text-ink">#{created.order.number}</span>{' '}
                      {scheduled
                        ? t('listo. Completa el pago para dejarlo programado.', 'is ready. Complete the payment to schedule it.')
                        : t('listo. Completa el pago para enviarlo a la cocina.', 'is ready. Complete the payment to send it to the kitchen.')}
                    </p>
                    <StripePay
                      publishableKey={publishableKey}
                      clientSecret={created.payment.clientSecret}
                      amountLabel={money(created.order.totals.total, currency)}
                      returnUrl={`${window.location.origin}/pedido/${created.order.publicCode}?pago=1`}
                      customer={{ name: info.name.trim(), email: info.email.trim(), phone: info.phone.trim() }}
                      onPaid={paid}
                    />
                    <button type="button" onClick={() => setCreated(null)} className="cursor-pointer self-center border-0 bg-transparent text-sm font-semibold text-muted underline">
                      {t('Cambiar el pedido', 'Change the order')}
                    </button>
                  </div>
                ) : (
                  <div className="flex flex-col gap-3 pt-1">
                    <SwipeButton
                      onConfirm={submit}
                      loading={submitting}
                      busyLabel={t('Enviando…', 'Sending…')}
                      disabled={!canOrder || !quote || !pay || !!quoteError || (delivery && !quote.meetsMinimum) || (scheduled && !slot)}
                      label={
                        pay === 'pay_at_pickup'
                          ? `${scheduled ? t('Desliza para programar', 'Slide to schedule') : t('Desliza para pedir', 'Slide to order')} · ${money(total, currency)}`
                          : `${t('Desliza para continuar', 'Slide to continue')} · ${money(total, currency)}`
                      }
                    />
                    <Button type="button" tone="ghost" className="h-[48px] self-start" onClick={() => setStep(2)}>
                      {t('Atrás', 'Back')}
                    </Button>
                  </div>
                )}
              </Section>
            </>
          ) : null}
        </div>

        {/* Resumen siempre a la vista */}
        <aside className="flex flex-col gap-4 rounded-[26px] border border-line bg-surface p-5 lg:sticky lg:top-6">
          <div className="flex items-center justify-between gap-3">
            <h2 className="m-0 text-xl font-extrabold">{t('Tu pedido', 'Your order')}</h2>
            <span className="flex items-center gap-1.5 text-sm text-soft">
              {delivery ? <MapPin aria-hidden className="size-4 text-accent-text" /> : <Store aria-hidden className="size-4 text-accent-text" />}
              {delivery ? 'Delivery' : 'Pickup'}
              {scheduled && slot ? ` · ${whenLabel}` : ''}
            </span>
          </div>
          <div className="no-scrollbar max-h-[42vh] overflow-y-auto">
            <CartLines lines={state.lines} currency={currency} editable={!locked} />
          </div>
          {!locked ? (
            <Link href="/menu" className="self-start text-sm font-bold">
              {t('+ Agregar algo más', '+ Add something else')}
            </Link>
          ) : null}
          {quoteError ? <Notice tone="danger">{quoteError}</Notice> : null}
          <div className="rounded-[22px] bg-surface-2 p-4">
            <h3 className="m-0 mb-3 text-base font-bold">{t('Resumen de la cuenta', 'Billing summary')}</h3>
            <TotalsSummary quote={quote} currency={currency} tip={step === 3 || locked ? tipAmount : undefined} mode={mode} />
          </div>
          {quote && delivery && !quote.meetsMinimum ? <Notice tone="danger">{t(`El pedido mínimo para delivery es de ${money(quote.minOrder, currency)}.`, `The delivery minimum is ${money(quote.minOrder, currency)}.`)}</Notice> : null}
        </aside>
      </div>
    </div>
  );
}
