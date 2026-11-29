-- Página web del restaurante: portada, historia, galería y textos en inglés
ALTER TABLE "public"."RestaurantSettings" ADD COLUMN     "heroImageUrl" TEXT,
ADD COLUMN     "heroTitle" TEXT,
ADD COLUMN     "heroSubtitle" TEXT,
ADD COLUMN     "aboutTitle" TEXT,
ADD COLUMN     "aboutText" TEXT,
ADD COLUMN     "aboutQuote" TEXT,
ADD COLUMN     "aboutQuoteAuthor" TEXT,
ADD COLUMN     "webTranslations" JSONB,
ADD COLUMN     "galleryImages" TEXT[];

-- Etiquetas de cada plato para los filtros de la web (vegetariano, vegano, picante)
ALTER TABLE "public"."Product" ADD COLUMN     "tags" TEXT[];
