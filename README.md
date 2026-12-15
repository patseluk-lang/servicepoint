# ServicePoint

Field service management for companies that repair commercial refrigeration, kitchen and
ventilation equipment. A dispatcher creates work orders and assigns them to technicians; a
technician works through them in an Android app that keeps working without a connection and
synchronises when the network is back.

The repository has two parts:

- `backend`: REST API on Node.js, Express and PostgreSQL;
- `mobile`: the technician app on Flutter.

## Screenshots

| Dashboard | My work orders | Work order with a photo |
| --- | --- | --- |
| ![Dashboard](screenshots/dashboard.jpg) | ![Work orders](screenshots/work-orders.jpg) | ![Work order](screenshots/work-order-photos.jpg) |

| Equipment history (opened by QR code) | Changes made offline |
| --- | --- |
| ![Equipment history](screenshots/equipment-history.jpg) | ![Offline queue](screenshots/offline-queue.jpg) |

## What it does

Technician app:

- sign in, dashboard with new, in-work, overdue and completed-today counts;
- list of assigned work orders with status filters;
- status changes: accept, start, waiting for parts, resume, complete;
- diagnostics, spare parts from the catalogue, work report with labour time, comments, photos from the camera;
- QR scanner that opens the equipment card: warranty, open work orders, repair history, installed parts;
- offline mode: every action is saved on the phone first and sent later; a sync screen shows the queue and conflicts.

API:

- roles: admin, dispatcher, technician; JWT access tokens with rotating refresh tokens;
- clients, service locations, equipment with a QR code per unit;
- work orders with a status machine and a full change history (who, what, when);
- spare parts stock: parts are written off only when a work order is completed, in one transaction, and stock never goes below zero;
- photo uploads (JPEG and PNG, type checked from the file contents);
- Swagger UI at `/api/docs`.

## How offline sync works

1. Every action of the technician changes the local copy of the work order and adds an entry to a queue in SQLite. The entry id is also its `Idempotency-Key`.
2. The queue is sent in the order it was created: when the app opens, after each action, on pull to refresh and every 30 seconds.
3. Each change carries the version of the work order it was made on. The server accepts it only if the version still matches (optimistic locking).
4. A network error keeps the entry in the queue; it is sent again later with the same key, so the server never applies it twice.
5. If someone else changed the work order meanwhile, the server answers `409 VERSION_CONFLICT`. The entry is marked as a conflict, the rest of that work order's queue waits, and other work orders keep syncing. On the sync screen the technician either discards the local changes or applies them again on top of the new version. Server data is never overwritten silently.

## Tech stack

| Part | Tools |
| --- | --- |
| API | Node.js 24, Express 5, Prisma 7, PostgreSQL 17, zod, JWT, multer, pino, Swagger UI |
| API tests | Jest, Supertest, separate test database |
| Mobile | Flutter 3.47, Riverpod 3, sqflite, flutter_secure_storage, mobile_scanner, image_picker |
| Mobile tests | flutter_test, http MockClient, in-memory store |
| Infrastructure | Docker Compose, GitHub Actions |

## Running locally

Requirements: Docker with Docker Compose. For the app: Flutter 3.47 and an Android phone with USB debugging, or an Android emulator.

Start the database and the API:

```
docker compose up -d --build
```

On start the API applies migrations and loads demo data. Check it at `http://localhost:3000/api/health`, and open Swagger UI at `http://localhost:3000/api/docs`.

Demo accounts, all with the password `Demo1234!`:

| Email | Role |
| --- | --- |
| `admin@servicepoint.local` | Admin |
| `dispatcher@servicepoint.local` | Dispatcher |
| `tech1@servicepoint.local` | Technician |
| `tech2@servicepoint.local` | Technician |

The mobile app is for technicians. Dispatcher and admin work through the API: sign in with `POST /api/auth/login` in Swagger UI and paste the access token into Authorize.

### Mobile app

The app talks to the API at `http://127.0.0.1:3000/api`. The phone reaches the computer through ADB port forwarding, so connect it by USB and run:

```
adb reverse tcp:3000 tcp:3000
cd mobile
flutter run
```

The APK from the Releases page works the same way: install it, keep the phone connected and run `adb reverse tcp:3000 tcp:3000`.

If the app shows "Offline" while the API is running, the port forwarding was lost (for example after reconnecting the cable). Run `adb reverse tcp:3000 tcp:3000` again and pull down to sync.

To see offline mode, stop the API with `docker compose stop api`, make a few changes in the app, then start it again with `docker compose start api`.

## Tests

API, with the database from Docker Compose running:

```
cd backend
npm ci
npm test
```

Mobile:

```
cd mobile
flutter analyze
flutter test
```

GitHub Actions runs both on every push to `main`.

## Project structure

```
backend/
  prisma/          schema, migrations, demo data
  src/modules/     auth, users, clients, equipment, work orders, inventory, attachments
  tests/           API tests
  openapi.yaml     API description for Swagger UI
mobile/
  lib/core/        API client, token storage
  lib/offline/     local database, queue, sync engine, photo storage
  lib/features/    screens: auth, work orders, equipment
  test/            unit and widget tests
docker-compose.yml
```

## Out of scope

This is a portfolio project, so some parts of a full product are left out on purpose: push notifications,
a web admin panel, reports, PDF service acts, several warehouses, maps and routes, a client portal and
cloud file storage. Photos are stored on the API server's disk in a Docker volume.
