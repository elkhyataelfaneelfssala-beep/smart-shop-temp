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

  const createdAt = '2026-12-25T10:00:00Z';
  const verifiedAt = '2026-12-25T10:00:01Z';

  Map<String, Object?> assetResponse({
    String assetId = 'asset-1',
    String ownerId = 'owner-1',
  }) {
    return <String, Object?>{
      MediaStorageChannelContract.assetIdKey: assetId,
      MediaStorageChannelContract.ownerIdKey: ownerId,
      MediaStorageChannelContract.sha256Key:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      MediaStorageChannelContract.mimeTypeKey: 'image/jpeg',
      MediaStorageChannelContract.extensionKey: 'jpg',
      MediaStorageChannelContract.byteSizeKey: 2048,
      MediaStorageChannelContract.durationMsKey: null,
      MediaStorageChannelContract.widthPxKey: 1920,
      MediaStorageChannelContract.heightPxKey: 1080,
      MediaStorageChannelContract.stateKey: 'VERIFIED',
      MediaStorageChannelContract.expiresAtKey: null,
      MediaStorageChannelContract.createdAtKey: createdAt,
      MediaStorageChannelContract.verifiedAtKey: verifiedAt,
      MediaStorageChannelContract.lastAccessedAtKey: null,
      MediaStorageChannelContract.relativePathKey: 'blobs/aa/asset-1.jpg',
    };
  }

  void setResponse(Future<Object?> Function(MethodCall call) handler) {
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
    test('sends protocol version and owner and parses asset metadata', () async {
      setResponse((call) async {
        expect(call.method, MediaStorageChannelContract.listAssets);
        expect(
          call.arguments,
          <String, Object?>{
            MediaStorageChannelContract.protocolVersionKey:
                MediaStorageChannelContract.protocolVersion,
            MediaStorageChannelContract.ownerIdKey: 'owner-1',
          },
        );
        return <Object?>[assetResponse()];
      });

      final assets = await adapter.listAssets('owner-1');

      expect(assets, hasLength(1));
      expect(assets.single.assetId, 'asset-1');
      expect(assets.single.ownerId, 'owner-1');
      expect(assets.single.state, MediaAssetState.verified);
      expect(assets.single.widthPx, 1920);
      expect(assets.single.heightPx, 1080);
      expect(assets.single.createdAt, DateTime.utc(2026, 12, 25, 10));
      expect(assets.single.verifiedAt, DateTime.utc(2026, 12, 25, 10, 0, 1));
      expect(assets.single.lastAccessedAt, isNull);
    });

    test('rejects malformed list response as protocol violation', () async {
      setResponse((_) async => assetResponse());

      await expectLater(
        adapter.listAssets('owner-1'),
        throwsA(
          isA<MediaStorageException>().having(
            (error) => error.code,
            'code',
            MediaStorageErrorCode.protocolViolation,
          ),
        ),
      );
    });
  });

  group('resolveAsset', () {
    test('sends owner and asset identifiers and resolves the local path',
        () async {
      setResponse((call) async {
        expect(call.method, MediaStorageChannelContract.resolveAsset);
        expect(
          call.arguments,
          <String, Object?>{
            MediaStorageChannelContract.protocolVersionKey:
                MediaStorageChannelContract.protocolVersion,
            MediaStorageChannelContract.ownerIdKey: 'owner-1',
            MediaStorageChannelContract.assetIdKey: 'asset-1',
          },
        );
        return <String, Object?>{
          ...assetResponse(),
          MediaStorageChannelContract.filePathKey:
              '/private/media/asset-1.jpg',
        };
      });

      final resolved = await adapter.resolveAsset('owner-1', 'asset-1');

      expect(resolved, isA<ResolvedMediaAsset>());
      expect(resolved.asset.assetId, 'asset-1');
      expect(resolved.filePath, '/private/media/asset-1.jpg');
    });

    test('maps ASSET_NOT_FOUND and preserves the native error code', () async {
      setResponse(
        (_) async => throw PlatformException(
          code: 'assetNotFound',
          message: 'Media asset was not found.',
        ),
      );

      await expectLater(
        adapter.resolveAsset('owner-1', 'missing'),
        throwsA(
          isA<MediaStorageException>()
              .having(
                (error) => error.code,
                'code',
                MediaStorageErrorCode.assetNotFound,
              )
              .having(
                (error) => error.platformCode,
                'platformCode',
                'assetNotFound',
              ),
        ),
      );
    });

    test('rejects malformed asset metadata as protocol violation', () async {
      setResponse(
        (_) async => <String, Object?>{
          ...assetResponse(),
          MediaStorageChannelContract.widthPxKey: '1920',
        },
      );

      await expectLater(
        adapter.resolveAsset('owner-1', 'asset-1'),
        throwsA(
          isA<MediaStorageException>().having(
            (error) => error.code,
            'code',
            MediaStorageErrorCode.protocolViolation,
          ),
        ),
      );
    });
  });

  group('deleteInactiveAsset', () {
    test('parses all five native deletion result flags', () async {
      setResponse((call) async {
        expect(call.method, MediaStorageChannelContract.deleteAsset);
        expect(
          call.arguments,
          <String, Object?>{
            MediaStorageChannelContract.protocolVersionKey:
                MediaStorageChannelContract.protocolVersion,
            MediaStorageChannelContract.ownerIdKey: 'owner-1',
            MediaStorageChannelContract.assetIdKey: 'asset-1',
          },
        );
        return <String, Object?>{
          MediaStorageChannelContract.assetDeletedKey: true,
          MediaStorageChannelContract.blobDeletedKey: false,
          MediaStorageChannelContract.blobStillReferencedKey: true,
          MediaStorageChannelContract.fileDeletedKey: false,
          MediaStorageChannelContract.filePendingRecoveryKey: false,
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
