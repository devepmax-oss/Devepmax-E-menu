import type { RestaurantSettings } from '@prisma/client';
import { isModuleEnabled, ModuleKey } from '../../common/modules';

/** Ajustes que dependen de un módulo: si el módulo está apagado se leen como apagados y no se guardan. */
export const MODULE_SETTINGS = {
  acceptsDelivery: 'delivery',
  autoAssignDrivers: 'delivery',
  scheduledOrdersEnabled: 'online',
  loyaltyEnabled: 'loyalty',
  birthdayRewardEnabled: 'loyalty',
  inventoryEnabled: 'inventory',
  requireWaiterApproval: 'emenu',
} as const satisfies Partial<Record<keyof RestaurantSettings, ModuleKey>>;

type ModuleSetting = keyof typeof MODULE_SETTINGS;

/** Los ajustes tal como deben aplicarse en esta instalación (los de módulos apagados, en falso). */
export function withModuleLimits(settings: RestaurantSettings): RestaurantSettings {
  const result = { ...settings };
  for (const [field, module] of Object.entries(MODULE_SETTINGS) as [ModuleSetting, ModuleKey][]) {
    if (!isModuleEnabled(module)) result[field] = false;
  }
  return result;
}

/** Quita de un cambio de ajustes los campos de módulos apagados (para no tocar lo guardado). */
export function dropDisabledModuleFields<T extends object>(dto: T): T {
  const result = { ...dto } as Record<string, unknown>;
  for (const [field, module] of Object.entries(MODULE_SETTINGS) as [ModuleSetting, ModuleKey][]) {
    if (!isModuleEnabled(module)) delete result[field];
  }
  return result as T;
}
