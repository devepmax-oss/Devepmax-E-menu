import { ArrayMaxSize, IsArray, IsObject, IsOptional, IsString, MaxLength } from 'class-validator';

/** Lo que se edita en Página web. Los textos vacíos se borran; las redes se validan en el servicio. */
export class UpdateWebsiteDto {
  @IsOptional() @IsString() @MaxLength(90) heroTitle?: string | null;
  @IsOptional() @IsString() @MaxLength(220) heroSubtitle?: string | null;
  @IsOptional() @IsString() @MaxLength(90) aboutTitle?: string | null;
  @IsOptional() @IsString() @MaxLength(900) aboutText?: string | null;
  @IsOptional() @IsString() @MaxLength(220) aboutQuote?: string | null;
  @IsOptional() @IsString() @MaxLength(80) aboutQuoteAuthor?: string | null;
  /** { en: { heroTitle, ... } } */
  @IsOptional() @IsObject() translations?: Record<string, unknown>;
  /** { instagram, facebook, tiktok, youtube, x }: usuario o enlace. */
  @IsOptional() @IsObject() socialLinks?: Record<string, unknown>;
  /** Nuevo orden de la galería (las mismas fotos). */
  @IsOptional() @IsArray() @ArrayMaxSize(12) @IsString({ each: true }) gallery?: string[];
}

export class RemovePhotoDto {
  @IsString() @MaxLength(500) url!: string;
}
