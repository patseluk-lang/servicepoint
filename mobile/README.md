# ServicePoint mobile

Flutter app for field technicians. It works with the ServicePoint API and keeps working without a
connection: actions are queued in SQLite and synchronised later.

Setup, demo accounts and screenshots are in the [main README](../README.md).

```
adb reverse tcp:3000 tcp:3000
flutter run
flutter analyze
flutter test
```
