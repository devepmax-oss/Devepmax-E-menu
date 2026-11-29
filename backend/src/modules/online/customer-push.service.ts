import { Injectable, Logger, OnModuleDestroy, OnModuleInit } from '@nestjs/common';
import { PrismaService } from '../../prisma/prisma.service';
import { DomainEventsService, type DomainEvent } from '../../realtime/domain-events.service';
import { PushService } from '../notifications/push.service';
import { publicStage } from '../orders/public-order.view';
import { SettingsService } from '../settings/settings.service';
import { splitEntry, stageMessage } from './customer-push.rules';

interface OrderLike {
  id: string;
  channel: string;
  status: string;
  number: number;
  fulfillmentType: string;
}

/**
 * Cuando un pedido de la web o de la app cambia de paso (en cocina, listo, en camino, entregado,
 * cancelado), avisa a los teléfonos que lo siguen. Cada paso se avisa una sola vez.
 */
@Injectable()
export class CustomerPushService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(CustomerPushService.name);
  private unsubscribe?: () => void;

  constructor(
    private readonly prisma: PrismaService,
    private readonly events: DomainEventsService,
    private readonly push: PushService,
    private readonly settings: SettingsService,
  ) {}

  onModuleInit() {
    this.unsubscribe = this.events.subscribe((event) => void this.handle(event));
  }

  onModuleDestroy() {
    this.unsubscribe?.();
  }

  private async handle(event: DomainEvent) {
    if (event.name !== 'order.updated' && event.name !== 'order.created') return;
    const order = event.payload as OrderLike;
    if (order.channel !== 'ONLINE' || !this.push.enabled) return;
    const stage = publicStage(order.status);
    try {
      const row = await this.prisma.order.findUnique({ where: { id: order.id }, select: { pushTokens: true, pushStage: true } });
      if (!row || row.pushTokens.length === 0 || row.pushStage === stage) return;
      // Solo el primero que marca este paso envía (dos eventos seguidos no duplican el aviso).
      const claimed = await this.prisma.order.updateMany({
        where: { id: order.id, OR: [{ pushStage: null }, { pushStage: { not: stage } }] },
        data: { pushStage: stage },
      });
      if (claimed.count === 0) return;
      const { name: restaurantName } = await this.settings.get();
      const entries = row.pushTokens.map(splitEntry);
      const dead: string[] = [];
      for (const lang of ['es', 'en'] as const) {
        const tokens = entries.filter((e) => e.lang === lang).map((e) => e.token);
        const message = stageMessage(stage, order.fulfillmentType, order.number, restaurantName, lang);
        if (!tokens.length || !message) continue;
        const result = await this.push.sendToTokens(tokens, { ...message, data: { tag: `order-${order.number}`, stage } });
        dead.push(...result.dead);
      }
      if (dead.length) {
        await this.prisma.order.update({
          where: { id: order.id },
          data: { pushTokens: row.pushTokens.filter((e) => !dead.includes(splitEntry(e).token)) },
        });
      }
    } catch (error) {
      this.logger.error(`No se pudo avisar al cliente del pedido #${order.number}: ${String(error)}`);
    }
  }
}
