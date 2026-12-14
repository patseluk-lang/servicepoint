import { prisma } from '../../db.js';
import { NotFoundError } from '../../errors.js';
import { paginated, toSkipTake } from '../../lib/pagination.js';

export async function listClients(query) {
  const where = query.search ? { name: { contains: query.search, mode: 'insensitive' } } : {};

  const [items, total] = await prisma.$transaction([
    prisma.client.findMany({
      where,
      orderBy: { [query.sort]: query.order },
      include: { _count: { select: { locations: true } } },
      ...toSkipTake(query),
    }),
    prisma.client.count({ where }),
  ]);

  const shaped = items.map(({ _count, ...client }) => ({ ...client, locationCount: _count.locations }));
  return paginated(shaped, total, query);
}

export async function createClient(data) {
  return prisma.client.create({ data });
}

export async function getClient(id) {
  const client = await prisma.client.findUnique({
    where: { id },
    include: { locations: { orderBy: { name: 'asc' } } },
  });
  if (!client) {
    throw new NotFoundError('Client not found');
  }
  return client;
}

export async function updateClient(id, data) {
  await getClient(id);
  return prisma.client.update({ where: { id }, data });
}

export async function addLocation(clientId, data) {
  await getClient(clientId);
  return prisma.serviceLocation.create({ data: { ...data, clientId } });
}
