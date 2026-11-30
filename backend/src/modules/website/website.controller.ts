import { BadRequestException, Body, Controller, Delete, Get, HttpCode, Patch, Post, Query, UploadedFile, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { ApiBearerAuth, ApiBody, ApiConsumes, ApiTags } from '@nestjs/swagger';
import { EmployeeActor } from '../../common/auth/actor';
import { AllowActors, CurrentActor, Public, RequirePermissions, RequiresModule } from '../../common/auth/decorators';
import { MAX_IMAGE_BYTES } from '../../storage/image.service';
import { RemovePhotoDto, UpdateWebsiteDto } from './website.dto';
import { WebsiteService } from './website.service';

const upload = FileInterceptor('file', { limits: { fileSize: MAX_IMAGE_BYTES, files: 1 } });

@ApiTags('website')
@Controller('website')
export class WebsiteController {
  constructor(private readonly website: WebsiteService) {}

  /** Los platos más pedidos que se ven en la web (solo el orden). */
  @Public()
  @Get('popular')
  popular(@Query('limit') limit?: string) {
    return this.website.popular(Number(limit) || undefined);
  }

  @ApiBearerAuth()
  @RequiresModule('website')
  @AllowActors('employee')
  @RequirePermissions('settings.manage')
  @Get()
  get() {
    return this.website.get();
  }

  @ApiBearerAuth()
  @RequiresModule('website')
  @AllowActors('employee')
  @RequirePermissions('settings.manage')
  @Patch()
  update(@CurrentActor() actor: EmployeeActor, @Body() dto: UpdateWebsiteDto) {
    return this.website.update(actor, dto);
  }

  @ApiBearerAuth()
  @ApiConsumes('multipart/form-data')
  @ApiBody({ schema: { type: 'object', properties: { file: { type: 'string', format: 'binary' } } } })
  @RequiresModule('website')
  @AllowActors('employee')
  @RequirePermissions('settings.manage')
  @Post('hero')
  @HttpCode(200)
  @UseInterceptors(upload)
  setHero(@CurrentActor() actor: EmployeeActor, @UploadedFile() file?: Express.Multer.File) {
    if (!file) throw new BadRequestException('Falta la imagen (campo "file")');
    return this.website.setHero(actor, file);
  }

  @ApiBearerAuth()
  @RequiresModule('website')
  @AllowActors('employee')
  @RequirePermissions('settings.manage')
  @Delete('hero')
  removeHero(@CurrentActor() actor: EmployeeActor) {
    return this.website.removeHero(actor);
  }

  @ApiBearerAuth()
  @ApiConsumes('multipart/form-data')
  @ApiBody({ schema: { type: 'object', properties: { file: { type: 'string', format: 'binary' } } } })
  @RequiresModule('website')
  @AllowActors('employee')
  @RequirePermissions('settings.manage')
  @Post('gallery')
  @HttpCode(200)
  @UseInterceptors(upload)
  addPhoto(@CurrentActor() actor: EmployeeActor, @UploadedFile() file?: Express.Multer.File) {
    if (!file) throw new BadRequestException('Falta la imagen (campo "file")');
    return this.website.addPhoto(actor, file);
  }

  @ApiBearerAuth()
  @RequiresModule('website')
  @AllowActors('employee')
  @RequirePermissions('settings.manage')
  @Post('gallery/remove')
  @HttpCode(200)
  removePhoto(@CurrentActor() actor: EmployeeActor, @Body() dto: RemovePhotoDto) {
    return this.website.removePhoto(actor, dto.url);
  }

  /** Ubica en el mapa la dirección de Ajustes. */
  @ApiBearerAuth()
  @RequiresModule('website')
  @AllowActors('employee')
  @RequirePermissions('settings.manage')
  @Post('locate')
  @HttpCode(200)
  locate(@CurrentActor() actor: EmployeeActor) {
    return this.website.locate(actor);
  }
}
