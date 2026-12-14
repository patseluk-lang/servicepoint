-- CreateEnum
CREATE TYPE "Unit" AS ENUM ('PCS', 'M', 'L', 'KG');

-- CreateEnum
CREATE TYPE "InventoryTransactionType" AS ENUM ('RECEIPT', 'WRITE_OFF', 'ADJUSTMENT');

-- CreateTable
CREATE TABLE "spare_parts" (
    "id" UUID NOT NULL,
    "name" TEXT NOT NULL,
    "sku" TEXT NOT NULL,
    "manufacturer" TEXT NOT NULL,
    "unit" "Unit" NOT NULL,
    "quantity_on_hand" DECIMAL(12,3) NOT NULL DEFAULT 0,
    "min_quantity" DECIMAL(12,3) NOT NULL DEFAULT 0,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "spare_parts_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "work_order_parts" (
    "id" UUID NOT NULL,
    "work_order_id" UUID NOT NULL,
    "spare_part_id" UUID NOT NULL,
    "quantity" DECIMAL(12,3) NOT NULL,
    "written_off" BOOLEAN NOT NULL DEFAULT false,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "work_order_parts_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "inventory_transactions" (
    "id" UUID NOT NULL,
    "spare_part_id" UUID NOT NULL,
    "type" "InventoryTransactionType" NOT NULL,
    "quantity" DECIMAL(12,3) NOT NULL,
    "work_order_id" UUID,
    "user_id" UUID NOT NULL,
    "comment" TEXT,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "inventory_transactions_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "spare_parts_sku_key" ON "spare_parts"("sku");

-- CreateIndex
CREATE UNIQUE INDEX "work_order_parts_work_order_id_spare_part_id_key" ON "work_order_parts"("work_order_id", "spare_part_id");

-- CreateIndex
CREATE INDEX "inventory_transactions_spare_part_id_created_at_idx" ON "inventory_transactions"("spare_part_id", "created_at");

-- CreateIndex
CREATE INDEX "inventory_transactions_work_order_id_idx" ON "inventory_transactions"("work_order_id");

-- AddForeignKey
ALTER TABLE "work_order_parts" ADD CONSTRAINT "work_order_parts_work_order_id_fkey" FOREIGN KEY ("work_order_id") REFERENCES "work_orders"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "work_order_parts" ADD CONSTRAINT "work_order_parts_spare_part_id_fkey" FOREIGN KEY ("spare_part_id") REFERENCES "spare_parts"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "inventory_transactions" ADD CONSTRAINT "inventory_transactions_spare_part_id_fkey" FOREIGN KEY ("spare_part_id") REFERENCES "spare_parts"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "inventory_transactions" ADD CONSTRAINT "inventory_transactions_work_order_id_fkey" FOREIGN KEY ("work_order_id") REFERENCES "work_orders"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "inventory_transactions" ADD CONSTRAINT "inventory_transactions_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- Added by hand: Prisma schema cannot express CHECK constraints.
-- Stock can never go below zero, even if application code has a bug.
ALTER TABLE "spare_parts" ADD CONSTRAINT "spare_parts_quantity_on_hand_check" CHECK ("quantity_on_hand" >= 0);
ALTER TABLE "spare_parts" ADD CONSTRAINT "spare_parts_min_quantity_check" CHECK ("min_quantity" >= 0);
ALTER TABLE "work_order_parts" ADD CONSTRAINT "work_order_parts_quantity_check" CHECK ("quantity" > 0);
ALTER TABLE "inventory_transactions" ADD CONSTRAINT "inventory_transactions_quantity_check" CHECK ("quantity" <> 0);
