import { Controller, Get, Query } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { AllowActors, RequirePermissions, RequiresModule } from '../../common/auth/decorators';
import { DashboardService } from './dashboard.service';
import { KitchenInsightsService } from './kitchen-insights.service';
import { MenuInsightsService } from './menu-insights.service';
import { SuggestionInsightsService } from './suggestion-insights.service';

@ApiTags('dashboard')
@ApiBearerAuth()
@AllowActors('employee')
@RequirePermissions('reports.view')
@RequiresModule('analytics')
@Controller('dashboard')
export class DashboardController {
  constructor(
    private readonly dashboard: DashboardService,
    private readonly menuInsights: MenuInsightsService,
    private readonly kitchenInsights: KitchenInsightsService,
    private readonly suggestionInsights: SuggestionInsightsService,
  ) {}

  /** Cómo va hoy, qué pasa ahora y las alertas. */
  @Get('today')
  today() {
    return this.dashboard.today();
  }

  /** Platos y promociones de un período: ?from=AAAA-MM-DD&to=AAAA-MM-DD (hasta 400 días). */
  @Get('menu')
  menu(@Query('from') from?: string, @Query('to') to?: string) {
    return this.menuInsights.menu(from, to);
  }

  /** Tiempos de cocina de un período: ?from=AAAA-MM-DD&to=AAAA-MM-DD (hasta 400 días). */
  @Get('kitchen')
  kitchen(@Query('from') from?: string, @Query('to') to?: string) {
    return this.kitchenInsights.kitchen(from, to);
  }

  /** Resultado de las sugerencias y "Hazlo combo" de un período (hasta 400 días). */
  @Get('suggestions')
  suggestions(@Query('from') from?: string, @Query('to') to?: string) {
    return this.suggestionInsights.suggestions(from, to);
  }
}
