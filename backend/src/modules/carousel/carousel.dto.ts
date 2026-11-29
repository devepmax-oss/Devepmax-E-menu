import { Type } from 'class-transformer';
import { ArrayMaxSize, IsArray, IsBoolean, IsDateString, IsIn, IsObject, IsOptional, IsString, MaxLength, ValidateIf, ValidateNested } from 'class-validator';
import { LINK_TYPES, SURFACES, type LinkType, type Surface } from './carousel.rules';

/** Anuncio del carrusel. Al crear, el título es obligatorio; al editar, se manda solo lo que cambia. */
export class BannerDto {
  @IsOptional() @IsString() @MaxLength(200) title?: string;
  @IsOptional() @ValidateIf((_, v) => v !== null) @IsString() @MaxLength(300) subtitle?: string | null;
  /** { en: { title, subtitle } } */
  @IsOptional() @ValidateIf((_, v) => v !== null) @IsObject() translations?: Record<string, { title?: string | null; subtitle?: string | null }> | null;
  @IsOptional() @IsBoolean() overlay?: boolean;
  @IsOptional() @IsIn(LINK_TYPES) linkType?: LinkType;
  @IsOptional() @ValidateIf((_, v) => v !== null) @IsString() @MaxLength(40) linkId?: string | null;
  @IsOptional() @IsBoolean() showApp?: boolean;
  @IsOptional() @IsBoolean() showWeb?: boolean;
  @IsOptional() @IsBoolean() showTablet?: boolean;
  @IsOptional() @ValidateIf((_, v) => v !== null) @IsDateString() startsAt?: string | null;
  @IsOptional() @ValidateIf((_, v) => v !== null) @IsDateString() endsAt?: string | null;
  @IsOptional() @IsBoolean() isActive?: boolean;
}

/** Lo del carrusel que se cambia en una promoción (la imagen va aparte). */
export class PromotionBannerDto {
  @IsOptional() @IsBoolean() overlay?: boolean;
  @IsOptional() @IsBoolean() showInCarousel?: boolean;
}

export class CarouselRefDto {
  @IsIn(['banner', 'promotion']) kind: 'banner' | 'promotion';
  @IsString() @MaxLength(40) id: string;
}

export class CarouselOrderDto {
  @IsArray() @ArrayMaxSize(200) @ValidateNested({ each: true }) @Type(() => CarouselRefDto) items: CarouselRefDto[];
}

export class PublicCarouselQueryDto {
  @IsOptional() @IsIn(SURFACES) surface?: Surface;
}
