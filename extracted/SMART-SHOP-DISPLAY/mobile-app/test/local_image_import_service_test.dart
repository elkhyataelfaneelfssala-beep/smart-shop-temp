import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/local_image_import_service.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

void main() {
  final createdAt = DateTime.utc(2026, 12, 28, 12);

  LocalImageFile selectedFile(String name, List<int> bytes) {
    final data = Uint8List.fromList(bytes);
    return LocalImageFile(
      name: name,
      byteSize: data.length,
      openRead: () => Stream<Uint8List>.value(Uint8List.fromList(data)),
    );
  }

  group('LocalImageImportService', () {
    test('cancellation returns an empty list without storage', () async {
      var storageCalls = 0;
      final service = LocalImageImportService(
        pickImages: () async => const [],
        storeMediaStream: ({required request, required stream, required asset}) async {
          storageCalls++;
        },
        clock: () => createdAt,
      );

      expect(await service.importImages(ownerId: 'owner-a'), isEmpty);
      expect(storageCalls, 0);
    });

    test('imports JPEG with deterministic ID, metadata, and matching bytes',
        () async {
      final bytes = Uint8List.fromList([0xff, 0xd8, 0xff, 0x10, 0x20, 0x30]);
      MediaWriteRequest? storedRequest;
      MediaAssetDescriptor? storedAsset;
      Uint8List? storedBytes;

      final service = LocalImageImportService(
        pickImages: () async => [
          selectedFile('misleading-name.png', bytes),
        ],
        storeMediaStream: ({
          required MediaWriteRequest request,
          required Stream<Uint8List> stream,
          required MediaAssetDescriptor asset,
        }) async {
          storedRequest = request;
          storedAsset = asset;
          final chunks = <int>[];
          await for (final chunk in stream) {
            chunks.addAll(chunk);
          }
          storedBytes = Uint8List.fromList(chunks);
        },
        clock: () => createdAt,
      );

      final digest = sha256.convert(bytes).toString();
      final ids = await service.importImages(ownerId: 'owner-a');

      expect(ids, ['asset_${digest.substring(0, 32)}']);
      expect(storedRequest, isNotNull);
      expect(storedAsset, isNotNull);
      expect(storedRequest!.ownerId, 'owner-a');
      expect(storedRequest!.assetId, ids.single);
      expect(storedRequest!.expectedSha256, digest);
      expect(storedRequest!.expectedBytes, bytes.length);
      expect(storedRequest!.mimeType, 'image/jpeg');
      expect(storedRequest!.extension, 'jpg');
      expect(storedAsset!.ownerId, 'owner-a');
      expect(storedAsset!.assetId, ids.single);
      expect(storedAsset!.sha256, digest);
      expect(storedAsset!.byteSize, bytes.length);
      expect(storedAsset!.mimeType, 'image/jpeg');
      expect(storedAsset!.extension, 'jpg');
      expect(storedAsset!.relativePath, 'blobs/${digest.substring(0, 2)}/$digest.jpg');
      expect(storedAsset!.state, MediaAssetState.verified);
      expect(storedAsset!.createdAt, createdAt);
      expect(storedBytes, orderedEquals(bytes));
    });

    test('detects PNG and WebP from bytes rather than misleading names',
        () async {
      final pngBytes = Uint8List.fromList([
        0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x01,
      ]);
      final webpBytes = Uint8List.fromList([
        0x52, 0x49, 0x46, 0x46, 0x00, 0x00, 0x00, 0x00,
        0x57, 0x45, 0x42, 0x50,
      ]);
      final storedTypes = <String>[];

      final service = LocalImageImportService(
        pickImages: () async => [
          selectedFile('actually-webp.jpg', pngBytes),
          selectedFile('actually-png.webp', webpBytes),
        ],
        storeMediaStream: ({
          required MediaWriteRequest request,
          required Stream<Uint8List> stream,
          required MediaAssetDescriptor asset,
        }) async {
          storedTypes.add('${request.mimeType}/${request.extension}');
          await stream.drain<void>();
        },
        clock: () => createdAt,
      );

      final ids = await service.importImages(ownerId: 'owner-a');

      expect(ids, hasLength(2));
      expect(storedTypes, ['image/png/png', 'image/webp/webp']);
    });

    test('rejects a non-image file without calling storage', () async {
      var storageCalls = 0;
      final service = LocalImageImportService(
        pickImages: () async => [
          selectedFile('document.jpg', [0x25, 0x50, 0x44, 0x46, 0x2d]),
        ],
        storeMediaStream: ({required request, required stream, required asset}) async {
          storageCalls++;
        },
        clock: () => createdAt,
      );

      await expectLater(
        service.importImages(ownerId: 'owner-a'),
        throwsA(isA<FormatException>()),
      );
      expect(storageCalls, 0);
    });

    test('rejects a zero-byte selection without calling storage', () async {
      var storageCalls = 0;
      final service = LocalImageImportService(
        pickImages: () async => [
          selectedFile('empty.jpg', const <int>[]),
        ],
        storeMediaStream: ({required request, required stream, required asset}) async {
          storageCalls++;
        },
        clock: () => createdAt,
      );

      await expectLater(
        service.importImages(ownerId: 'owner-a'),
        throwsA(isA<FormatException>()),
      );
      expect(storageCalls, 0);
    });
  });
}
