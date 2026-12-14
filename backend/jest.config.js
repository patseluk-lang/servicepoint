export default {
  testEnvironment: 'node',
  // The generated Prisma client is TypeScript, so .ts files go through Babel. Our own code is plain JS.
  transform: { '\\.ts$': 'babel-jest' },
  setupFiles: ['<rootDir>/tests/env.js'],
  globalSetup: '<rootDir>/tests/globalSetup.js',
  testMatch: ['<rootDir>/tests/**/*.test.js'],
};
