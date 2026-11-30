import { isModuleEnabled } from '../../common/modules';
import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { EmployeeActor } from '../../common/auth/actor';
import { PrismaService } from '../../prisma/prisma.service';
import { ImageService } from '../../storage/image.service';
import { AuditService } from '../audit/audit.service';
import { promotionState } from '../promotions/promotions.service';
import { BannerDto, CarouselOrderDto, PromotionBannerDto } from './carousel.dto';
import {
  BannerRow,
  LinkTargets,
  MAX_SLIDES,
  Surface,
  assertDates,
  assertSurfaces,
  bannerState,
  buildCarousel,
  channelFor,
  cleanBannerTranslations,
  cleanLink,
  cleanSubtitle,
  cleanTitle,
  orderPlan,
  slideTranslations,
} from './carousel.rules';

type Channel = 'online' | 'dine_in';
type File = { buffer: Buffer; mimetype: string; size: number };

function activePromotionWhere(channel: Channel, now: Date): Prisma.PromotionWhereInput {
  return {
    isActive: true,
    requiresCoupon: false,
    ...(channel === 'online' ? { appliesOnline: true } : { appliesDineIn: true }),
    AND: [{ OR: [{ startsAt: null }, { startsAt: { lte: now } }] }, { OR: [{ endsAt: null }, { endsAt: { gt: now } }] }],
  };
}

const date = (v: string | null | undefined): Date | null | undefined => (v === undefined ? undefined : v === null ? null : new Date(v));

/**
 * Carrusel de la app, la web y la tablet: anuncios (sin descuento) y promociones con imagen
 * opcional, en el orden que elige el restaurante en Staff → Promociones → Carrusel.
 */
