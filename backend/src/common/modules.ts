import { ForbiddenException } from '@nestjs/common';
import type { DeviceType } from '@prisma/client';

/**
 * Módulos activables por instalación. Los fija Devepmax con la variable MODULES (ver
 * docs/modulos-y-multirestaurante.md). El núcleo (ajustes, menú, órdenes, empleados, dispositivos,
 * reportes de ventas y auditoría) siempre está activo.
 */
export const MODULE_KEYS = [
  'tables',
  'emenu',
  'waiter',
  'tablePay',
  'kds',
  'pos',
  'online',
  'delivery',
  'website',
  'customers',
  'loyalty',
  'coupons',
  'promotions',
  'carousel',
  'suggestions',
  'inventory',
  'timeclock',
  'payroll',
  'analytics',
] as const;

export type ModuleKey = (typeof MODULE_KEYS)[number];

export type ModuleArea = 'sala' | 'cocina' | 'caja' | 'online' | 'clientes' | 'ventas' | 'operacion' | 'personal';

export interface ModuleInfo {
  key: ModuleKey;
  name: string;
  description: string;
  area: ModuleArea;
  requires: readonly ModuleKey[];
}

export const MODULES: readonly ModuleInfo[] = [
  { key: 'tables', name: 'Mesas', description: 'Áreas, plano visual y sesiones de mesa', area: 'sala', requires: [] },
  { key: 'emenu', name: 'Tablet de mesa', description: 'Los clientes piden desde la tablet de su mesa', area: 'sala', requires: ['tables'] },
  { key: 'waiter', name: 'Modo mesero', description: 'Mis mesas, avisos y entrega de platos', area: 'sala', requires: ['tables'] },
  { key: 'tablePay', name: 'Pago desde la mesa', description: 'El cliente paga con QR en su celular', area: 'sala', requires: ['tables'] },
  { key: 'kds', name: 'Pantalla de cocina', description: 'Tickets por estación con tiempos y alertas', area: 'cocina', requires: [] },
  { key: 'pos', name: 'Caja', description: 'Cobros, turnos, lector de tarjetas, descuentos y dividir cuentas', area: 'caja', requires: [] },
  { key: 'online', name: 'Pedidos en línea', description: 'Web de pedidos y app de clientes', area: 'online', requires: [] },
  { key: 'delivery', name: 'Delivery', description: 'Entregas a domicilio con repartidores propios', area: 'online', requires: [] },
  { key: 'website', name: 'Página web', description: 'Portada, historia, galería y ubicación en la web', area: 'online', requires: ['online'] },
  { key: 'customers', name: 'Clientes', description: 'Fichas de clientes y cuentas en la web y la app', area: 'clientes', requires: [] },
  { key: 'loyalty', name: 'Lealtad', description: 'Puntos, premios y regalo de cumpleaños (se canjean como cupón)', area: 'clientes', requires: ['customers', 'coupons'] },
  { key: 'coupons', name: 'Cupones', description: 'Códigos de descuento en la web y en caja', area: 'ventas', requires: [] },
  { key: 'promotions', name: 'Promociones', description: 'Descuentos automáticos, 2x1 y combos', area: 'ventas', requires: [] },
  { key: 'carousel', name: 'Carrusel', description: 'Banners y anuncios en la app, la web y la tablet', area: 'ventas', requires: [] },
  { key: 'suggestions', name: 'Sugerencias', description: '"Va bien con" y "Hazlo combo"', area: 'ventas', requires: [] },
  { key: 'inventory', name: 'Inventario', description: 'Ingredientes, recetas, costos y mermas', area: 'operacion', requires: [] },
  { key: 'analytics', name: 'Panel del dueño', description: 'Hoy con alertas, ingeniería de menú, promociones y tiempos de cocina', area: 'operacion', requires: [] },
  { key: 'timeclock', name: 'Reloj checador', description: 'Entradas, salidas, descansos y horarios', area: 'personal', requires: [] },
  { key: 'payroll', name: 'Nómina', description: 'Horas, horas extra, propinas y desempeño', area: 'personal', requires: ['timeclock'] },
];

export const PLAN_KEYS = ['basico', 'estandar', 'completo'] as const;
export type PlanKey = (typeof PLAN_KEYS)[number];

export const PLANS: Record<PlanKey, { name: string; modules: readonly ModuleKey[] }> = {
  basico: { name: 'Básico', modules: ['online', 'promotions', 'carousel', 'website'] },
  estandar: {
    name: 'Estándar',
    modules: [
      'online', 'promotions', 'carousel', 'website',
      'tables', 'emenu', 'waiter', 'tablePay', 'kds', 'pos', 'delivery', 'customers', 'coupons', 'suggestions',
    ],
  },
  completo: { name: 'Completo', modules: MODULE_KEYS },
};

