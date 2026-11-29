import { CouponsModule } from '../coupons/coupons.module';
import { CustomersModule } from '../customers/customers.module';
import { Module } from '@nestjs/common';
import { WebsiteModule } from '../website/website.module';
import { DeliveryModule } from '../delivery/delivery.module';
import { OrdersModule } from '../orders/orders.module';
import { PaymentsModule } from '../payments/payments.module';
import { PromotionsModule } from '../promotions/promotions.module';
import { SettingsModule } from '../settings/settings.module';
import { OnlineController } from './online.controller';
import { CustomerPushService } from './customer-push.service';
import { OnlineService } from './online.service';

@Module({
  imports: [CouponsModule, CustomersModule, DeliveryModule, OrdersModule, PaymentsModule, PromotionsModule, SettingsModule, WebsiteModule],
  controllers: [OnlineController],
  providers: [OnlineService, CustomerPushService],
})
export class OnlineModule {}
