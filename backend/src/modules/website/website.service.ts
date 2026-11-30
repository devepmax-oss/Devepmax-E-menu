import { isModuleEnabled } from '../../common/modules';
import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { EmployeeActor } from '../../common/auth/actor';
import { PrismaService } from '../../prisma/prisma.service';
import { ImageService } from '../../storage/image.service';
import { AuditService } from '../audit/audit.service';
import { GeocodingService } from '../delivery/geocoding.service';
import { SettingsService } from '../settings/settings.service';
import { UpdateWebsiteDto } from './website.dto';
import { MAX_GALLERY, WEB_TEXT_FIELDS, cleanSocialLinks, cleanText, cleanTranslations, reorderGallery } from './website.rules';

const SETTINGS_ID = 1;
const DAY = 86_400_000;
const POPULAR_LIMIT = 8;

/**
 * Contenido de la página web del restaurante: portada, historia, galería, redes y el punto en
 * el mapa. También "Lo más pedido" (de las ventas reales) para el inicio de la web.
 */
@Injectable()
export class WebsiteService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly settings: SettingsService,
    private readonly images: ImageService,
    private readonly audit: AuditService,
    private readonly geocoding: GeocodingService,
  ) {}

  /** Para la app: todo lo editable más la dirección guardada en Ajustes. */
  async get() {
    const s = await this.settings.get();
    return {
      heroImageUrl: s.heroImageUrl,
      heroTitle: s.heroTitle,
      heroSubtitle: s.heroSubtitle,
      aboutTitle: s.aboutTitle,
      aboutText: s.aboutText,
      aboutQuote: s.aboutQuote,
      aboutQuoteAuthor: s.aboutQuoteAuthor,
      translations: (s.webTranslations as Prisma.JsonObject | null) ?? {},
      gallery: s.galleryImages ?? [],
      maxGallery: MAX_GALLERY,
      socialLinks: (s.socialLinks as Prisma.JsonObject | null) ?? {},
      address: { line: s.addressLine, city: s.city, state: s.state, zipCode: s.zipCode, lat: s.lat, lng: s.lng },
    };
  }

  /** Lo que ve la web pública (sin nada interno). */
  async publicContent() {
    const w = await this.get();
    if (!isModuleEnabled('website')) {
      // Sin el módulo la web solo enseña lo de pedir (las secciones vacías no aparecen).
      return {
        heroImageUrl: null,
        heroTitle: null,
        heroSubtitle: null,
        aboutTitle: null,
        aboutText: null,
        aboutQuote: null,
        aboutQuoteAuthor: null,
        translations: null,
        gallery: [] as typeof w.gallery,
        socialLinks: w.socialLinks,
      };
    }
    return {
      heroImageUrl: w.heroImageUrl,
      heroTitle: w.heroTitle,
      heroSubtitle: w.heroSubtitle,
      aboutTitle: w.aboutTitle,
      aboutText: w.aboutText,
      aboutQuote: w.aboutQuote,
      aboutQuoteAuthor: w.aboutQuoteAuthor,
      translations: w.translations,
      gallery: w.gallery,
      socialLinks: w.socialLinks,
    };
  }

  async update(actor: EmployeeActor, dto: UpdateWebsiteDto) {
    const data: Prisma.RestaurantSettingsUpdateInput = {};
    try {
      for (const field of WEB_TEXT_FIELDS) {
        if (dto[field] !== undefined) data[field] = cleanText(field, dto[field]);
      }
      if (dto.translations !== undefined) data.webTranslations = cleanTranslations(dto.translations) as Prisma.InputJsonValue;
      if (dto.socialLinks !== undefined) data.socialLinks = cleanSocialLinks(dto.socialLinks) as Prisma.InputJsonValue;
      if (dto.gallery !== undefined) {
        const current = (await this.settings.get()).galleryImages ?? [];
        data.galleryImages = reorderGallery(current, dto.gallery);
      }
    } catch (e) {
      throw new BadRequestException((e as Error).message);
    }
    await this.prisma.restaurantSettings.update({ where: { id: SETTINGS_ID }, data });
    await this.audit.log(actor, 'website.update', 'settings', String(SETTINGS_ID), { fields: Object.keys(data) });
    return this.get();
  }

  async setHero(actor: EmployeeActor, file: { buffer: Buffer; mimetype: string; size: number }) {
    const current = await this.settings.get();
    const heroImageUrl = await this.images.save('web', file);
    await this.prisma.restaurantSettings.update({ where: { id: SETTINGS_ID }, data: { heroImageUrl } });
    await this.images.remove(current.heroImageUrl);
    await this.audit.log(actor, 'website.hero', 'settings', String(SETTINGS_ID));
    return this.get();
  }

  async removeHero(actor: EmployeeActor) {
    const current = await this.settings.get();
    await this.prisma.restaurantSettings.update({ where: { id: SETTINGS_ID }, data: { heroImageUrl: null } });
    await this.images.remove(current.heroImageUrl);
    await this.audit.log(actor, 'website.hero_removed', 'settings', String(SETTINGS_ID));
    return this.get();
  }

  async addPhoto(actor: EmployeeActor, file: { buffer: Buffer; mimetype: string; size: number }) {
    const current = (await this.settings.get()).galleryImages ?? [];
    if (current.length >= MAX_GALLERY) throw new BadRequestException(`La galería tiene un máximo de ${MAX_GALLERY} fotos`);
    const url = await this.images.save('web', file);
    await this.prisma.restaurantSettings.update({ where: { id: SETTINGS_ID }, data: { galleryImages: [...current, url] } });
    await this.audit.log(actor, 'website.photo_added', 'settings', String(SETTINGS_ID));
    return this.get();
  }

  async removePhoto(actor: EmployeeActor, url: string) {
    const current = (await this.settings.get()).galleryImages ?? [];
    if (!current.includes(url)) throw new NotFoundException('Esa foto no está en la galería');
    await this.prisma.restaurantSettings.update({ where: { id: SETTINGS_ID }, data: { galleryImages: current.filter((u) => u !== url) } });
    await this.images.remove(url);
    await this.audit.log(actor, 'website.photo_removed', 'settings', String(SETTINGS_ID));
    return this.get();
  }

  /** Ubica en el mapa la dirección de Ajustes (OpenStreetMap). */
  async locate(actor: EmployeeActor) {
    const s = await this.settings.get();
    if (!s.addressLine || !s.city || !s.state) {
      throw new BadRequestException('Primero escribe la dirección, ciudad y estado en Ajustes → Contacto y dirección');
    }
    const point = await this.geocoding.geocode({ street: s.addressLine, city: s.city, state: s.state, zipCode: s.zipCode ?? '' }, s.email);
    if (!point) throw new BadRequestException('No encontramos esa dirección en el mapa. Revisa que esté completa.');
    await this.prisma.restaurantSettings.update({ where: { id: SETTINGS_ID }, data: { lat: point.lat, lng: point.lng } });
    await this.audit.log(actor, 'website.located', 'settings', String(SETTINGS_ID));
    return this.get();
  }

  /**
   * Los platos más pedidos (todas las ventas de los últimos 7 días; si hay pocas, 30 días),
   * solo los que se ven en la web. Devuelve el orden, no las cantidades.
   */
  async popular(limit = POPULAR_LIMIT) {
    const visible = await this.prisma.product.findMany({
      where: { isActive: true, visibleOnline: true, category: { isActive: true, visibleOnline: true } },
      select: { id: true },
    });
    const ids = new Set(visible.map((p) => p.id));
    const ranked = async (days: number) => {
      const rows = await this.prisma.orderItem.groupBy({
        by: ['productId'],
        where: {
          status: 'ACTIVE',
          productId: { not: null },
          order: { createdAt: { gte: new Date(Date.now() - days * DAY) }, status: { notIn: ['CANCELLED', 'PENDING_PAYMENT'] } },
        },
        _sum: { quantity: true },
        orderBy: { _sum: { quantity: 'desc' } },
        take: 40,
      });
      return rows.map((r) => r.productId).filter((id): id is string => !!id && ids.has(id));
    };
    let list = await ranked(7);
    if (list.length < 4) list = await ranked(30);
    return { productIds: list.slice(0, Math.min(Math.max(limit, 1), 12)) };
  }
}
