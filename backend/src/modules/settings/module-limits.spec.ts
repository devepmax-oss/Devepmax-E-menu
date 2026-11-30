import type { RestaurantSettings } from '@prisma/client';
import { setInstalledModulesForTests } from '../../common/modules';
import { dropDisabledModuleFields, withModuleLimits } from './module-limits';

const base = {
  id: 1,
  name: 'Prueba',
  acceptsDelivery: true,
  autoAssignDrivers: true,
  scheduledOrdersEnabled: true,
  loyaltyEnabled: true,
  birthdayRewardEnabled: true,
  inventoryEnabled: true,
  requireWaiterApproval: true,
  acceptsPickup: true,
} as unknown as RestaurantSettings;

describe('ajustes según los módulos', () => {
  afterAll(() => setInstalledModulesForTests(undefined));

  it('con todo activo no cambia nada', () => {
    setInstalledModulesForTests('completo');
    expect(withModuleLimits(base)).toEqual(base);
  });

  it('apaga lo de los módulos que no están', () => {
    setInstalledModulesForTests('basico');
    const s = withModuleLimits(base);
    expect(s.acceptsDelivery).toBe(false);
    expect(s.autoAssignDrivers).toBe(false);
    expect(s.loyaltyEnabled).toBe(false);
    expect(s.birthdayRewardEnabled).toBe(false);
    expect(s.inventoryEnabled).toBe(false);
    expect(s.requireWaiterApproval).toBe(false);
    expect(s.scheduledOrdersEnabled).toBe(true); // online está en Básico
    expect(s.acceptsPickup).toBe(true);
    expect(base.acceptsDelivery).toBe(true); // no toca el original
  });

  it('no deja guardar ajustes de módulos apagados', () => {
    setInstalledModulesForTests('estandar');
    expect(dropDisabledModuleFields({ name: 'X', loyaltyEnabled: true, acceptsDelivery: false })).toEqual({
      name: 'X',
      acceptsDelivery: false,
    });
  });
});
