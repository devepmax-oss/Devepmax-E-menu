import 'reflect-metadata';
import { Logger, ValidationPipe } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { NestExpressApplication } from '@nestjs/platform-express';
import { DocumentBuilder, SwaggerModule } from '@nestjs/swagger';
import { AppModule } from './app.module';
import { resolve } from 'node:path';
import { installedModules, PLANS } from './common/modules';
import { loadEnv } from './config/env';
import { LOCAL_UPLOADS_ROUTE } from './storage/local.driver';
import { AppSocketIoAdapter } from './realtime/socket-io.adapter';

// Un error asíncrono no atrapado no debe tumbar el servidor del restaurante:
// se registra con su detalle y el servidor sigue atendiendo.
process.on('unhandledRejection', (reason) => {
  new Logger('Proceso').error(`Error no atrapado: ${reason instanceof Error ? reason.stack : String(reason)}`);
});

async function bootstrap(): Promise<void> {
  const env = loadEnv();
  const modules = installedModules();
  const modulesLog = new Logger('Módulos');
  modules.warnings.forEach((w) => modulesLog.warn(w));
  modulesLog.log(`${modules.plan ? PLANS[modules.plan].name : 'Personalizado'}: ${[...modules.enabled].join(', ') || 'solo el núcleo'}`);
  const app = await NestFactory.create<NestExpressApplication>(AppModule, { rawBody: true });

  // Detrás del proxy del hosting, la IP real del cliente viene en X-Forwarded-For.
  if (env.trustProxy > 0) app.set('trust proxy', env.trustProxy);
  app.setGlobalPrefix('api/v1');
  app.useGlobalPipes(
    new ValidationPipe({ whitelist: true, forbidNonWhitelisted: true, transform: true }),
  );
  app.enableCors({ origin: env.corsOrigins, credentials: true });
  // Tiempo real en la misma dirección y puerto que la API (ruta /socket.io).
  app.useWebSocketAdapter(new AppSocketIoAdapter(app, env.corsOrigins));
  app.enableShutdownHooks();

  // En desarrollo las imágenes se sirven desde el propio backend.
  if (env.storage.driver === 'local') {
    app.useStaticAssets(resolve(env.storage.localDir), {
      prefix: `/${LOCAL_UPLOADS_ROUTE}/`,
      maxAge: '7d',
      immutable: true,
    });
  }

  // Documentación y contrato OpenAPI (de aquí se generan los clientes Dart y TS).
  const openApi = SwaggerModule.createDocument(
    app,
    new DocumentBuilder()
      .setTitle('Devepmax E-Menu API')
      .setVersion('1.0')
      .addBearerAuth()
      .build(),
  );
  SwaggerModule.setup('api/docs', app, openApi, { jsonDocumentUrl: 'api/openapi.json' });

  await app.listen(env.port);
  console.log(`Devepmax E-Menu backend escuchando en http://localhost:${env.port}/api/v1`);
  console.log(`Documentación: http://localhost:${env.port}/api/docs`);
  console.log(`Tiempo real (Socket.IO): ws://localhost:${env.port}/socket.io`);
}

void bootstrap();
