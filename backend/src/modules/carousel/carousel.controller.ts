import { isModuleEnabled } from '../../common/modules';
import { BadRequestException, Body, Controller, Delete, Get, HttpCode, Param, Patch, Post, Put, Query, UploadedFile, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { ApiBearerAuth, ApiBody, ApiConsumes, ApiTags } from '@nestjs/swagger';
import { EmployeeActor } from '../../common/auth/actor';
import { AllowActors, CurrentActor, Public, RequirePermissions, RequiresModule } from '../../common/auth/decorators';
import { MAX_IMAGE_BYTES } from '../../storage/image.service';
import { BannerDto, CarouselOrderDto, PromotionBannerDto, PublicCarouselQueryDto } from './carousel.dto';
import { CarouselService } from './carousel.service';

const upload = FileInterceptor('file', { limits: { fileSize: MAX_IMAGE_BYTES, files: 1 } });
const fileBody = { schema: { type: 'object', properties: { file: { type: 'string', format: 'binary' } } } };

@ApiTags('carousel')
@Controller('carousel')
export class CarouselController {
  constructor(private readonly carousel: CarouselService) {}

  /** Lo que ve el cliente arriba en la app, la web o la tablet de mesa. */
  @Public()
  @Get('public')
  publicCarousel(@Query() query: PublicCarouselQueryDto) {
    // Sin el módulo, lista vacía: la app y la web muestran sus promociones como antes.
    if (!isModuleEnabled('carousel')) return { slides: [] };
    return this.carousel.publicCarousel(query.surface ?? 'web');
  }

  @ApiBearerAuth()
  @RequiresModule('carousel')
  @AllowActors('employee')
  @RequirePermissions('menu.manage')
  @Get()
  list() {
    return this.carousel.list();
  }

  @ApiBearerAuth()
  @RequiresModule('carousel')
  @AllowActors('employee')
  @RequirePermissions('menu.manage')
  @Put('order')
  reorder(@CurrentActor() actor: EmployeeActor, @Body() dto: CarouselOrderDto) {
    return this.carousel.reorder(actor, dto);
  }

  // ---------- Anuncios ----------

  @ApiBearerAuth()
  @RequiresModule('carousel')
  @AllowActors('employee')
  @RequirePermissions('menu.manage')
  @Post('banners')
  createBanner(@CurrentActor() actor: EmployeeActor, @Body() dto: BannerDto) {
    return this.carousel.createBanner(actor, dto);
  }

  @ApiBearerAuth()
  @RequiresModule('carousel')
  @AllowActors('employee')
  @RequirePermissions('menu.manage')
  @Patch('banners/:id')
  updateBanner(@CurrentActor() actor: EmployeeActor, @Param('id') id: string, @Body() dto: BannerDto) {
    return this.carousel.updateBanner(actor, id, dto);
  }

  @ApiBearerAuth()
  @RequiresModule('carousel')
  @AllowActors('employee')
  @RequirePermissions('menu.manage')
  @Delete('banners/:id')
  removeBanner(@CurrentActor() actor: EmployeeActor, @Param('id') id: string) {
    return this.carousel.removeBanner(actor, id);
  }

  @ApiBearerAuth()
  @ApiConsumes('multipart/form-data')
  @ApiBody(fileBody)
  @RequiresModule('carousel')
  @AllowActors('employee')
  @RequirePermissions('menu.manage')
  @Post('banners/:id/image')
  @HttpCode(200)
  @UseInterceptors(upload)
  setBannerImage(@CurrentActor() actor: EmployeeActor, @Param('id') id: string, @UploadedFile() file?: Express.Multer.File) {
    if (!file) throw new BadRequestException('Falta la imagen (campo "file")');
    return this.carousel.setBannerImage(actor, id, file);
  }

  @ApiBearerAuth()
  @RequiresModule('carousel')
  @AllowActors('employee')
  @RequirePermissions('menu.manage')
  @Delete('banners/:id/image')
  removeBannerImage(@CurrentActor() actor: EmployeeActor, @Param('id') id: string) {
    return this.carousel.removeBannerImage(actor, id);
  }

  // ---------- Promociones ----------

  @ApiBearerAuth()
  @RequiresModule('carousel')
  @AllowActors('employee')
  @RequirePermissions('menu.manage')
  @Get('promotions/:id')
  promotionBanner(@Param('id') id: string) {
    return this.carousel.promotionBanner(id);
  }

  @ApiBearerAuth()
  @RequiresModule('carousel')
  @AllowActors('employee')
  @RequirePermissions('menu.manage')
  @Patch('promotions/:id')
  updatePromotionBanner(@CurrentActor() actor: EmployeeActor, @Param('id') id: string, @Body() dto: PromotionBannerDto) {
    return this.carousel.updatePromotionBanner(actor, id, dto);
  }

  @ApiBearerAuth()
  @ApiConsumes('multipart/form-data')
  @ApiBody(fileBody)
  @RequiresModule('carousel')
  @AllowActors('employee')
  @RequirePermissions('menu.manage')
  @Post('promotions/:id/image')
  @HttpCode(200)
  @UseInterceptors(upload)
  setPromotionImage(@CurrentActor() actor: EmployeeActor, @Param('id') id: string, @UploadedFile() file?: Express.Multer.File) {
    if (!file) throw new BadRequestException('Falta la imagen (campo "file")');
    return this.carousel.setPromotionImage(actor, id, file);
  }

  @ApiBearerAuth()
  @RequiresModule('carousel')
  @AllowActors('employee')
  @RequirePermissions('menu.manage')
  @Delete('promotions/:id/image')
  removePromotionImage(@CurrentActor() actor: EmployeeActor, @Param('id') id: string) {
    return this.carousel.removePromotionImage(actor, id);
  }
}
