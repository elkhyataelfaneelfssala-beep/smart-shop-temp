import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_storage_channel_contract.dart';
import 'package:smart_shop_display/core/storage/method_channel_media_storage_adapter.dart';
import 'package:smart_shop_display/core/storage/storage_errors.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(MediaStorageChannelContract.channelName);
  late MethodChannelMediaStorageAdapter adapter;

  final createdAt = '2026-12-25T10:00:00Z';
  final verifiedAt = '2026-12-25T10:00:01Z';

  Map<String, Object?> assetWire({
    String assetId = 'asset-1',
    String ownerId = 'owner-1',
  }) =>
      <String, Object?>{
        'assetId': assetId,
        'ownerId': ownerId,
        'sha256': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        'mimeType': 'image/jpeg',
        'extension': 'jpg',
        'byteSize': 2048,
        'durationMs': null,
        'widthPx': 1920,
        'heightPx': 1080,
        'state': 'VERIFIED',
        'expiresAt': null,
        'createdAt': createdAt,
        'verifiedAt': verifiedAt,
        'lastAccessedAt': null,
        'relativePath': 'blobs/aa/asset-1.jpg',
      };

  Future<void> respond(Future<Object?> Function(MethodCall call) handler) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, handler);
  }

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  setUp(() {
    adapter = MethodChannelMediaStorageAdapter(channel: channel);
  });

  group('listAssets', () {
    test('sends version and owner and strictly parses asset metadata', () async {
      await respond((call) async {
        expect(call.method, MediaStorageChannelContract.listAssets);
        expect(call.arguments, {
          MediaStorageChannelContract.protocolVersionKey:
              MediaStorageChannelContract.protocolVersion,
          MediaStorageChannelContract.ownerIdKey: 'owner-1',
        });
        return [assetWire()];
      });

      final assets = await adapter.listAssets('owner-1');
      expect(assets, hasLength(1));
      expect(assets.single.state, MediaAssetState.verified);
      expect(assets.single.widthPx, 1920);
      expect(assets.single.heightPx, 1080);
      expect(assets.single.createdAt, DateTime.utc(2026, 12, 25, 10));
      expect(assets.single.verifiedAt, DateTime.utc(2026, 12, 25, 10, 0, 1));
      expect(assets.single.lastAccessedAt, isNull);
    });
  });

    test('rejects malformed list response as protocol violation', () async {
      await respond((_) async => {
            ...assetWire(),
          });

      await expectLater(
        adapter.listAssets('owner-1'),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.protocolViolation,
        )),
      );
    });

  group('resolveAsset', () {
    test('sends owner and asset identifiers and returns resolved path', () async {
      await respond((call) async {
        expect(call.method, MediaStorageChannelContract.resolveAsset);
        expect(call.arguments, {
          MediaStorageChannelContract.protocolVersionKey:
              MediaStorageChannelContract.protocolVersion,
          MediaStorageChannelContract.ownerIdKey: 'owner-1',
          MediaStorageChannelContract.assetIdKey: 'asset-1',
        });
        return {...assetWire(), 'filePath': '/private/media/asset-1.jpg'};
      });

      final resolved = await adapter.resolveAsset('owner-1', 'asset-1');
      expect(resolved, isA<ResolvedMediaAsset>());
      expect(resolved.asset.assetId, 'asset-1');
      expect(resolved.filePath, '/private/media/asset-1.jpg');
    });

    test('maps ASSET_NOT_FOUND without losing its stable error code', () async {
      await respond((_) async => throw PlatformException(
            code: 'assetNotFound',
            message: 'Media asset was not found.',
          ));

      await expectLater(
        adapter.resolveAsset('owner-1', 'missing'),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.assetNotFound,
        )).having(
          (error) => error.platformCode,
          'platformCode',
          'assetNotFound',
        )),
      );
    });

    test('rejects malformed native metadata as protocol violation', () async {
      await respond((_) async => {
            ...assetWire(),
            'widthPx': '1920',
          });

      await expectLater(
        adapter.resolveAsset('owner-1', 'asset-1'),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.protocolViolation,
        )),
      );
    });
  });

  group('deleteInactiveAsset', () {
    test('parses all native deletion outcome flags', () async {
      await respond((call) async {
        expect(call.method, MediaStorageChannelContract.deleteAsset);
        expect(call.arguments, {
          MediaStorageChannelContract.protocolVersionKey:
              MediaStorageChannelContract.protocolVersion,
          MediaStorageChannelContract.ownerIdKey: 'owner-1',
          MediaStorageChannelContract.assetIdKey: 'asset-1',
        });
        return {
          'assetDeleted': true,
          'blobDeleted': false,
          'blobStillReferenced': true,
          'fileDeleted': false,
          'filePendingRecovery': false,
        };
      });

      final result = await adapter.deleteInactiveAsset('owner-1', 'asset-1');
      expect(result, isA<MediaAssetDeletionResult>());
      expect(result.assetDeleted, isTrue);
      expect(result.blobDeleted, isFalse);
      expect(result.blobStillReferenced, isTrue);
      expect(result.fileDeleted, isFalse);
      expect(result.filePendingRecovery, isFalse);
    });
  });
}