/**
 * Qué módulo necesita cada tipo de dispositivo para crearse, vincularse y entrar. El aparato POS
 * (Staff compartido con PIN) sirve también para Órdenes, así que no depende de la Caja.
 */
export const DEVICE_MODULE: Partial<Record<DeviceType, ModuleKey>> = {
  EMENU: 'emenu',
  KDS: 'kds',
  WAITER: 'waiter',
  CLOCK: 'timeclock',
};

/** Módulo que falta para usar este tipo de dispositivo (o null si se puede). */
export function missingDeviceModule(type: DeviceType): ModuleKey | null {
  const key = DEVICE_MODULE[type];
  return key && !isModuleEnabled(key) ? key : null;
}

export function isModuleKey(value: string): value is ModuleKey {
  return (MODULE_KEYS as readonly string[]).includes(value);
}

export interface ResolvedModules {
  /** Plan del que se partió, si la variable empezaba con uno. */
  plan: PlanKey | null;
  enabled: ReadonlySet<ModuleKey>;
  /** Avisos para el registro al arrancar (claves desconocidas, requisitos apagados). */
  warnings: string[];
}

/**
 * Lee la variable MODULES. Vacía = completo. Tokens separados por coma: un plan (basico, estandar,
 * completo), una clave para agregarla o "-clave" para quitarla. Mayúsculas y espacios no importan.
 * Un módulo cuyo requisito queda apagado se apaga también.
 */
export function resolveModules(spec: string | undefined): ResolvedModules {
  const warnings: string[] = [];
  const tokens = (spec ?? '')
    .split(',')
    .map((t) => t.trim())
    .filter(Boolean);
  if (tokens.length === 0) tokens.push('completo');

  const byLower = new Map<string, ModuleKey>(MODULE_KEYS.map((k) => [k.toLowerCase(), k]));
  const enabled = new Set<ModuleKey>();
  let plan: PlanKey | null = null;

  tokens.forEach((raw, index) => {
    const remove = raw.startsWith('-');
    const name = (remove || raw.startsWith('+') ? raw.slice(1) : raw).trim().toLowerCase();
    const asPlan = (PLAN_KEYS as readonly string[]).includes(name) ? (name as PlanKey) : null;
    if (asPlan && !remove) {
      if (index === 0) plan = asPlan;
      PLANS[asPlan].modules.forEach((m) => enabled.add(m));
      return;
    }
    const key = byLower.get(name);
    if (!key) {
      warnings.push(`MODULES: "${raw}" no es un plan ni un módulo; se ignora`);
      return;
    }
    if (remove) enabled.delete(key);
    else enabled.add(key);
  });

  // Requisitos: se repite hasta que no cambie nada (p. ej. payroll → timeclock).
  let changed = true;
  while (changed) {
    changed = false;
    for (const info of MODULES) {
      if (!enabled.has(info.key)) continue;
      const missing = info.requires.filter((r) => !enabled.has(r));
      if (missing.length > 0) {
        enabled.delete(info.key);
        warnings.push(`MODULES: "${info.key}" se apaga porque necesita ${missing.join(', ')}`);
        changed = true;
      }
    }
  }

  return { plan, enabled, warnings };
}

let current: ResolvedModules | undefined;

/** Módulos de esta instalación (se leen una vez; cambiar MODULES requiere reiniciar). */
export function installedModules(): ResolvedModules {
  current ??= resolveModules(process.env.MODULES);
  return current;
}

export function isModuleEnabled(key: ModuleKey): boolean {
  return installedModules().enabled.has(key);
}

/** 403 con código `module_disabled` si alguno de los módulos no está activo en esta instalación. */
export function assertModules(required: readonly ModuleKey[]): void {
  const off = required.find((m) => !isModuleEnabled(m));
  if (!off) return;
  const name = MODULES.find((m) => m.key === off)?.name ?? off;
  throw new ForbiddenException({
    statusCode: 403,
    code: 'module_disabled',
    module: off,
    message: `${name} no está activo en el plan de este restaurante`,
  });
}

/** Solo para pruebas. */
export function setInstalledModulesForTests(spec: string | undefined): void {
  current = resolveModules(spec);
}

/** Lo que ven las apps: plan, claves activas y el catálogo con su estado. */
export function modulesView() {
  const { plan, enabled } = installedModules();
  return {
    plan,
    planName: plan ? PLANS[plan].name : 'Personalizado',
    enabled: MODULE_KEYS.filter((k) => enabled.has(k)),
    modules: MODULES.map((m) => ({ ...m, enabled: enabled.has(m.key) })),
  };
}
