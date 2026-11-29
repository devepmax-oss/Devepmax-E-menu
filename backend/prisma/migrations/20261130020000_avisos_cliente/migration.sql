-- Avisos push al cliente de la app de pedidos

ALTER TABLE "public"."Order" ADD COLUMN "pushTokens" TEXT[] DEFAULT ARRAY[]::TEXT[],
ADD COLUMN "pushStage" TEXT;
