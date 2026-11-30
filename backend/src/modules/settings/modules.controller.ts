import { Controller, Get } from '@nestjs/common';
import { ApiTags } from '@nestjs/swagger';
import { Public } from '../../common/auth/decorators';
import { modulesView } from '../../common/modules';

/**
 * Plan y módulos de esta instalación (los fija Devepmax con la variable MODULES). Público: no trae
 * nada privado y las apps lo leen antes de entrar para esconder lo que no está activo.
 */
@ApiTags('modules')
@Controller('modules')
export class ModulesController {
  @Public()
  @Get()
  list() {
    return modulesView();
  }
}
