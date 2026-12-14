import bcrypt from 'bcryptjs';
import { prisma } from '../../db.js';
import { UnauthorizedError } from '../../errors.js';
import {
  generateRefreshToken,
  hashToken,
  refreshTokenExpiry,
  signAccessToken,
} from '../../lib/tokens.js';
import { PASSWORD_ROUNDS, publicUserSelect } from '../users/users.service.js';

// Compared against when the email is unknown, so that response time does not reveal which emails exist.
const DUMMY_HASH = bcrypt.hashSync('dummy-password-for-timing', PASSWORD_ROUNDS);

function invalidCredentials() {
  return new UnauthorizedError('INVALID_CREDENTIALS', 'Email or password is incorrect');
}

function invalidRefreshToken() {
  return new UnauthorizedError('INVALID_REFRESH_TOKEN', 'Refresh token is invalid or expired');
}

async function issueTokens(db, user) {
  const refreshToken = generateRefreshToken();
  await db.refreshToken.create({
    data: {
      userId: user.id,
      tokenHash: hashToken(refreshToken),
      expiresAt: refreshTokenExpiry(),
    },
  });
  return { accessToken: signAccessToken(user), refreshToken };
}

export async function login(email, password) {
  const user = await prisma.user.findUnique({ where: { email: email.toLowerCase() } });
  const passwordOk = await bcrypt.compare(password, user?.passwordHash ?? DUMMY_HASH);
  if (!user || !passwordOk || !user.isActive) {
    throw invalidCredentials();
  }

  const tokens = await issueTokens(prisma, user);
  const { passwordHash, ...publicUser } = user;
  return { ...tokens, user: publicUser };
}

export async function refresh(refreshToken) {
  return prisma.$transaction(async (tx) => {
    const stored = await tx.refreshToken.findUnique({
      where: { tokenHash: hashToken(refreshToken) },
      include: { user: true },
    });
    if (!stored || stored.revokedAt || stored.expiresAt <= new Date() || !stored.user.isActive) {
      throw invalidRefreshToken();
    }

    // The conditional update guarantees that two parallel requests cannot both use the same token.
    const { count } = await tx.refreshToken.updateMany({
      where: { id: stored.id, revokedAt: null },
      data: { revokedAt: new Date() },
    });
    if (count !== 1) {
      throw invalidRefreshToken();
    }

    return issueTokens(tx, stored.user);
  });
}

export async function logout(refreshToken) {
  await prisma.refreshToken.updateMany({
    where: { tokenHash: hashToken(refreshToken), revokedAt: null },
    data: { revokedAt: new Date() },
  });
}

export async function getProfile(userId) {
  return prisma.user.findUnique({ where: { id: userId }, select: publicUserSelect });
}
