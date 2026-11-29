import { Type } from 'class-transformer';
import { ArrayMaxSize, IsArray, IsBoolean, IsIn, IsOptional, IsString, MaxLength, ValidateNested } from 'class-validator';
import { SUGGESTION_KINDS } from '../suggestion.rules';

export class PairingItemDto {
  @IsOptional() @IsString() @MaxLength(40) productId?: string;
  @IsOptional() @IsString() @MaxLength(40) categoryId?: string;
}

export class SetPairingsDto {
  @IsBoolean() autoFill: boolean;
  @IsArray() @ArrayMaxSize(3) @ValidateNested({ each: true }) @Type(() => PairingItemDto) items: PairingItemDto[];
}

/** De dónde salió una línea agregada desde una sugerencia. */
export class SuggestionRefDto {
  @IsIn([...SUGGESTION_KINDS]) kind: string;
  /** Plato al que se sugirió, o la promoción del combo. */
  @IsString() @MaxLength(40) from: string;
}

export class SeenItemDto extends SuggestionRefDto {
  @IsString() @MaxLength(40) productId: string;
}

export class SeenDto {
  @IsArray() @ArrayMaxSize(12) @ValidateNested({ each: true }) @Type(() => SeenItemDto) items: SeenItemDto[];
}
