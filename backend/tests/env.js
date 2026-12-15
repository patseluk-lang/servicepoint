import os from 'node:os';
import path from 'node:path';
import { testDatabaseUrl } from './testDatabaseUrl.js';

process.env.NODE_ENV = 'test';
process.env.LOG_LEVEL = 'silent';
process.env.DATABASE_URL = testDatabaseUrl;
process.env.JWT_ACCESS_SECRET = 'test-secret';
process.env.ACCESS_TOKEN_TTL = '15m';
process.env.REFRESH_TOKEN_TTL_DAYS = '30';
process.env.UPLOAD_DIR = path.join(os.tmpdir(), 'servicepoint-test-uploads');
process.env.MAX_UPLOAD_MB = '1';
