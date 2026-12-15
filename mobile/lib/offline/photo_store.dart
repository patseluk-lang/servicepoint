import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/idempotency.dart';

/// Photos on the phone: ones taken offline wait in `pending/` until they are sent,
/// and photos already on the server are kept under their attachment id, so each is downloaded once.
class PhotoStore {
  PhotoStore(this.root);

  final Directory root;

  static Future<PhotoStore> open() async {
    final documents = await getApplicationDocumentsDirectory();
    return PhotoStore(Directory(p.join(documents.path, 'photos')));
  }

  Directory get _pending => Directory(p.join(root.path, 'pending'));

  /// Copies a photo the camera just took into the app folder, where the system does not clean it up.
  Future<String> keep(String sourcePath) async {
    await _pending.create(recursive: true);
    final target = p.join(_pending.path, '${newIdempotencyKey()}${p.extension(sourcePath)}');
    await File(sourcePath).copy(target);
    return target;
  }

  File cached(String attachmentId) => File(p.join(root.path, attachmentId));

  Future<void> saveDownloaded(String attachmentId, List<int> bytes) async {
    await root.create(recursive: true);
    await cached(attachmentId).writeAsBytes(bytes, flush: true);
  }

  /// After the upload the server copy has an id; the local file becomes its cached copy.
  Future<void> adopt(String localPath, String attachmentId) async {
    final file = File(localPath);
    if (await file.exists()) {
      await root.create(recursive: true);
      await file.rename(cached(attachmentId).path);
    }
  }

  Future<void> clear() async {
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
  }
}
