import bcrypt from 'bcryptjs';
import { prisma } from '../../db.js';
import { ConflictError, NotFoundError } from '../../errors.js';
import { paginated, toSkipTake } from '../../lib/pagination.js';

export const PASSWORD_ROUNDS = 12;

export const publicUserSelect = {
  id: true,
  email: true,
  fullName: true,
  role: true,
  isActive: true,
  createdAt: true,
  updatedAt: true,
};

export async function listUsers(query) {
  const where = {};
  if (query.role) where.role = query.role;
  if (query.isActive !== undefined) where.isActive = query.isActive;
  if (query.search) {
    where.OR = [
      { email: { contains: query.search, mode: 'insensitive' } },
      { fullName: { contains: query.search, mode: 'insensitive' } },
    ];
  }

  const [items, total] = await prisma.$transaction([
    prisma.user.findMany({
      where,
      select: publicUserSelect,
      orderBy: { [query.sort]: query.order },
      ...toSkipTake(query),
    }),
    prisma.user.count({ where }),
  ]);
  return paginated(items, total, query);
}

export async function createUser({ email, password, fullName, role }) {
  const passwordHash = await bcrypt.hash(password, PASSWORD_ROUNDS);
  try {
    return await prisma.user.create({
      data: { email: email.toLowerCase(), passwordHash, fullName, role },
      select: publicUserSelect,
    });
  } catch (err) {
    if (err.code === 'P2002') {
      throw new ConflictError('EMAIL_TAKEN', 'A user with this email already exists');
    }
    throw err;
  }
}

export async function updateUser(currentUser, id, changes) {
  const existing = await prisma.user.findUnique({ where: { id }, select: { id: true } });
  if (!existing) {
    throw new NotFoundError('User not found');
  }

  if (id === currentUser.id && (changes.role !== undefined || changes.isActive === false)) {
    throw new ConflictError('CANNOT_MODIFY_SELF', 'You cannot change your own role or deactivate yourself');
  }

  const data = {};
  if (changes.fullName !== undefined) data.fullName = changes.fullName;
  if (changes.role !== undefined) data.role = changes.role;
  if (changes.isActive !== undefined) data.isActive = changes.isActive;
  if (changes.password !== undefined) {
    data.passwordHash = await bcrypt.hash(changes.password, PASSWORD_ROUNDS);
  }

  const mustRevokeSessions = changes.isActive === false || changes.password !== undefined;

  return prisma.$transaction(async (tx) => {
    const user = await tx.user.update({ where: { id }, data, select: publicUserSelect });
    if (mustRevokeSessions) {
      await tx.refreshToken.updateMany({
        where: { userId: id, revokedAt: null },
        data: { revokedAt: new Date() },
      });
    }
    return user;
  });
}
