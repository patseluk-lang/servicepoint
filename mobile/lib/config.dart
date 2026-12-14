/// Base URL of the ServicePoint API.
///
/// During development the phone is connected by USB and `adb reverse tcp:3000 tcp:3000`
/// makes the laptop's port 3000 available on the phone as localhost:3000.
/// Override at build time with --dart-define=API_BASE_URL=https://example.com/api
const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://127.0.0.1:3000/api',
);
