import { prisma } from '../db.js';
import { ForbiddenError, UnauthorizedError } from '../errors.js';
import { verifyAccessToken } from '../lib/tokens.js';

export async function authenticate(req, res, next) {
  const header = req.get('authorization') ?? '';
  const [scheme, token] = header.split(' ');
  if (scheme !== 'Bearer' || !token) {
    return next(new UnauthorizedError());
  }

  let payload;
  try {
    payload = verifyAccessToken(token);
  } catch {
    return next(new UnauthorizedError('INVALID_TOKEN', 'Access token is invalid or expired'));
  }

  // The user is re-read on every request so that deactivation and role changes apply immediately.
  const user = await prisma.user.findUnique({
    where: { id: payload.sub },
    select: { id: true, email: true, fullName: true, role: true, isActive: true },
  });
  if (!user || !user.isActive) {
    return next(new UnauthorizedError('INVALID_TOKEN', 'Access token is invalid or expired'));
  }

  req.user = user;
  return next();
}

export function requireRole(...roles) {
  return (req, res, next) => {
    if (!roles.includes(req.user.role)) {
      return next(new ForbiddenError());
    }
    return next();
  };
}
