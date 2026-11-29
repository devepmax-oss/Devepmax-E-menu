import { BadRequestException, Injectable } from '@nestjs/common';
import { OrderChannel, Prisma } from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { businessDateFor } from '../orders/order.rules';
import { SettingsService } from '../settings/settings.service';
import { parsePeriod, percent, round } from './menu.rules';

const n = (v: Prisma.Decimal | number | null | undefined) => (v == null ? 0 : Number(v));
const iso = (d: Date) => d.toISOString().slice(0, 10);
const NOT_SOLD = ['PENDING_PAYMENT', 'CANCELLED', 'SCHEDULED'] as const;

/** Mesa, web o Caja/mesero (como lo ve el dueño). */
export function channelGroup(channel: OrderChannel): 'online' | 'table' | 'pos' {
  return channel === 'ONLINE' ? 'online' : channel === 'TABLET' ? 'table' : 'pos';
}

/**
 * Resultado de las sugerencias de un período: cuánto se vendió por ellas, cuántas veces se
 * mostraron y se tomaron, combos completados y cuáles casi nadie toma.
 */
@Injectable()
export class SuggestionInsightsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly settings: SettingsService,
  ) {}

  async suggestions(fromParam?: string, toParam?: string) {
    const { timezone } = await this.settings.get();
    let period: ReturnType<typeof parsePeriod>;
    try {
      period = parsePeriod(fromParam, toParam, iso(businessDateFor(new Date(), timezone)));
    } catch (e) {
      throw new BadRequestException((e as Error).message);
    }
    const { from, to, days } = period;

    const [orders, stats] = await Promise.all([
      this.prisma.order.findMany({
        where: { businessDate: { gte: from, lte: to }, status: { notIn: [...NOT_SOLD] } },
        select: {
          id: true,
          channel: true,
          items: {
            where: { status: 'ACTIVE' },
            select: {
              productId: true,
              nameSnapshot: true,
              quantity: true,
              lineTotal: true,
              suggestionKind: true,
              suggestionFrom: true,
              discounts: { select: { amount: true, promotionId: true } },
            },
          },
        },
      }),
      this.prisma.suggestionStat.findMany({ where: { day: { gte: from, lte: to } } }),
    ]);

    type Row = { kind: string; from: string; productId: string; name: string; shown: number; added: number; sold: number };
    const rows = new Map<string, Row>();
    const row = (kind: string, from: string, productId: string, name = '') => {
      const key = `${kind}|${from}|${productId}`;
      let r = rows.get(key);
      if (!r) rows.set(key, (r = { kind, from, productId, name, shown: 0, added: 0, sold: 0 }));
      if (!r.name && name) r.name = name;
      return r;
    };

    let totalSales = 0;
    let suggestedSales = 0;
    let addedLines = 0;
    let combosCompleted = 0;
    let comboDiscount = 0;
    const byChannel = { online: 0, table: 0, pos: 0 };
    for (const order of orders) {
      const comboFrom = new Set<string>();
      for (const item of order.items) {
        const net = n(item.lineTotal) - item.discounts.reduce((s, d) => s + n(d.amount), 0);
        totalSales += net;
        if (!item.suggestionKind || !item.suggestionFrom || !item.productId) continue;
        suggestedSales += net;
        addedLines += 1;
        byChannel[channelGroup(order.channel)] += net;
        const r = row(item.suggestionKind, item.suggestionFrom, item.productId, item.nameSnapshot);
        r.added += 1;
        r.sold += net;
        if (item.suggestionKind === 'combo') {
          combosCompleted += 1;
          comboFrom.add(item.suggestionFrom);
        }
      }
      // Lo que se descontó en esas órdenes por los combos que se completaron con la sugerencia.
      for (const item of order.items) {
        for (const d of item.discounts) if (d.promotionId && comboFrom.has(d.promotionId)) comboDiscount += n(d.amount);
      }
    }
    let shown = 0;
    for (const s of stats) {
      shown += s.shown;
      row(s.kind, s.fromId, s.productId).shown += s.shown;
    }

    const all = [...rows.values()];
    const productIds = [...new Set(all.flatMap((r) => [r.productId, ...(r.kind === 'combo' ? [] : [r.from])]))];
    const promotionIds = [...new Set(all.filter((r) => r.kind === 'combo').map((r) => r.from))];
    const [products, promotions] = await Promise.all([
      this.prisma.product.findMany({ where: { id: { in: productIds } }, select: { id: true, name: true } }),
      this.prisma.promotion.findMany({ where: { id: { in: promotionIds } }, select: { id: true, name: true } }),
    ]);
    const productName = new Map(products.map((p) => [p.id, p.name]));
    const promotionName = new Map(promotions.map((p) => [p.id, p.name]));

    return {
      period: { from: iso(from), to: iso(to), days },
      summary: {
        sales: round(suggestedSales),
        percentOfSales: percent(suggestedSales, totalSales),
        shown,
        added: addedLines,
        acceptance: percent(addedLines, shown),
        combosCompleted,
        comboDiscount: round(comboDiscount),
        byChannel: { online: round(byChannel.online), table: round(byChannel.table), pos: round(byChannel.pos) },
      },
      rows: all
        .map((r) => ({
          kind: r.kind,
          baseId: r.from,
          baseName: (r.kind === 'combo' ? promotionName.get(r.from) : productName.get(r.from)) ?? 'Ya no existe',
          productId: r.productId,
          productName: productName.get(r.productId) ?? (r.name || 'Ya no existe'),
          shown: r.shown,
          added: r.added,
          acceptance: percent(r.added, r.shown),
          sales: round(r.sold),
        }))
        .sort((a, b) => b.sales - a.sales || b.shown - a.shown),
    };
  }
}
