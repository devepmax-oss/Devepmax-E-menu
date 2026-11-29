-- Banners y anuncios del carrusel (app, web y tablet de mesa)

CREATE TYPE "public"."BannerLink" AS ENUM ('NONE', 'PRODUCT', 'CATEGORY', 'PROMOTION');

ALTER TABLE "public"."Promotion" ADD COLUMN "bannerImageUrl" TEXT,
ADD COLUMN "bannerOverlay" BOOLEAN NOT NULL DEFAULT true,
ADD COLUMN "showInCarousel" BOOLEAN NOT NULL DEFAULT true,
ADD COLUMN "carouselOrder" INTEGER NOT NULL DEFAULT 0;

CREATE TABLE "public"."Banner" (
    "id" TEXT NOT NULL,
    "title" TEXT NOT NULL,
    "subtitle" TEXT,
    "translations" JSONB,
    "imageUrl" TEXT,
    "overlay" BOOLEAN NOT NULL DEFAULT true,
    "linkType" "public"."BannerLink" NOT NULL DEFAULT 'NONE',
    "linkId" TEXT,
    "showApp" BOOLEAN NOT NULL DEFAULT true,
    "showWeb" BOOLEAN NOT NULL DEFAULT true,
    "showTablet" BOOLEAN NOT NULL DEFAULT true,
    "startsAt" TIMESTAMP(3),
    "endsAt" TIMESTAMP(3),
    "isActive" BOOLEAN NOT NULL DEFAULT true,
    "carouselOrder" INTEGER NOT NULL DEFAULT 0,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "Banner_pkey" PRIMARY KEY ("id")
);

CREATE INDEX "Banner_isActive_idx" ON "public"."Banner"("isActive");
