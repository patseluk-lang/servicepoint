export const testDatabaseUrl =
  process.env.TEST_DATABASE_URL ??
  'postgresql://servicepoint:servicepoint@localhost:55433/servicepoint_test';
