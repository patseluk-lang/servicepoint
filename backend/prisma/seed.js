import 'dotenv/config';
import bcrypt from 'bcryptjs';
import { prisma } from '../src/db.js';
import { PASSWORD_ROUNDS } from '../src/modules/users/users.service.js';

const users = [
  { email: 'admin@servicepoint.local', fullName: 'Alex Admin', role: 'ADMIN' },
  { email: 'dispatcher@servicepoint.local', fullName: 'Dana Dispatcher', role: 'DISPATCHER' },
  { email: 'tech1@servicepoint.local', fullName: 'Taras Technician', role: 'TECHNICIAN' },
  { email: 'tech2@servicepoint.local', fullName: 'Olena Technician', role: 'TECHNICIAN' },
];

async function main() {
  const password = process.env.SEED_PASSWORD;
  if (!password) {
    throw new Error('SEED_PASSWORD is not set');
  }
  const passwordHash = await bcrypt.hash(password, PASSWORD_ROUNDS);

  for (const user of users) {
    await prisma.user.upsert({
      where: { email: user.email },
      update: {},
      create: { ...user, passwordHash },
    });
  }
  console.log(`Seeded ${users.length} users`);
}

try {
  await main();
} finally {
  await prisma.$disconnect();
}
