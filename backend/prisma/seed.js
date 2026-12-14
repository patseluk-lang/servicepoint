import 'dotenv/config';
import bcrypt from 'bcryptjs';
import { prisma } from '../src/db.js';
import { PASSWORD_ROUNDS } from '../src/modules/users/users.service.js';
import { createPart, recordTransaction } from '../src/modules/inventory/inventory.service.js';
import {
  assignTechnician,
  changeStatus,
  completeWorkOrder,
  createWorkOrder,
  recordDiagnostics,
  setPart,
} from '../src/modules/workOrders/workOrders.service.js';

const users = [
  { email: 'admin@servicepoint.local', fullName: 'Alex Admin', role: 'ADMIN' },
  { email: 'dispatcher@servicepoint.local', fullName: 'Dana Dispatcher', role: 'DISPATCHER' },
  { email: 'tech1@servicepoint.local', fullName: 'Taras Technician', role: 'TECHNICIAN' },
  { email: 'tech2@servicepoint.local', fullName: 'Olena Technician', role: 'TECHNICIAN' },
];

const clients = [
  {
    name: 'Fresh Market',
    contactPerson: 'Iryna Koval',
    phone: '+380441234567',
    email: 'ops@freshmarket.example',
    address: 'Kyiv, Khreshchatyk St 1',
    locations: [
      { name: 'Fresh Market Podil', address: 'Kyiv, Sahaidachnoho St 20', contactPhone: '+380441110001' },
      { name: 'Fresh Market Obolon', address: 'Kyiv, Obolonskyi Ave 15', contactPhone: '+380441110002' },
    ],
  },
  {
    name: 'Coffee Point',
    contactPerson: 'Oleh Bondar',
    phone: '+380671234567',
    email: 'owner@coffeepoint.example',
    address: 'Kyiv, Velyka Vasylkivska St 40',
    locations: [{ name: 'Coffee Point Center', address: 'Kyiv, Velyka Vasylkivska St 40' }],
  },
  {
    name: 'Bistro 21',
    contactPerson: 'Marta Shevchuk',
    phone: '+380501234567',
    email: 'chef@bistro21.example',
    address: 'Kyiv, Lva Tolstoho St 21',
    locations: [{ name: 'Bistro 21 Kitchen', address: 'Kyiv, Lva Tolstoho St 21' }],
  },
];

// [location index, name, type, manufacturer, model, warranty until]
const equipment = [
  [0, 'Walk-in cooler', 'REFRIGERATION_UNIT', 'Polair', 'KXH-11.75', '2027-06-30'],
  [0, 'Display freezer', 'FREEZER', 'Liebherr', 'GTI 4153', '2025-03-01'],
  [0, 'Ventilation unit', 'VENTILATION', 'Systemair', 'Topvex SR09', null],
  [1, 'Dairy cooler', 'REFRIGERATION_UNIT', 'Polair', 'CV107-S', '2028-01-15'],
  [1, 'Air conditioner', 'AIR_CONDITIONER', 'Daikin', 'FTXM35R', '2026-05-20'],
  [2, 'Espresso machine', 'COFFEE_MACHINE', 'La Marzocco', 'Linea PB 2', '2027-11-01'],
  [2, 'Undercounter fridge', 'REFRIGERATION_UNIT', 'Liebherr', 'UGK 6400', null],
  [3, 'Combi oven', 'INDUSTRIAL_OVEN', 'Rational', 'iCombi Pro 6-1/1', '2027-09-10'],
  [3, 'Blast chiller', 'FREEZER', 'Irinox', 'EasyFresh MD', '2026-12-31'],
  [3, 'Kitchen hood fan', 'VENTILATION', 'Ruck', 'EMKI 315', null],
];

