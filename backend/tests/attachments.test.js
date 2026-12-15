import fs from 'node:fs/promises';
import path from 'node:path';
import { prisma } from '../src/db.js';
import { api, createEquipment, disconnect, loginAs, resetDatabase } from './helpers.js';

beforeEach(resetDatabase);
afterAll(disconnect);

// The smallest byte sequences that pass the type check. The contents after the signature do not matter.
const JPEG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(200, 1)]);
const PNG = Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), Buffer.alloc(200, 2)]);

async function assignedOrder() {
  const dispatcher = await loginAs('DISPATCHER');
  const tech = await loginAs('TECHNICIAN');
  const equipment = await createEquipment();
  const created = await api()
    .post('/api/work-orders')
    .set(dispatcher.auth)
    .send({ equipmentId: equipment.id, problemDescription: 'No cooling', faultCategory: 'REFRIGERATION' });
  const assigned = await api()
    .post(`/api/work-orders/${created.body.id}/assign`)
    .set(dispatcher.auth)
    .send({ version: created.body.version, technicianId: tech.user.id });
  return { dispatcher, tech, order: assigned.body };
}

function upload(session, order, buffer, name = 'photo.jpg') {
  return api().post(`/api/work-orders/${order.id}/attachments`).set(session.auth).attach('file', buffer, name);
}

describe('work order photos', () => {
  test('the technician adds a photo and it comes back with the work order and as a file', async () => {
    const { tech, dispatcher, order } = await assignedOrder();

    const res = await upload(tech, order, JPEG);

    expect(res.status).toBe(201);
    expect(res.body).toMatchObject({ workOrderId: order.id, mimeType: 'image/jpeg', sizeBytes: JPEG.length });
    expect(res.body).not.toHaveProperty('filePath');

    const detail = await api().get(`/api/work-orders/${order.id}`).set(tech.auth);
    expect(detail.body.attachments).toHaveLength(1);
    expect(detail.body.version).toBe(order.version);

    const file = await api().get(`/api/attachments/${res.body.id}`).set(dispatcher.auth).buffer(true);
    expect(file.status).toBe(200);
    expect(file.headers['content-type']).toBe('image/jpeg');
    expect(Buffer.compare(file.body, JPEG)).toBe(0);

    const history = await api().get(`/api/work-orders/${order.id}/history`).set(tech.auth);
    expect(history.body.at(-1)).toMatchObject({ action: 'PHOTO_ADDED', changes: { attachmentId: res.body.id } });
  });

  test('the type is taken from the file contents, not from its name', async () => {
    const { tech, order } = await assignedOrder();

    const png = await upload(tech, order, PNG, 'photo.jpg');
    const text = await upload(tech, order, Buffer.from('not an image at all'), 'photo.jpg');

    expect(png.status).toBe(201);
    expect(png.body.mimeType).toBe('image/png');
    expect(text.status).toBe(415);
    expect(text.body.error.code).toBe('UNSUPPORTED_FILE_TYPE');
  });

  test('a request without a file or with a too large file is rejected', async () => {
    const { tech, order } = await assignedOrder();

    const empty = await api().post(`/api/work-orders/${order.id}/attachments`).set(tech.auth);
    const large = await upload(tech, order, Buffer.concat([JPEG, Buffer.alloc(1024 * 1024)]));

    expect(empty.status).toBe(400);
    expect(empty.body.error.code).toBe('FILE_REQUIRED');
    expect(large.status).toBe(413);
    expect(large.body.error.code).toBe('FILE_TOO_LARGE');
    expect(await prisma.attachment.count()).toBe(0);
  });

  test('another technician can neither add nor open photos of the work order', async () => {
    const { tech, order } = await assignedOrder();
    const other = await loginAs('TECHNICIAN');
    const photo = await upload(tech, order, JPEG);

    const add = await upload(other, order, JPEG);
    const open = await api().get(`/api/attachments/${photo.body.id}`).set(other.auth);

    expect(add.status).toBe(404);
    expect(open.status).toBe(404);
  });

  test('a closed work order takes no photos and leaves no file behind', async () => {
    const { dispatcher, tech, order } = await assignedOrder();
    await api().post(`/api/work-orders/${order.id}/cancel`).set(dispatcher.auth).send({ version: order.version });
    const filesBefore = await fs.readdir(process.env.UPLOAD_DIR).catch(() => []);

    const res = await upload(tech, order, JPEG);

    expect(res.status).toBe(409);
    expect(res.body.error.code).toBe('WORK_ORDER_CLOSED');
    expect(await fs.readdir(process.env.UPLOAD_DIR).catch(() => [])).toEqual(filesBefore);
  });

  test('sending the same photo again with the same Idempotency-Key stores it once', async () => {
    const { tech, order } = await assignedOrder();
    const send = () => upload(tech, order, JPEG).set('Idempotency-Key', 'photo-key-0001');

    const first = await send();
    const second = await send();

    expect(first.status).toBe(201);
    expect(second.status).toBe(201);
    expect(second.headers['idempotent-replayed']).toBe('true');
    expect(second.body.id).toBe(first.body.id);
    expect(await prisma.attachment.count()).toBe(1);
    const stored = await prisma.attachment.findUnique({ where: { id: first.body.id } });
    await expect(fs.stat(path.join(process.env.UPLOAD_DIR, stored.filePath))).resolves.toBeTruthy();
  });
});
