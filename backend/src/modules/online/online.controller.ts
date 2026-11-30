import { Body, Controller, Get, Headers, HttpCode, Ip, Param, Post, Query } from '@nestjs/common';
import { ApiTags } from '@nestjs/swagger';
import { Public, RequiresModule } from '../../common/auth/decorators';
import { CUSTOMER_TOKEN_HEADER } from '../customers/customer-auth.service';
import { CreateOnlineOrderDto, OnlineQuoteDto, OrderPushDto, SlotsQueryDto } from './dto/online.dto';
import { OnlineService } from './online.service';

/** API pública de la web de pedidos (gopicadera.online). No requiere sesión. */
@ApiTags('online')
@Public()
@Controller('online')
export class OnlineController {
  constructor(private readonly online: OnlineService) {}

  @Get('config')
  config() {
    return this.online.config();
  }

  /** Horas en que se puede programar un pedido (próximos 7 días). */
  @RequiresModule('online')
  @Get('slots')
  slots(@Query() query: SlotsQueryDto) {
    return this.online.slots(query.fulfillmentType);
  }

  @RequiresModule('online')
  @Post('quote')
  @HttpCode(200)
  quote(@Body() dto: OnlineQuoteDto, @Headers(CUSTOMER_TOKEN_HEADER) customerToken?: string) {
    return this.online.quote(dto, customerToken);
  }

  @RequiresModule('online')
  @Post('orders')
  create(@Body() dto: CreateOnlineOrderDto, @Ip() ip: string, @Headers(CUSTOMER_TOKEN_HEADER) customerToken?: string) {
    return this.online.createOrder(dto, ip, customerToken);
  }

  @RequiresModule('online')
  @Get('orders/:code')
  get(@Param('code') code: string) {
    return this.online.getPublic(code);
  }

  /** La app del cliente se suscribe a los avisos push de su pedido (hasta 3 teléfonos). */
  @RequiresModule('online')
  @Post('orders/:code/push')
  @HttpCode(200)
  watch(@Param('code') code: string, @Body() dto: OrderPushDto, @Ip() ip: string) {
    return this.online.watchOrder(code, dto, ip);
  }

  @RequiresModule('online')
  @Post('orders/:code/confirm-payment')
  @HttpCode(200)
  confirmPayment(@Param('code') code: string) {
    return this.online.confirmPayment(code);
  }
}