// [name, sku, manufacturer, unit, min quantity, stock]
const parts = [
  ['Compressor relay', 'REL-100', 'Danfoss', 'PCS', 2, 6],
  ['Start capacitor 80uF', 'CAP-080', 'Ducati', 'PCS', 3, 8],
  ['Thermostat', 'THR-077', 'Ranco', 'PCS', 2, 4],
  ['Evaporator fan motor', 'FAN-010', 'ebm-papst', 'PCS', 1, 3],
  ['Condenser fan motor', 'FAN-020', 'ebm-papst', 'PCS', 1, 2],
  ['Door gasket 600 mm', 'GSK-600', 'Polair', 'PCS', 2, 5],
  ['Door gasket 700 mm', 'GSK-700', 'Liebherr', 'PCS', 2, 1],
  ['Refrigerant R404A', 'REF-404', 'Honeywell', 'KG', 5, 18.5],
  ['Refrigerant R290', 'REF-290', 'Linde', 'KG', 2, 6],
  ['Filter drier', 'FDR-032', 'Danfoss', 'PCS', 3, 10],
  ['Expansion valve', 'TXV-002', 'Danfoss', 'PCS', 1, 2],
  ['Defrost heater', 'HTR-500', 'Liebherr', 'PCS', 1, 0],
  ['Temperature sensor', 'SNS-NTC', 'Eliwell', 'PCS', 3, 7],
  ['Controller', 'CTL-974', 'Eliwell', 'PCS', 1, 2],
  ['Copper tube 1/4 inch', 'CU-014', 'KME', 'M', 10, 35],
  ['Copper tube 3/8 inch', 'CU-038', 'KME', 'M', 10, 22.5],
  ['Insulation tube', 'INS-013', 'Armaflex', 'M', 10, 40],
  ['Electrical cable 3x1.5', 'CBL-315', 'Prysmian', 'M', 20, 60],
  ['Group head gasket', 'GHG-085', 'La Marzocco', 'PCS', 4, 12],
  ['Shower screen', 'SHS-058', 'La Marzocco', 'PCS', 2, 4],
  ['Boiler heating element', 'BHE-200', 'La Marzocco', 'PCS', 1, 1],
  ['Pressure switch', 'PSW-002', 'Sirai', 'PCS', 1, 2],
  ['Solenoid valve', 'SOL-3W', 'Parker', 'PCS', 2, 3],
  ['Oven door seal', 'ODS-061', 'Rational', 'PCS', 1, 2],
  ['Oven core probe', 'OCP-001', 'Rational', 'PCS', 1, 1],
  ['Steam generator descaler', 'DSC-005', 'Rational', 'L', 5, 12],
  ['Fan belt', 'BLT-A42', 'Gates', 'PCS', 2, 3],
  ['Air filter G4', 'FLT-G4', 'Systemair', 'PCS', 4, 9],
  ['Air conditioner filter', 'FLT-AC1', 'Daikin', 'PCS', 2, 5],
  ['Contactor 25A', 'CNT-025', 'Schneider', 'PCS', 2, 4],
];

const hoursFromNow = (hours) => new Date(Date.now() + hours * 60 * 60 * 1000);

async function seedUsers(password) {
  const passwordHash = await bcrypt.hash(password, PASSWORD_ROUNDS);
  for (const user of users) {
    await prisma.user.upsert({ where: { email: user.email }, update: {}, create: { ...user, passwordHash } });
  }
  const all = await prisma.user.findMany();
  return Object.fromEntries(all.map((u) => [u.email.split('@')[0], u]));
}