@Injectable()
export class CarouselService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly images: ImageService,
    private readonly audit: AuditService,
  ) {}

  // ---------- Lo que ve el cliente ----------

  async publicCarousel(surface: Surface) {
    const now = new Date();
    const channel = channelFor(surface);
    const visible = channel === 'online' ? { visibleOnline: true } : { visibleDineIn: true };
    const [banners, promos] = await Promise.all([
      this.prisma.banner.findMany({ where: { isActive: true } }),
      !isModuleEnabled('promotions') ? Promise.resolve([]) : this.prisma.promotion.findMany({
        where: { ...activePromotionWhere(channel, now), showInCarousel: true },
        select: { id: true, name: true, description: true, translations: true, bannerImageUrl: true, bannerOverlay: true, carouselOrder: true, priority: true, createdAt: true },
      }),
    ]);
    const ids = (type: BannerRow['linkType']) => [...new Set(banners.filter((b) => b.linkType === type && b.linkId).map((b) => b.linkId as string))];
    const [products, categories, promotions] = await Promise.all([
      ids('PRODUCT').length
        ? this.prisma.product.findMany({ where: { id: { in: ids('PRODUCT') }, isActive: true, isAvailable: true, ...visible, category: { isActive: true, ...visible } }, select: { id: true } })
        : [],
      ids('CATEGORY').length ? this.prisma.category.findMany({ where: { id: { in: ids('CATEGORY') }, isActive: true, ...visible }, select: { id: true } }) : [],
      ids('PROMOTION').length ? this.prisma.promotion.findMany({ where: { id: { in: ids('PROMOTION') }, ...activePromotionWhere(channel, now) }, select: { id: true } }) : [],
    ]);
    const targets: LinkTargets = {
      products: new Set(products.map((p) => p.id)),
      categories: new Set(categories.map((c) => c.id)),
      promotions: new Set(promotions.map((p) => p.id)),
    };
    return { slides: buildCarousel(banners, promos, surface, targets, now) };
  }

  // ---------- Staff ----------

  /** Todo lo del carrusel, en orden, con su estado. Los anuncios terminados van al final. */
  async list() {
    const now = new Date();
    const [banners, promos] = await Promise.all([
      this.prisma.banner.findMany(),
      this.prisma.promotion.findMany({
        where: { showInCarousel: true, requiresCoupon: false },
        select: {
          id: true, name: true, description: true, translations: true, bannerImageUrl: true, bannerOverlay: true, carouselOrder: true,
          priority: true, createdAt: true, isActive: true, startsAt: true, endsAt: true, appliesDineIn: true, appliesOnline: true,
        },
      }),
    ]);
    const names = await this.linkNames(banners);
    const items = [
      ...banners.map((b) => ({
        kind: 'banner' as const,
        id: b.id,
        title: b.title,
        subtitle: b.subtitle,
        translations: slideTranslations(b.translations),
        imageUrl: b.imageUrl,
        overlay: b.overlay,
        state: bannerState(b, now),
        startsAt: b.startsAt,
        endsAt: b.endsAt,
        carouselOrder: b.carouselOrder,
        priority: 0,
        createdAt: b.createdAt,
        linkType: b.linkType,
        linkId: b.linkId,
        linkName: b.linkId ? (names.get(`${b.linkType}:${b.linkId}`) ?? null) : null,
        showApp: b.showApp,
        showWeb: b.showWeb,
        showTablet: b.showTablet,
      })),
      ...promos.map((p) => ({
        kind: 'promotion' as const,
        id: p.id,
        title: p.name,
        subtitle: p.description,
        translations: slideTranslations(p.translations, 'name', 'description'),
        imageUrl: p.bannerImageUrl,
        overlay: p.bannerOverlay,
        state: promotionState(p, now),
        startsAt: p.startsAt,
        endsAt: p.endsAt,
        carouselOrder: p.carouselOrder,
        priority: p.priority,
        createdAt: p.createdAt,
        linkType: 'PROMOTION' as const,
        linkId: p.id,
        linkName: null,
        showApp: p.appliesOnline,
        showWeb: p.appliesOnline,
        showTablet: p.appliesDineIn,
      })),
    ];
    const done = (s: string) => s === 'EXPIRED' || s === 'INACTIVE';
    items.sort(
      (a, b) =>
        Number(done(a.state)) - Number(done(b.state)) ||
        a.carouselOrder - b.carouselOrder ||
        b.priority - a.priority ||
        b.createdAt.getTime() - a.createdAt.getTime(),
    );
    return { maxSlides: MAX_SLIDES, items };
  }

  async createBanner(actor: EmployeeActor, dto: BannerDto) {
    if (dto.title === undefined) throw new BadRequestException('Escribe el título del anuncio');
    const surfaces = { showApp: dto.showApp ?? true, showWeb: dto.showWeb ?? true, showTablet: dto.showTablet ?? true };
    assertSurfaces(surfaces);
    const startsAt = date(dto.startsAt) ?? null;
    const endsAt = date(dto.endsAt) ?? null;
    assertDates(startsAt, endsAt);
    const link = cleanLink(dto.linkType ?? 'NONE', dto.linkId);
    await this.assertLink(link.linkType, link.linkId);
    const translations = cleanBannerTranslations(dto.translations);
    const banner = await this.prisma.banner.create({
      data: {
        title: cleanTitle(dto.title),
        subtitle: cleanSubtitle(dto.subtitle),
        translations: translations ?? Prisma.DbNull,
        overlay: dto.overlay ?? true,
        ...link,
        ...surfaces,
        startsAt,
        endsAt,
        isActive: dto.isActive ?? true,
        carouselOrder: (await this.maxOrder()) + 1,
      },
    });
    await this.audit.log(actor, 'carousel.banner_created', 'banner', banner.id);
    return { createdId: banner.id, ...(await this.list()) };
  }

  async updateBanner(actor: EmployeeActor, id: string, dto: BannerDto) {
    const current = await this.banner(id);
    const surfaces = {
      showApp: dto.showApp ?? current.showApp,
      showWeb: dto.showWeb ?? current.showWeb,
      showTablet: dto.showTablet ?? current.showTablet,
    };
    assertSurfaces(surfaces);
    const startsAt = date(dto.startsAt);
    const endsAt = date(dto.endsAt);
    assertDates(startsAt === undefined ? current.startsAt : startsAt, endsAt === undefined ? current.endsAt : endsAt);
    const data: Prisma.BannerUpdateInput = { ...surfaces };
    if (dto.title !== undefined) data.title = cleanTitle(dto.title);
    if (dto.subtitle !== undefined) data.subtitle = cleanSubtitle(dto.subtitle);
    if (dto.translations !== undefined) data.translations = cleanBannerTranslations(dto.translations) ?? Prisma.DbNull;
    if (dto.overlay !== undefined) data.overlay = dto.overlay;
    if (startsAt !== undefined) data.startsAt = startsAt;
    if (endsAt !== undefined) data.endsAt = endsAt;
    if (dto.isActive !== undefined) data.isActive = dto.isActive;
    if (dto.linkType !== undefined || dto.linkId !== undefined) {
      const link = cleanLink(dto.linkType ?? current.linkType, dto.linkId === undefined ? current.linkId : dto.linkId);
      await this.assertLink(link.linkType, link.linkId);
      data.linkType = link.linkType;
      data.linkId = link.linkId;
    }
    await this.prisma.banner.update({ where: { id }, data });
    await this.audit.log(actor, 'carousel.banner_updated', 'banner', id, { fields: Object.keys(dto) });
    return this.list();
  }

  async removeBanner(actor: EmployeeActor, id: string) {
    const current = await this.banner(id);
    await this.prisma.banner.delete({ where: { id } });
    await this.images.remove(current.imageUrl);
    await this.audit.log(actor, 'carousel.banner_removed', 'banner', id);
    return this.list();
  }

  async setBannerImage(actor: EmployeeActor, id: string, file: File) {
    const current = await this.banner(id);
    const imageUrl = await this.images.save('banners', file);
    await this.prisma.banner.update({ where: { id }, data: { imageUrl } });
    await this.images.remove(current.imageUrl);
    await this.audit.log(actor, 'carousel.banner_image', 'banner', id);
    return this.list();
  }

  async removeBannerImage(actor: EmployeeActor, id: string) {
    const current = await this.banner(id);
    await this.prisma.banner.update({ where: { id }, data: { imageUrl: null } });
    await this.images.remove(current.imageUrl);
    await this.audit.log(actor, 'carousel.banner_image_removed', 'banner', id);
    return this.list();
  }

  // ---------- Promociones en el carrusel ----------

  async promotionBanner(id: string) {
    const p = await this.prisma.promotion.findUnique({
      where: { id },
      select: { id: true, bannerImageUrl: true, bannerOverlay: true, showInCarousel: true },
    });
    if (!p) throw new NotFoundException('Promoción no encontrada');
    return { id: p.id, imageUrl: p.bannerImageUrl, overlay: p.bannerOverlay, showInCarousel: p.showInCarousel };
  }

  async updatePromotionBanner(actor: EmployeeActor, id: string, dto: PromotionBannerDto) {
    await this.promotionBanner(id);
    await this.prisma.promotion.update({
      where: { id },
      data: {
        ...(dto.overlay !== undefined ? { bannerOverlay: dto.overlay } : {}),
        ...(dto.showInCarousel !== undefined ? { showInCarousel: dto.showInCarousel } : {}),
      },
    });
    await this.audit.log(actor, 'carousel.promotion_updated', 'promotion', id, { fields: Object.keys(dto) });
    return this.promotionBanner(id);
  }

  async setPromotionImage(actor: EmployeeActor, id: string, file: File) {
    const current = await this.promotionBanner(id);
    const bannerImageUrl = await this.images.save('banners', file);
    await this.prisma.promotion.update({ where: { id }, data: { bannerImageUrl } });
    await this.images.remove(current.imageUrl);
    await this.audit.log(actor, 'carousel.promotion_image', 'promotion', id);
    return this.promotionBanner(id);
  }

  async removePromotionImage(actor: EmployeeActor, id: string) {
    const current = await this.promotionBanner(id);
    await this.prisma.promotion.update({ where: { id }, data: { bannerImageUrl: null } });
    await this.images.remove(current.imageUrl);
    await this.audit.log(actor, 'carousel.promotion_image_removed', 'promotion', id);
    return this.promotionBanner(id);
  }

  async reorder(actor: EmployeeActor, dto: CarouselOrderDto) {
    const plan = orderPlan(dto.items);
    await this.prisma.$transaction(
      plan.map((p) =>
        p.kind === 'banner'
          ? this.prisma.banner.updateMany({ where: { id: p.id }, data: { carouselOrder: p.order } })
          : this.prisma.promotion.updateMany({ where: { id: p.id }, data: { carouselOrder: p.order } }),
      ),
    );
    await this.audit.log(actor, 'carousel.reordered', 'carousel', 'carousel', { count: plan.length });
    return this.list();
  }

  // ---------- Ayudantes ----------

  private async banner(id: string) {
    const b = await this.prisma.banner.findUnique({ where: { id } });
    if (!b) throw new NotFoundException('Anuncio no encontrado');
    return b;
  }

  private async maxOrder(): Promise<number> {
    const [b, p] = await Promise.all([
      this.prisma.banner.aggregate({ _max: { carouselOrder: true } }),
      this.prisma.promotion.aggregate({ _max: { carouselOrder: true } }),
    ]);
    return Math.max(b._max.carouselOrder ?? 0, p._max.carouselOrder ?? 0);
  }

  private async assertLink(type: BannerRow['linkType'], id: string | null) {
    if (type === 'NONE' || !id) return;
    const found =
      type === 'PRODUCT'
        ? await this.prisma.product.findFirst({ where: { id, isActive: true }, select: { id: true } })
        : type === 'CATEGORY'
          ? await this.prisma.category.findFirst({ where: { id, isActive: true }, select: { id: true } })
          : await this.prisma.promotion.findFirst({ where: { id }, select: { id: true } });
    if (!found) {
      const what = type === 'PRODUCT' ? 'El plato' : type === 'CATEGORY' ? 'La categoría' : 'La promoción';
      throw new BadRequestException(`${what} que elegiste ya no existe`);
    }
  }

  private async linkNames(banners: { linkType: BannerRow['linkType']; linkId: string | null }[]) {
    const ids = (type: BannerRow['linkType']) => [...new Set(banners.filter((b) => b.linkType === type && b.linkId).map((b) => b.linkId as string))];
    const [products, categories, promotions] = await Promise.all([
      this.prisma.product.findMany({ where: { id: { in: ids('PRODUCT') } }, select: { id: true, name: true } }),
      this.prisma.category.findMany({ where: { id: { in: ids('CATEGORY') } }, select: { id: true, name: true } }),
      this.prisma.promotion.findMany({ where: { id: { in: ids('PROMOTION') } }, select: { id: true, name: true } }),
    ]);
    const names = new Map<string, string>();
    for (const p of products) names.set(`PRODUCT:${p.id}`, p.name);
    for (const c of categories) names.set(`CATEGORY:${c.id}`, c.name);
    for (const p of promotions) names.set(`PROMOTION:${p.id}`, p.name);
    return names;
  }
}
