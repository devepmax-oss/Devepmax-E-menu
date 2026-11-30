import { Unavailable } from '@/components/unavailable';
import { hasModule } from '@/lib/types';
import { api } from '@/lib/api';
import { localizeMenu, localizePromotions, localizeSlides, localizeWebsite } from '@/lib/i18n';
import { getLang } from '@/lib/lang-server';
import { getConfig, safe } from '@/lib/server';
import { HomeView } from './home-view';

/** Inicio del restaurante (el menú para pedir está en /menu). */
export default async function HomePage() {
  const [config, menu, promotions, popular, carousel, lang] = await Promise.all([
    getConfig(),
    safe(api.menu()),
    safe(api.promotions()),
    safe(api.popular()),
    safe(api.carousel()),
    getLang(),
  ]);
  if (!config || !menu) return <Unavailable />;
  if (config.maintenanceMode) return <Unavailable name={config.name} logoUrl={config.logoUrl} maintenance />;
  if (!hasModule(config, 'online')) return <Unavailable name={config.name} logoUrl={config.logoUrl} off />;
  return (
    <HomeView
      config={config}
      website={localizeWebsite(config.website, lang)}
      menu={localizeMenu(menu, lang)}
      promotions={localizePromotions(promotions ?? [], lang)}
      popularIds={popular?.productIds ?? []}
      slides={carousel ? localizeSlides(carousel.slides, lang) : null}
    />
  );
}
