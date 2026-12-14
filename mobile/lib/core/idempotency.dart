import 'dart:math';

final _random = Random.secure();

/// A new random key for every operation. The server stores the result under this key,
/// so a retried request is not executed twice.
String newIdempotencyKey() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
