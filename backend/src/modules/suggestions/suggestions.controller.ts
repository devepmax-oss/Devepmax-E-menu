import { isModuleEnabled } from '../../common/modules';
import { Body, Controller, Get, HttpCode, Ip, Param, Post, Put } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { OrderChannel } from '@prisma/client';
import { AttemptLimiter } from '../../common/attempt-limiter';
import { Actor, EmployeeActor } from '../../common/auth/actor';
import { AllowActors, CurrentActor, Public, RequirePermissions, RequiresModule } from '../../common/auth/decorators';
import { SeenDto, SetPairingsDto } from './dto/suggestions.dto';
import { SuggestionsService } from './suggestions.service';

@ApiTags('suggestions')
@Controller('suggestions')
export class SuggestionsController {
  /** Avisos de "se mostró" por IP o aparato: de sobra para uso normal, corta el abuso. */
  private readonly seenLimiter = new AttemptLimiter(300, 10 * 60_000);

  constructor(private readonly suggestions: SuggestionsService) {}

  /** "Va bien con" de un plato y lo que la gente pide junto a él. */
  @ApiBearerAuth()
  @RequiresModule('suggestions')
  @AllowActors('employee')
  @RequirePermissions('menu.manage')
  @Get('products/:id')
  get(@Param('id') id: string) {
    return this.suggestions.getForProduct(id);
  }

  @ApiBearerAuth()
  @RequiresModule('suggestions')
  @AllowActors('employee')
  @RequirePermissions('menu.manage')
  @Put('products/:id')
  set(@CurrentActor() actor: EmployeeActor, @Param('id') id: string, @Body() dto: SetPairingsDto) {
    return this.suggestions.setForProduct(actor, id, dto);
  }

  /**
   * La web, la tablet o la Caja avisan qué sugerencias mostraron (para medir cuáles funcionan).
   * Web sin sesión → ONLINE; tablet → TABLET; empleado → POS.
   */
  @Public()
  @Post('seen')
  @HttpCode(204)
  async seen(@Body() dto: SeenDto, @Ip() ip: string, @CurrentActor() actor?: Actor) {
    if (!isModuleEnabled('suggestions')) return;
    const key = actor ? `${actor.kind}:${actor.id}` : `ip:${ip}`;
    this.seenLimiter.assertAllowed(key);
    this.seenLimiter.fail(key);
    const channel: OrderChannel = !actor ? 'ONLINE' : actor.kind === 'device' ? 'TABLET' : 'POS';
    await this.suggestions.recordSeen(channel, dto.items);
  }
}
