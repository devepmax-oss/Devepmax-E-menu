import { createParamDecorator, ExecutionContext, SetMetadata } from '@nestjs/common';
import type { ModuleKey } from '../modules';
import type { AnyPermission } from '../permissions';
import type { Actor, ActorKind } from './actor';

export const IS_PUBLIC_KEY = 'auth:isPublic';
export const PERMISSIONS_KEY = 'auth:permissions';
export const ACTOR_KINDS_KEY = 'auth:actorKinds';
export const MODULES_KEY = 'auth:modules';

/** Ruta accesible sin autenticación. */
export const Public = () => SetMetadata(IS_PUBLIC_KEY, true);

/** Exige todos los permisos indicados. */
export const RequirePermissions = (...permissions: AnyPermission[]) =>
  SetMetadata(PERMISSIONS_KEY, permissions);

/**
 * Exige que estos módulos estén activos en la instalación (variable MODULES). Se puede poner en
 * el controlador y en la ruta: se exigen todos. Si falta alguno responde 403 `module_disabled`.
 */
export const RequiresModule = (...modules: ModuleKey[]) => SetMetadata(MODULES_KEY, modules);

/** Restringe el tipo de identidad (empleado o dispositivo). */
export const AllowActors = (...kinds: ActorKind[]) => SetMetadata(ACTOR_KINDS_KEY, kinds);

/** Inyecta la identidad autenticada en el handler. */
export const CurrentActor = createParamDecorator(
  (_data: unknown, ctx: ExecutionContext): Actor | undefined => ctx.switchToHttp().getRequest().actor,
);
