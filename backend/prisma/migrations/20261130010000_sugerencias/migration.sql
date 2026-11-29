-- Sugerencias ("Va bien con"), "Hazlo combo" y su medición

ALTER TABLE "public"."Product" ADD COLUMN "pairingsAutoFill" BOOLEAN NOT NULL DEFAULT true;

ALTER TABLE "public"."OrderItem" ADD COLUMN "suggestionKind" TEXT,
ADD COLUMN "suggestionFrom" TEXT;

CREATE INDEX "OrderItem_suggestionKind_idx" ON "public"."OrderItem"("suggestionKind");

CREATE TABLE "public"."ProductPairing" (
    "id" TEXT NOT NULL,
    "productId" TEXT NOT NULL,
    "targetProductId" TEXT,
    "targetCategoryId" TEXT,
    "sortOrder" INTEGER NOT NULL DEFAULT 0,

    CONSTRAINT "ProductPairing_pkey" PRIMARY KEY ("id")
);

CREATE INDEX "ProductPairing_productId_idx" ON "public"."ProductPairing"("productId");

ALTER TABLE "public"."ProductPairing" ADD CONSTRAINT "ProductPairing_productId_fkey" FOREIGN KEY ("productId") REFERENCES "public"."Product"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "public"."ProductPairing" ADD CONSTRAINT "ProductPairing_targetProductId_fkey" FOREIGN KEY ("targetProductId") REFERENCES "public"."Product"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "public"."ProductPairing" ADD CONSTRAINT "ProductPairing_targetCategoryId_fkey" FOREIGN KEY ("targetCategoryId") REFERENCES "public"."Category"("id") ON DELETE CASCADE ON UPDATE CASCADE;

CREATE TABLE "public"."SuggestionStat" (
    "id" TEXT NOT NULL,
    "day" DATE NOT NULL,
    "channel" "public"."OrderChannel" NOT NULL,
    "kind" TEXT NOT NULL,
    "fromId" TEXT NOT NULL,
    "productId" TEXT NOT NULL,
    "shown" INTEGER NOT NULL DEFAULT 0,

    CONSTRAINT "SuggestionStat_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "SuggestionStat_day_channel_kind_fromId_productId_key" ON "public"."SuggestionStat"("day", "channel", "kind", "fromId", "productId");