// Demo work orders go through the same service functions as the API, so history,
// versions and stock movements are consistent.
async function seedDemoData(people) {
  const { admin, dispatcher, tech1, tech2 } = people;

  const locations = [];
  for (const { locations: locs, ...client } of clients) {
    const created = await prisma.client.create({ data: { ...client, locations: { create: locs } }, include: { locations: true } });
    locations.push(...created.locations);
  }

  const units = [];
  for (const [i, [loc, name, type, manufacturer, model, warrantyUntil]] of equipment.entries()) {
    units.push(
      await prisma.equipment.create({
        data: {
          locationId: locations[loc].id,
          name,
          type,
          manufacturer,
          model,
          serialNumber: `SP-${String(i + 1).padStart(4, '0')}`,
          commissionedAt: new Date('2023-04-01T00:00:00Z'),
          warrantyUntil: warrantyUntil ? new Date(`${warrantyUntil}T00:00:00Z`) : null,
        },
      }),
    );
  }

  const catalogue = {};
  for (const [name, sku, manufacturer, unit, minQuantity, stock] of parts) {
    const part = await prisma.$transaction((tx) => createPart(tx, { name, sku, manufacturer, unit, minQuantity }));
    if (stock > 0) {
      await prisma.$transaction((tx) =>
        recordTransaction(tx, admin, { sparePartId: part.id, type: 'RECEIPT', quantity: stock, comment: 'Opening stock' }),
      );
    }
    catalogue[sku] = part;
  }

  // Each scenario: equipment index, order data, technician, the steps to run.
  const scenarios = [
    [0, 'Cooler does not hold temperature, +9 C inside', 'REFRIGERATION', 'CRITICAL', -2, tech1, ['assign']],
    [5, 'Espresso machine leaks under the group head', 'MECHANICAL', 'HIGH', 6, tech1, ['assign']],
    [3, 'Dairy cooler compressor clicks and stops', 'ELECTRICAL', 'HIGH', 20, tech1, ['assign', 'accept']],
    [7, 'Combi oven shows service error 34.00', 'CONTROL_SYSTEM', 'NORMAL', 30, tech1, ['assign', 'accept', 'start']],
    [1, 'Freezer ices up, door does not close tightly', 'MECHANICAL', 'NORMAL', -5, tech1, ['assign', 'accept', 'start', 'diagnostics:Door gasket torn along the bottom edge, gasket 700 mm needed', 'part:GSK-700:1', 'wait-parts']],
    [4, 'Air conditioner blows warm air', 'REFRIGERATION', 'LOW', 48, tech1, ['assign', 'accept', 'start', 'diagnostics:Dirty filters, low airflow', 'part:FLT-AC1:2', 'complete:Replaced both filters, checked pressure:40']],
    [8, 'Blast chiller alarm during the cycle', 'CONTROL_SYSTEM', 'HIGH', 12, tech1, ['assign', 'accept', 'start', 'diagnostics:Probe reads open circuit', 'part:SNS-NTC:1', 'complete:Replaced the temperature sensor, ran a full cycle:55']],
    [9, 'Hood fan is noisy', 'MECHANICAL', 'LOW', 72, tech2, ['assign']],
    [2, 'Ventilation unit filter alarm', 'OTHER', 'NORMAL', 24, tech2, ['assign', 'accept', 'start']],
    [6, 'Undercounter fridge does not start', 'ELECTRICAL', 'HIGH', 4, tech2, ['assign', 'accept', 'start', 'part:REL-100:1', 'part:CAP-080:1', 'complete:Replaced relay and start capacitor:35']],
    [0, 'Ice on the evaporator after defrost', 'REFRIGERATION', 'NORMAL', 36, null, []],
    [7, 'Oven door does not seal', 'MECHANICAL', 'LOW', 96, null, []],
    [5, 'Low pressure on the boiler gauge', 'MECHANICAL', 'NORMAL', 30, null, []],
    [3, 'Request for planned maintenance', 'OTHER', 'LOW', 120, tech2, ['assign', 'cancel']],
    [9, 'Fan stops after an hour of work', 'ELECTRICAL', 'NORMAL', 50, tech2, ['assign']],
  ];

  for (const [unit, problemDescription, faultCategory, priority, dueInHours, technician, steps] of scenarios) {
    let order = await prisma.$transaction((tx) =>
      createWorkOrder(tx, dispatcher, {
        equipmentId: units[unit].id,
        problemDescription,
        faultCategory,
        priority,
        dueAt: hoursFromNow(dueInHours),
      }),
    );

    for (const step of steps) {
      const [action, ...args] = step.split(':');
      const version = order.version;
      order = await prisma.$transaction(async (tx) => {
        switch (action) {
          case 'assign':
            return assignTechnician(tx, dispatcher, order.id, { version, technicianId: technician.id });
          case 'cancel':
            return changeStatus(tx, dispatcher, order.id, 'cancel', { version, reason: 'Client postponed' });
          case 'diagnostics':
            return recordDiagnostics(tx, technician, order.id, { version, text: args.join(':') });
          case 'part':
            return setPart(tx, technician, order.id, {
              version,
              sparePartId: catalogue[args[0]].id,
              quantity: Number(args[1]),
            });
          case 'complete':
            return completeWorkOrder(tx, technician, order.id, {
              version,
              workPerformed: args[0],
              laborMinutes: Number(args[1]),
            });
          default:
            return changeStatus(tx, technician, order.id, action, { version });
        }
      });
    }
  }

  return { clients: clients.length, equipment: units.length, parts: parts.length, workOrders: scenarios.length };
}

async function main() {
  const password = process.env.SEED_PASSWORD;
  if (!password) {
    throw new Error('SEED_PASSWORD is not set');
  }

  const people = await seedUsers(password);
  console.log(`Users: ${users.length}`);

  if ((await prisma.client.count()) > 0) {
    console.log('Demo data already exists, skipped');
    return;
  }
  const counts = await seedDemoData(people);
  console.log(
    `Demo data: ${counts.clients} clients, ${counts.equipment} equipment, ${counts.parts} spare parts, ${counts.workOrders} work orders`,
  );
}

try {
  await main();
} finally {
  await prisma.$disconnect();
}
