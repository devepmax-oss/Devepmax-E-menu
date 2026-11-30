import { Module } from '@nestjs/common';
import { ModulesController } from './modules.controller';
import { SettingsController } from './settings.controller';
import { SettingsService } from './settings.service';

@Module({
  controllers: [SettingsController, ModulesController],
  providers: [SettingsService],
  exports: [SettingsService],
})
export class SettingsModule {}
