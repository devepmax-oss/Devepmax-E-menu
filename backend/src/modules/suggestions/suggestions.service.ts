import { isModuleEnabled } from '../../common/modules';
import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { OrderChannel } from '@prisma/client';
import { EmployeeActor } from '../../common/auth/actor';
import { PrismaService } from '../../prisma/prisma.service';
import { AuditService } from '../audit/audit.service';
import { businessDateFor } from '../orders/order.rules';
import { SettingsService } from '../settings/settings.service';
import {
  cleanPairingRules,
  cleanSuggestionRef,
  pickPairs,
  TOGETHER_DAYS,
  togetherIndex,
  type PairCandidate,
  type PairPick,
} from './suggestion.rules';

const DAY = 86_400_000;
const STATS_TTL_MS = 15 * 60_000;
const POPULAR_DAYS = 30;
const ID = /^[a-z0-9]{8,40}$/i;

/** Lo que hace falta de cada plato del menú para elegir sus sugerencias. */
export interface PairableProduct {
  id: string;
  categoryId: string;
  isAvailable: boolean;
  sortOrder: number;
  pairingsAutoFill: boolean;
  pairings: { targetProductId: string | null; targetCategoryId: string | null; sortOrder: number }[];
}

interface Stats {
  at: number;
  together: Map<string, { productId: string; orders: number }[]>;
  /** Órdenes de 90 días en las que aparece cada plato. */
  ordersWith: Map<string, number>;
  /** Más pedido primero (30 días). */
  popular: string[];
}

/**
 * Sugerencias "Va bien con": lo que eligió el restaurante, completado con lo que la gente
 * pide junto y lo más pedido. Se calcula sobre el menú del canal (nunca algo agotado u oculto).
 */
@Injectable()
export class SuggestionsService {
  private stats: Stats | null = null;
  private loading: Promise<Stats> | null = null;

  constructor(
    private readonly prisma: PrismaService,
    private readonly settings: SettingsService,
    private readonly audit: AuditService,
  ) {}

  /** Sugerencias de cada plato de un menú ya filtrado por canal. */
  async pairsFor(products: PairableProduct[]): Promise<Map<string, PairPick[]>> {
    if (!isModuleEnabled('suggestions')) return new Map();
    const stats = await this.getStats();
    const rank = new Map(stats.popular.map((id, i) => [id, i]));
    const candidates = new Map<string, PairCandidate>(
      products.map((p) => [p.id, { id: p.id, categoryId: p.categoryId, usable: p.isAvailable }]),
    );
    const byCategory = new Map<string, string[]>();
    const sorted = [...products].sort(
      (a, b) => (rank.get(a.id) ?? 1e6) - (rank.get(b.id) ?? 1e6) || a.sortOrder - b.sortOrder,
    );
    for (const p of sorted) byCategory.set(p.categoryId, [...(byCategory.get(p.categoryId) ?? []), p.id]);

    const out = new Map<string, PairPick[]>();
    for (const p of products) {
      const rules = [...p.pairings]
        .sort((a, b) => a.sortOrder - b.sortOrder)
        .map((r) => ({ productId: r.targetProductId, categoryId: r.targetCategoryId }));
      out.set(
        p.id,
        pickPairs(
          { id: p.id, categoryId: p.categoryId, autoFill: p.pairingsAutoFill, rules },
          candidates,
          byCategory,
          stats.together.get(p.id) ?? [],
          stats.popular,
        ),
      );
    }
    return out;
  }

  // ───────── Staff: "Va bien con" de un plato ─────────

  async getForProduct(productId: string) {
    const product = await this.prisma.product.findUnique({
      where: { id: productId },
      select: {
        id: true,
        name: true,
        pairingsAutoFill: true,
        pairings: {
          orderBy: { sortOrder: 'asc' },
          select: {
            targetProductId: true,
            targetCategoryId: true,
            targetProduct: { select: { name: true, isActive: true } },
            targetCategory: { select: { name: true, isActive: true } },
          },
        },
      },
    });
    if (!product) throw new NotFoundException('Plato no encontrado');
    const stats = await this.getStats(true);
    const base = stats.ordersWith.get(productId) ?? 0;
    const together = (stats.together.get(productId) ?? []).slice(0, 5);
    const names = await this.prisma.product.findMany({
      where: { id: { in: together.map((t) => t.productId) } },
      select: { id: true, name: true },
    });
    const nameOf = new Map(names.map((n) => [n.id, n.name]));
    return {
      productId: product.id,
      autoFill: product.pairingsAutoFill,
      items: product.pairings.map((p) => ({
        productId: p.targetProductId,
        categoryId: p.targetCategoryId,
        name: p.targetProduct?.name ?? p.targetCategory?.name ?? '',
        kind: p.targetProductId ? 'product' : 'category',
        isActive: p.targetProduct?.isActive ?? p.targetCategory?.isActive ?? false,
      })),
      ordersWithProduct: base,
      days: TOGETHER_DAYS,
      together: together
        .filter((t) => nameOf.has(t.productId))
        .map((t) => ({
          productId: t.productId,
          name: nameOf.get(t.productId)!,
          orders: t.orders,
          percent: base > 0 ? Math.round((t.orders / base) * 100) : 0,
        })),
    };
  }

