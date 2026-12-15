import bcrypt from 'bcryptjs';
import request from 'supertest';
import { createApp } from '../src/app.js';
import { prisma } from '../src/db.js';

export const app = createApp();
export const api = () => request(app);
export const PASSWORD = 'Password123';

// A low cost factor keeps the tests fast. Production code uses its own setting.
const passwordHash = bcrypt.hashSync(PASSWORD, 4);

export async function resetDatabase() {
  await prisma.$executeRawUnsafe(
    'TRUNCATE TABLE attachments, inventory_transactions, work_order_parts, spare_parts, idempotency_keys, work_order_comments, work_order_history, work_orders, refresh_tokens, equipment, service_locations, clients, users RESTART IDENTITY CASCADE',
  );
}

export async function createUser(role, overrides = {}) {
  return prisma.user.create({
    data: {
      email: `${role.toLowerCase()}-${crypto.randomUUID()}@test.local`,
      fullName: `Test ${role}`,
      role,
      passwordHash,
      ...overrides,
    },
  });
}

export async function loginAs(role, overrides = {}) {
  const user = await createUser(role, overrides);
  const res = await api().post('/api/auth/login').send({ email: user.email, password: PASSWORD });
  return { user, ...res.body, auth: { Authorization: `Bearer ${res.body.accessToken}` } };
}

export async function disconnect() {
  await prisma.$disconnect();
}

export async function createClientWithLocation() {
  return prisma.client.create({
    data: {
      name: 'Fresh Market',
      contactPerson: 'Iryna Koval',
      phone: '+380441234567',
      email: 'ops@freshmarket.test',
      address: 'Kyiv, Khreshchatyk 1',
      locations: { create: { name: 'Store 1', address: 'Kyiv, Shevchenka 10' } },
    },
    include: { locations: true },
  });
}

export async function createEquipment() {
  const client = await createClientWithLocation();
  return prisma.equipment.create({
    data: {
      locationId: client.locations[0].id,
      name: 'Walk-in cooler',
      type: 'REFRIGERATION_UNIT',
      manufacturer: 'Polair',
      model: 'KXH-11.75',
      serialNumber: `SN-${crypto.randomUUID()}`,
    },
  });
}
