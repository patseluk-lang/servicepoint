import { prisma } from '../../db.js';
import { ConflictError, NotFoundError } from '../../errors.js';
import { paginated, toSkipTake } from '../../lib/pagination.js';
import { toDecimalString, toNumber } from '../../lib/quantity.js';

export function presentPart(part) {
  const quantityOnHand = toNumber(part.quantityOnHand);
  const minQuantity = toNumber(part.minQuantity);
  return { ...part, quantityOnHand, minQuantity, isLow: quantityOnHand <= minQuantity };
}

function presentTransaction(txn) {
  return { ...txn, quantity: toNumber(txn.quantity) };
}

export async function listParts(query) {
  const where = {};
  if (query.search) {
    where.OR = [
      { name: { contains: query.search, mode: 'insensitive' } },
      { sku: { contains: query.search, mode: 'insensitive' } },
    ];
  }

  if (query.lowStock) {
    // Comparing two columns of the same row is not expressible in a Prisma where clause.
    const low = await prisma.$queryRaw`SELECT id FROM spare_parts WHERE quantity_on_hand <= min_quantity`;
    where.id = { in: low.map((row) => row.id) };
  }

  const [items, total] = await prisma.$transaction([
    prisma.sparePart.findMany({ where, orderBy: { [query.sort]: query.order }, ...toSkipTake(query) }),
    prisma.sparePart.count({ where }),
  ]);
  return paginated(items.map(presentPart), total, query);
}

export async function createPart(tx, input) {
  try {
    const part = await tx.sparePart.create({
      data: { ...input, minQuantity: toDecimalString(input.minQuantity) },
    });
    return presentPart(part);
  } catch (err) {
    if (err.code === 'P2002') {
      throw new ConflictError('SKU_TAKEN', 'A spare part with this SKU already exists');
    }
    throw err;
  }
}

// Changes the stock of one part. The conditional update is atomic, so parallel requests cannot
// take the stock below zero; the CHECK constraint in the database is the second line of defence.
export async function changeStock(tx, { sparePartId, delta }) {
  const amount = toDecimalString(Math.abs(delta));
  const { count } = await tx.sparePart.updateMany({
    where: delta < 0 ? { id: sparePartId, quantityOnHand: { gte: amount } } : { id: sparePartId },
    data: { quantityOnHand: delta < 0 ? { decrement: amount } : { increment: amount } },
  });
  return count === 1;
}

export async function recordTransaction(tx, user, input) {
  const part = await tx.sparePart.findUnique({ where: { id: input.sparePartId } });
  if (!part) {
    throw new NotFoundError('Spare part not found');
  }

  const changed = await changeStock(tx, { sparePartId: part.id, delta: input.quantity });
  if (!changed) {
    throw new ConflictError('INSUFFICIENT_STOCK', 'The adjustment would make the stock negative', {
      items: [{ sparePartId: part.id, sku: part.sku, requested: -input.quantity, onHand: toNumber(part.quantityOnHand) }],
    });
  }

  const transaction = await tx.inventoryTransaction.create({
    data: {
      sparePartId: part.id,
      type: input.type,
      quantity: toDecimalString(input.quantity),
      comment: input.comment,
      userId: user.id,
    },
  });
  const updated = await tx.sparePart.findUnique({ where: { id: part.id } });
  return { transaction: presentTransaction(transaction), sparePart: presentPart(updated) };
}
