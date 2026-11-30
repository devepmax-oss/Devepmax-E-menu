import type { Metadata } from 'next';
import { Unavailable } from '@/components/unavailable';
import { hasModule } from '@/lib/types';
import { api } from '@/lib/api';
import { localizeMenu, localizePromotions, pick } from '@/lib/i18n';
import { getLang } from '@/lib/lang-server';
import { getConfig, safe } from '@/lib/server';
import { MenuView } from '../menu-view';

export async function generateMetadata(): Promise<Metadata> {
  const lang = await getLang();
  return { title: pick(lang, 'Menú', 'Menu') };
}

/** El menú para pedir. */
export default async function MenuPage() {
  const [config, menu, promotions, popular, lang] = await Promise.all([getConfig(), safe(api.menu()), safe(api.promotions()), safe(api.popular()), getLang()]);
  if (!config || !menu) return <Unavailable />;
  if (config.maintenanceMode) return <Unavailable name={config.name} logoUrl={config.logoUrl} maintenance />;
  if (!hasModule(config, 'online')) return <Unavailable name={config.name} logoUrl={config.logoUrl} off />;
  return <MenuView config={config} menu={localizeMenu(menu, lang)} promotions={localizePromotions(promotions ?? [], lang)} popularIds={popular?.productIds ?? []} />;
}