  async setForProduct(
    actor: EmployeeActor,
    productId: string,
    input: { autoFill: boolean; items: { productId?: string; categoryId?: string }[] },
  ) {
    const product = await this.prisma.product.findUnique({ where: { id: productId }, select: { id: true } });
    if (!product) throw new NotFoundException('Plato no encontrado');
    let rules: ReturnType<typeof cleanPairingRules>;
    try {
      rules = cleanPairingRules(input.items, productId);
    } catch (e) {
      throw new BadRequestException((e as Error).message);
    }
    const productIds = rules.flatMap((r) => (r.productId ? [r.productId] : []));
    const categoryIds = rules.flatMap((r) => (r.categoryId ? [r.categoryId] : []));
    const [pc, cc] = await Promise.all([
      this.prisma.product.count({ where: { id: { in: productIds } } }),
      this.prisma.category.count({ where: { id: { in: categoryIds } } }),
    ]);
    if (pc !== productIds.length || cc !== categoryIds.length) {
      throw new BadRequestException('Una de las sugerencias ya no existe en el menú');
    }
    await this.prisma.$transaction([
      this.prisma.productPairing.deleteMany({ where: { productId } }),
      this.prisma.productPairing.createMany({
        data: rules.map((r, i) => ({ productId, targetProductId: r.productId, targetCategoryId: r.categoryId, sortOrder: i })),
      }),
      this.prisma.product.update({ where: { id: productId }, data: { pairingsAutoFill: input.autoFill } }),
    ]);
    await this.audit.log(actor, 'product.pairings', 'product', productId, { autoFill: input.autoFill, items: rules.length });
    return this.getForProduct(productId);
  }

  // ───────── Medición ─────────

  /** Suma las veces que se mostró cada sugerencia (por día del negocio, canal y origen). */
  async recordSeen(channel: OrderChannel, items: { kind: string; from: string; productId: string }[]) {
    const clean = items
      .slice(0, 12)
      .map((i) => ({ ...cleanSuggestionRef(i), productId: i.productId }))
      .filter((i): i is { kind: NonNullable<typeof i.kind>; from: string; productId: string } => !!i.kind && ID.test(i.productId));
    if (clean.length === 0) return;
    const unique = [...new Map(clean.map((i) => [`${i.kind}|${i.from}|${i.productId}`, i])).values()];
    const existing = await this.prisma.product.findMany({
      where: { id: { in: [...new Set(unique.map((i) => i.productId))] } },
      select: { id: true },
    });
    const known = new Set(existing.map((p) => p.id));
    const { timezone } = await this.settings.get();
    const day = businessDateFor(new Date(), timezone);
    for (const i of unique.filter((u) => known.has(u.productId))) {
      const where = { day_channel_kind_fromId_productId: { day, channel, kind: i.kind, fromId: i.from, productId: i.productId } };
      const op = () =>
        this.prisma.suggestionStat.upsert({
          where,
          create: { day, channel, kind: i.kind, fromId: i.from, productId: i.productId, shown: 1 },
          update: { shown: { increment: 1 } },
        });
      // Dos avisos al mismo tiempo pueden chocar al crear la fila: el segundo intento ya la encuentra.
      await op().catch(() => op().catch(() => undefined));
    }
  }

  // ───────── Historial ─────────

  private async getStats(fresh = false): Promise<Stats> {
    if (!fresh && this.stats && Date.now() - this.stats.at < STATS_TTL_MS) return this.stats;
    if (this.loading) return this.loading;
    this.loading = this.loadStats().finally(() => (this.loading = null));
    this.stats = await this.loading;
    return this.stats;
  }

  private async loadStats(): Promise<Stats> {
    const since = new Date(Date.now() - TOGETHER_DAYS * DAY);
    const popularSince = new Date(Date.now() - POPULAR_DAYS * DAY);
    const [pairs, withRows, popularRows] = await Promise.all([
      this.prisma.$queryRaw<{ base: string; other: string; orders: bigint }[]>`
        SELECT a."productId" AS base, b."productId" AS other, COUNT(DISTINCT a."orderId") AS orders
        FROM "public"."OrderItem" a
        JOIN "public"."OrderItem" b ON b."orderId" = a."orderId" AND b."productId" <> a."productId"
        JOIN "public"."Order" o ON o."id" = a."orderId"
        WHERE o."createdAt" >= ${since}
          AND o."status"::text NOT IN ('CANCELLED', 'PENDING_PAYMENT')
          AND a."status"::text = 'ACTIVE' AND b."status"::text = 'ACTIVE'
          AND a."productId" IS NOT NULL AND b."productId" IS NOT NULL
        GROUP BY 1, 2`,
      this.prisma.$queryRaw<{ id: string; orders: bigint }[]>`
        SELECT i."productId" AS id, COUNT(DISTINCT i."orderId") AS orders
        FROM "public"."OrderItem" i JOIN "public"."Order" o ON o."id" = i."orderId"
        WHERE o."createdAt" >= ${since} AND o."status"::text NOT IN ('CANCELLED', 'PENDING_PAYMENT')
          AND i."status"::text = 'ACTIVE' AND i."productId" IS NOT NULL
        GROUP BY 1`,
      this.prisma.$queryRaw<{ id: string; orders: bigint }[]>`
        SELECT i."productId" AS id, COUNT(DISTINCT i."orderId") AS orders
        FROM "public"."OrderItem" i JOIN "public"."Order" o ON o."id" = i."orderId"
        WHERE o."createdAt" >= ${popularSince} AND o."status"::text NOT IN ('CANCELLED', 'PENDING_PAYMENT')
          AND i."status"::text = 'ACTIVE' AND i."productId" IS NOT NULL
        GROUP BY 1 ORDER BY 2 DESC, 1 ASC`,
    ]);
    return {
      at: Date.now(),
      together: togetherIndex(pairs.map((r) => ({ base: r.base, other: r.other, orders: Number(r.orders) }))),
      ordersWith: new Map(withRows.map((r) => [r.id, Number(r.orders)])),
      popular: popularRows.map((r) => r.id),
    };
  }
}

