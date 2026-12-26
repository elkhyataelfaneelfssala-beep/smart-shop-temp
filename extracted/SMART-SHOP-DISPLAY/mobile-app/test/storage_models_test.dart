import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/storage_errors.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

void main() {
  final createdAt = DateTime.utc(2026, 12, 25);
  const validSha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

  group('MediaStorageInfo', () {
    test('accepts valid capacity values', () {
      final info = MediaStorageInfo(
        rootAvailable: true,
        totalBytes: 1000,
        usedBytes: 400,
        availableBytes: 600,
      );

      expect(info.rootAvailable, isTrue);
      expect(info.usedBytes, 400);
      expect(info.availableBytes, 600);
    });

    test('rejects negative or impossible capacity values', () {
      expect(
        () => MediaStorageInfo(
          rootAvailable: true,
          totalBytes: 100,
          usedBytes: -1,
          availableBytes: 101,
        ),
        throwsArgumentError,
      );
      expect(
        () => MediaStorageInfo(
          rootAvailable: true,
          totalBytes: 100,
          usedBytes: 80,
          availableBytes: 80,
        ),
        throwsArgumentError,
      );
    });
  });

  group('MediaAssetDescriptor', () {
    MediaAssetDescriptor validAsset({
      String? path,
      String mimeType = 'image/jpeg',
      String extension = 'jpg',
      int byteSize = 2048,
      int? durationMs,
      DateTime? expiresAt,
      int? widthPx,
      int? heightPx,
      DateTime? verifiedAt,
      DateTime? lastAccessedAt,
    }) {
      return MediaAssetDescriptor(
        assetId: 'asset-1',
        ownerId: 'owner-1',
        sha256: validSha,
        mimeType: mimeType,
        extension: extension,
        byteSize: byteSize,
        relativePath: path ?? 'blobs/aa/$validSha.jpg',
        state: MediaAssetState.staged,
        createdAt: createdAt,
        expiresAt: expiresAt,
        durationMs: durationMs,
        widthPx: widthPx,
        heightPx: heightPx,
        verifiedAt: verifiedAt,
        lastAccessedAt: lastAccessedAt,
      );
    }

    test('accepts valid image metadata', () {
      final asset = validAsset();
      expect(asset.assetId, 'asset-1');
      expect(asset.state, MediaAssetState.staged);
      expect(asset.relativePath, startsWith('blobs/'));
    });

    test('rejects malformed hash, unsafe path, and oversized payload', () {
      expect(
        () => MediaAssetDescriptor(
          assetId: 'asset-1',
          ownerId: 'owner-1',
          sha256: 'not-a-hash',
          mimeType: 'image/jpeg',
          extension: 'jpg',
          byteSize: 10,
          relativePath: 'blobs/file.jpg',
          state: MediaAssetState.staged,
          createdAt: createdAt,
        ),
        throwsArgumentError,
      );
      expect(
        () => validAsset(path: '../outside.jpg'),
        throwsArgumentError,
      );
      expect(
        () => validAsset(byteSize: MediaAssetDescriptor.maxMediaBytes + 1),
        throwsArgumentError,
      );
    });

    test('rejects unsupported MIME type and excessive video duration', () {
      expect(
        () => validAsset(mimeType: 'application/octet-stream'),
        throwsArgumentError,
      );
      expect(
        () => validAsset(
          mimeType: 'video/mp4',
          extension: 'mp4',
          durationMs: MediaAssetDescriptor.maxVideoDurationMs + 1,
        ),
        throwsArgumentError,
      );
    });

    test('accepts channel dimensions and nullable timestamps', () {
      final verifiedAt = DateTime.utc(2026, 12, 25, 1, 2, 3);
      final lastAccessedAt = DateTime.utc(2026, 12, 25, 2, 3, 4);
      final asset = validAsset(
        widthPx: 1920,
        heightPx: 1080,
        verifiedAt: verifiedAt,
        lastAccessedAt: lastAccessedAt,
      );
      expect(asset.widthPx, 1920);
      expect(asset.heightPx, 1080);
      expect(asset.verifiedAt, verifiedAt);
      expect(asset.lastAccessedAt, lastAccessedAt);
      expect(validAsset().verifiedAt, isNull);
      expect(validAsset().lastAccessedAt, isNull);
    });

    test('rejects incomplete or non-positive dimensions', () {
      expect(() => validAsset(widthPx: 1920), throwsArgumentError);
      expect(() => validAsset(widthPx: 0, heightPx: 1080), throwsArgumentError);
      expect(() => validAsset(widthPx: 1920, heightPx: -1), throwsArgumentError);
    });

    test('rejects expiry at or before creation time', () {
      expect(
        () => validAsset(expiresAt: createdAt),
        throwsArgumentError,
      );
    });
  });

  group('MediaAssetDeletionResult', () {
    test('stores all native deletion outcome flags', () {
      const result = MediaAssetDeletionResult(
        assetDeleted: true,
        blobDeleted: false,
        blobStillReferenced: true,
        fileDeleted: false,
        filePendingRecovery: true,
      );
      expect(result.assetDeleted, isTrue);
      expect(result.blobDeleted, isFalse);
      expect(result.blobStillReferenced, isTrue);
      expect(result.fileDeleted, isFalse);
      expect(result.filePendingRecovery, isTrue);
    });
  });

  group('MediaWriteRequest', () {
    test('accepts a valid staged write request', () {
      final request = MediaWriteRequest(
        ownerId: 'owner-1',
        assetId: 'asset-1',
        expectedSha256: validSha,
        expectedBytes: 512,
        mimeType: 'image/png',
        extension: 'png',
      );

      expect(request.expectedBytes, 512);
      expect(request.mimeType, 'image/png');
    });

    test('rejects invalid digest and zero byte count', () {
      expect(
        () => MediaWriteRequest(
          ownerId: 'owner-1',
          assetId: 'asset-1',
          expectedSha256: 'bad',
          expectedBytes: 10,
          mimeType: 'image/png',
          extension: 'png',
        ),
        throwsArgumentError,
      );
      expect(
        () => MediaWriteRequest(
          ownerId: 'owner-1',
          assetId: 'asset-1',
          expectedSha256: validSha,
          expectedBytes: 0,
          mimeType: 'image/png',
          extension: 'png',
        ),
        throwsArgumentError,
      );
    });
  });

  group('MediaStorageException', () {
    test('exposes stable code and retryability', () {
      const error = MediaStorageException(
        code: MediaStorageErrorCode.busy,
        message: 'Storage is busy.',
        isRetryable: true,
      );

      expect(error.code, MediaStorageErrorCode.busy);
      expect(error.isRetryable, isTrue);
      expect(error.toString(), contains('busy'));
    });
  });
}
