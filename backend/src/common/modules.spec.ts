import { DEVICE_MODULE, MODULE_KEYS, MODULES, PLANS, PLAN_KEYS, isModuleKey, resolveModules } from './modules';

const keys = (spec: string | undefined) => [...resolveModules(spec).enabled].sort();

describe('módulos', () => {
  it('sin variable es el plan completo', () => {
    expect(keys(undefined)).toEqual([...MODULE_KEYS].sort());
    expect(keys('  ')).toEqual([...MODULE_KEYS].sort());
    expect(resolveModules(undefined).plan).toBe('completo');
  });

  it('el catálogo no repite claves y sus requisitos existen', () => {
    expect(new Set(MODULE_KEYS).size).toBe(MODULE_KEYS.length);
    expect(MODULES.map((m) => m.key).sort()).toEqual([...MODULE_KEYS].sort());
    for (const m of MODULES) for (const r of m.requires) expect(isModuleKey(r)).toBe(true);
  });

  it('cada plan trae los requisitos de sus módulos y crece de básico a completo', () => {
    for (const plan of PLAN_KEYS) {
      const set = new Set(PLANS[plan].modules);
      for (const m of MODULES.filter((x) => set.has(x.key))) {
        for (const r of m.requires) expect(set.has(r)).toBe(true);
      }
      expect(resolveModules(plan).warnings).toEqual([]);
    }
    const basico = PLANS.basico.modules;
    const estandar = new Set(PLANS.estandar.modules);
    expect(basico.every((m) => estandar.has(m))).toBe(true);
  });

  it('plan más módulos y menos módulos', () => {
    const r = resolveModules('estandar, inventory ,-delivery');
    expect(r.plan).toBe('estandar');
    expect(r.enabled.has('inventory')).toBe(true);
    expect(r.enabled.has('delivery')).toBe(false);
    expect(r.enabled.has('payroll')).toBe(false);
  });

  it('no distingue mayúsculas y acepta +clave', () => {
    const r = resolveModules('BASICO,+TablePay,+tables');
    expect(r.plan).toBe('basico');
    expect(r.enabled.has('tablePay')).toBe(true);
  });

  it('lista libre sin plan', () => {
    const r = resolveModules('online,delivery');
    expect(r.plan).toBeNull();
    expect(keys('online,delivery')).toEqual(['delivery', 'online']);
  });

  it('apaga lo que se queda sin requisito y lo avisa', () => {
    const r = resolveModules('completo,-timeclock,-customers');
    expect(r.enabled.has('payroll')).toBe(false);
    expect(r.enabled.has('loyalty')).toBe(false);
    expect(r.warnings.some((w) => w.includes('payroll'))).toBe(true);
    expect(r.warnings.some((w) => w.includes('loyalty'))).toBe(true);
  });

  it('ignora claves desconocidas con aviso', () => {
    const r = resolveModules('basico,tacos');
    expect(r.enabled.size).toBe(PLANS.basico.modules.length);
    expect(r.warnings[0]).toContain('tacos');
  });

  it('solo el núcleo cuando se quita todo', () => {
    expect(keys('completo,' + MODULE_KEYS.map((k) => `-${k}`).join(','))).toEqual([]);
  });

  it('cada aparato que depende de un módulo apunta a uno válido', () => {
    for (const key of Object.values(DEVICE_MODULE)) expect(isModuleKey(key as string)).toBe(true);
    expect(DEVICE_MODULE.POS).toBeUndefined();
  });
});
