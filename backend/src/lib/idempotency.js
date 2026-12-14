import { prisma } from '../db.js';
import { AppError } from '../errors.js';

const HEADER = 'Idempotency-Key';
const KEY_PATTERN = /^[A-Za-z0-9_-]{8,100}$/;

async function findStored(userId, key) {
  return prisma.idempotencyKey.findUnique({ where: { key_userId: { key, userId } } });
}

function replay(stored, req) {
  if (stored.method !== req.method || stored.path !== req.originalUrl) {
    throw new AppError(
      422,
      'IDEMPOTENCY_KEY_REUSED',
      'This Idempotency-Key was already used for a different request',
    );
  }
  return { status: stored.responseStatus, body: stored.responseBody, replayed: true };
}

// Runs `operation(tx)` in one transaction. With an Idempotency-Key header the result is stored
// in the same transaction, and a repeated request with the same key gets the stored result
// instead of running the operation again.
export async function runIdempotent(req, operation) {
  const key = req.get(HEADER);
  if (key === undefined) {
    return prisma.$transaction(operation);
  }
  if (!KEY_PATTERN.test(key)) {
    throw new AppError(400, 'INVALID_IDEMPOTENCY_KEY', `${HEADER} must be 8 to 100 letters, digits, - or _`);
  }

  const userId = req.user.id;
  const stored = await findStored(userId, key);
  if (stored) {
    return replay(stored, req);
  }

  try {
    return await prisma.$transaction(async (tx) => {
      const result = await operation(tx);
      const body = JSON.parse(JSON.stringify(result.body));
      await tx.idempotencyKey.create({
        data: {
          key,
          userId,
          method: req.method,
          path: req.originalUrl,
          responseStatus: result.status,
          responseBody: body,
        },
      });
      return { ...result, body };
    });
  } catch (err) {
    // A parallel request with the same key may have finished first. Its stored result wins.
    const isRace = err.code === 'P2002' || (err instanceof AppError && err.status === 409);
    if (isRace) {
      const winner = await findStored(userId, key);
      if (winner) {
        return replay(winner, req);
      }
    }
    throw err;
  }
}

export function sendResult(res, result) {
  if (result.replayed) {
    res.set('Idempotent-Replayed', 'true');
  }
  res.status(result.status).json(result.body);
}
