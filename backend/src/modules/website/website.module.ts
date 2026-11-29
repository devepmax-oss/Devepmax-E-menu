import { Module } from '@nestjs/common';
import { GeocodingService } from '../delivery/geocoding.service';
import { SettingsModule } from '../settings/settings.module';
import { WebsiteController } from './website.controller';
import { WebsiteService } from './website.service';

@Module({
  imports: [SettingsModule],
  controllers: [WebsiteController],
  providers: [WebsiteService, GeocodingService],
  exports: [WebsiteService],
})
export class WebsiteModule {}
