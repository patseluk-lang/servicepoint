import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/work_order.dart';
import '../../providers.dart';
import 'widgets.dart';
import 'work_orders_repository.dart';

/// A photo already on the server: taken from the phone folder, or downloaded once and kept there.
final sentPhotoProvider = FutureProvider.family<File, String>((ref, id) async {
  final photos = ref.watch(photoStoreProvider);
  final file = photos.cached(id);
  if (await file.exists()) {
    return file;
  }
  final bytes = await ref.watch(apiClientProvider).getBytes('/attachments/$id');
  await photos.saveDownloaded(id, bytes);
  return file;
});

/// Takes a photo with the camera and adds it to the work order. Without a connection it waits in the queue.
Future<void> takePhoto(WidgetRef ref, WorkOrder order) async {
  // A smaller picture is enough to show a fault and goes through a slow connection much faster.
  final picked = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1600, imageQuality: 80);
  if (picked == null) {
    return;
  }
  final path = await ref.read(photoStoreProvider).keep(picked.path);
  await runLocalChange(ref, order.id, (repo) => repo.addPhoto(order, path));
}

class PhotoStrip extends StatelessWidget {
  const PhotoStrip({super.key, required this.photos});

  final List<Photo> photos;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 96,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: photos.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) => _Thumbnail(photo: photos[i]),
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.photo});

  final Photo photo;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PhotoScreen(photo: photo))),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 96,
          height: 96,
          child: Stack(
            fit: StackFit.expand,
            children: [
              PhotoImage(photo: photo, fit: BoxFit.cover),
              if (!photo.isSent)
                const Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.cloud_upload_outlined, color: Colors.white, size: 20),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class PhotoImage extends ConsumerWidget {
  const PhotoImage({super.key, required this.photo, this.fit = BoxFit.contain});

  final Photo photo;
  final BoxFit fit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = photo.localPath;
    if (local != null) {
      return Image.file(File(local), fit: fit);
    }
    return switch (ref.watch(sentPhotoProvider(photo.id))) {
      AsyncData(:final value) => Image.file(value, fit: fit),
      AsyncError() => Center(
          child: IconButton(
            tooltip: 'Load again',
            icon: const Icon(Icons.broken_image_outlined),
            onPressed: () => ref.invalidate(sentPhotoProvider(photo.id)),
          ),
        ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

class PhotoScreen extends StatelessWidget {
  const PhotoScreen({super.key, required this.photo});

  final Photo photo;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${photo.author}, ${formatDateTime(photo.createdAt)}'),
      ),
      body: InteractiveViewer(maxScale: 5, child: Center(child: PhotoImage(photo: photo))),
    );
  }
}
