-- Hampers prerequisite: link a hamper to the product row that is bought.
--
-- A hamper is bought through an ordinary inventory.product row (named
-- "Hamper <code>") that points back at its hamper. The hamper migrations after
-- this one read that link (inventory.product.hamper_id) and file the product in
-- category 38, "Hampers". Some databases (Dev) were created before the link
-- existed, so this adds both, and only when they are missing.
--
-- Additive and safe to run twice: no data is changed or removed.

ALTER TABLE "inventory"."product"
    ADD COLUMN IF NOT EXISTS "hamper_id" uuid;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'product_hamper_id_fkey'
          AND conrelid = 'inventory.product'::regclass
    ) THEN
        ALTER TABLE "inventory"."product"
            ADD CONSTRAINT "product_hamper_id_fkey"
            FOREIGN KEY ("hamper_id") REFERENCES "inventory"."hamper" ("id")
            ON DELETE SET NULL;
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS "product_hamper_id_idx"
    ON "inventory"."product" ("hamper_id") WHERE "hamper_id" IS NOT NULL;

-- The category hamper products are filed under. Inactive, so it does not show
-- up as a browse category in the shop: hampers are bought from the Hampers screen.
INSERT INTO "inventory"."category" ("id", "name", "is_active")
SELECT 38, 'Hampers', false
WHERE NOT EXISTS (SELECT 1 FROM "inventory"."category" WHERE "id" = 38);
