'use client';

import { Store } from 'lucide-react';
import { useT } from './i18n';
import { BrandMark } from './ui';

/**
 * Pantalla cuando no se puede pedir: backend caído, restaurante en mantenimiento o una parte que
 * no está en su plan (`off`: pedidos en línea o cuentas de cliente).
 */
export function Unavailable({ name, logoUrl, maintenance, off }: { name?: string; logoUrl?: string | null; maintenance?: boolean; off?: boolean }) {
  const t = useT();
  if (off) {
    return (
      <main className="mx-auto flex min-h-dvh max-w-md flex-col items-center justify-center gap-6 px-6 text-center">
        {name ? <BrandMark name={name} logoUrl={logoUrl ?? null} size={56} /> : null}
        <span className="flex size-16 items-center justify-center rounded-3xl bg-brand-soft text-brand-text">
          <Store aria-hidden className="size-8" />
        </span>
        <div className="flex flex-col gap-2">
          <h1 className="text-3xl font-extrabold">{t('Esta opción no está disponible', 'This option is not available')}</h1>
          <p className="text-soft">{t('Este restaurante no la ofrece en línea. Llámanos o visítanos.', 'This restaurant does not offer it online. Call or visit us.')}</p>
        </div>
      </main>
    );
  }
  return (
    <main className="mx-auto flex min-h-dvh max-w-md flex-col items-center justify-center gap-6 px-6 text-center">
      {name ? <BrandMark name={name} logoUrl={logoUrl ?? null} size={56} /> : null}
      <span className="flex size-16 items-center justify-center rounded-3xl bg-brand-soft text-brand-text">
        <Store aria-hidden className="size-8" />
      </span>
      <div className="flex flex-col gap-2">
        <h1 className="text-3xl font-extrabold">{maintenance ? t('Volvemos enseguida', 'Back in a moment') : t('No pudimos cargar el menú', 'We could not load the menu')}</h1>
        <p className="text-soft">
          {maintenance
            ? t('Estamos haciendo unos ajustes. Los pedidos en línea vuelven en unos minutos.', 'We are making a few adjustments. Online ordering will be back in a few minutes.')
            : t('Revisa tu conexión y vuelve a intentarlo en un momento.', 'Check your connection and try again in a moment.')}
        </p>
      </div>
      <a href="" className="press rounded-full bg-ink px-6 py-3 font-bold text-bg no-underline">
        {t('Intentar de nuevo', 'Try again')}
      </a>
    </main>
  );
}
