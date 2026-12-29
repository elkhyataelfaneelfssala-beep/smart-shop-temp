import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_download_manifest_client.dart';
import 'package:smart_shop_display/core/storage/media_download_service.dart';
import 'package:smart_shop_display/core/storage/media_download_sync_factory.dart';
import 'package:smart_shop_display/core/storage/media_download_sync_service.dart';
import 'package:smart_shop_display/core/storage/media_download_sync_coordinator.dart';
import 'package:smart_shop_display/core/storage/media_http_transport.dart';
import 'package:smart_shop_display/core/storage/media_storage_port.dart';
import 'package:smart_shop_display/core/storage/media_storage_service.dart';
import 'package:smart_shop_display/core/storage/media_sync_activation_coordinator.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

const _manifestUrl = 'https://manifest.example.test/feed?token=manifest-secret';
const _assetUrl = 'https://cdn.example.test/item.jpg?token=asset-secret';
const _authorization = 'Bearer auth-secret';
final _now = DateTime.utc(2026, 12, 27, 12);
final _bytes = Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);
const _sha256 = '32461d5bd1773012acef0ba15636752949bd7c2ce50f9172159d9f56cf0dd9af';

class _FakeTransport implements MediaHttpTransport {
  _FakeTransport({required this.manifestBody, required this.assetBody});

  final String? manifestBody;
  final Uint8List assetBody;
  final List<Uri> requestedUris = [];
  final List<Map<String, String>> requestHeaders = [];

  @override
  Future<MediaHttpResponse> get(
    Uri source, {
    Map<String, String> headers = const {},
    Duration connectionTimeout = const Duration(seconds: 15),
    Duration idleTimeout = const Duration(seconds: 30),
    MediaHttpCancellationToken? cancellationToken,
  }) async {
    requestedUris.add(source);
    requestHeaders.add(Map<String, String>.of(headers));
    if (source.host == 'manifest.example.test') {
      final body = manifestBody;
      if (body == null) {
        throw StateError('private transport detail');
      }
      return MediaHttpResponse(
        statusCode: 200,
        headers: const {'content-type': 'application/json'},
        body: Stream<List<int>>.value(utf8.encode(body)),
      );
    }
    return MediaHttpResponse(
      statusCode: 200,
      headers: const {'content-type': 'image/jpeg'},
      body: Stream<List<int>>.value(assetBody),
    );
  }
}

class _FakeDownloadStorage implements MediaDownloadStorage {
  _FakeDownloadStorage();

  final List<String> storedAssetIds = [];
  final Map<String, ResolvedMediaAsset> resolved = {};

  @override
  Future<void> storeMediaStream({
    required MediaWriteRequest request,
    required Stream<Uint8List> stream,
    required MediaAssetDescriptor asset,
  }) async {
    final chunks = await stream.toList();
    final actual = chunks.expand((chunk) => chunk).toList(growable: false);
    expect(actual, orderedEquals(_bytes));
    storedAssetIds.add(asset.assetId);
    resolved[asset.assetId] = ResolvedMediaAsset(
      asset: asset,
      filePath: '/private/media/${asset.assetId}',
    );
  }

  @override
  Future<ResolvedMediaAsset> resolveAsset(String ownerId, String assetId) async {
    final value = resolved[assetId];
    if (value == null || value.asset.ownerId != ownerId) {
      throw StateError('not found');
    }
    return value;
  }
}

String _manifestJson({required List<Map<String, Object?>> items}) =>
    jsonEncode({
      'screenId': 'screen-1',
      'playlistId': 'playlist-1',
      'revision': 1,
      'generatedAt': _now.toIso8601String(),
      'items': items,
    });

Map<String, Object?> _item(String assetId) => {
      'assetId': assetId,
      'ownerScope': 'owner-1',
      'sourceUri': _assetUrl,
      'expectedBytes': _bytes.length,
      'sha256': _sha256,
      'mimeType': 'image/jpeg',
      'extension': 'jpg',
      'expiresAt': DateTime.utc(2027, 1, 1).toIso8601String(),
    };

void main() {
  group('MediaDownloadSyncFactory', () {
    test('composes manifest fetch, skips existing item, downloads one missing',
        () async {
      final transport = _FakeTransport(
        manifestBody: _manifestJson(items: [
          _item('already-present'),
          _item('missing-item'),
        ]),
        assetBody: _bytes,
      );
      final downloadStorage = _FakeDownloadStorage();
      final lookedUp = <String>[];
      final service = createMediaDownloadSyncService(
        storageService: MediaStorageService(_UnusedMediaStoragePort()),
        requestProvider: () async => MediaManifestRequest(
          manifestUri: Uri.parse(_manifestUrl),
          headers: const {'Authorization': _authorization},
        ),
        transport: transport,
        clock: () => _now,
        retryDelay: (_) async {},
        downloadStorage: downloadStorage,
        findExisting: (ownerId, assetId) async {
          expect(ownerId, 'owner-1');
          lookedUp.add(assetId);
          return assetId == 'already-present'
              ? MediaDownloadExistingAsset(sha256: _sha256, byteSize: _bytes.length)
              : null;
        },
      );

      final result = await service.synchronize();

      expect(result.status, MediaDownloadSyncServiceStatus.completed);
      expect(result.syncResult?.downloadedCount, 1);
      expect(result.syncResult?.skippedCount, 1);
      expect(result.syncResult?.failedCount, 0);
      expect(lookedUp, ['already-present', 'missing-item']);
      expect(downloadStorage.storedAssetIds, ['missing-item']);
      expect(transport.requestedUris.map((uri) => uri.host),
          ['manifest.example.test', 'cdn.example.test']);
      expect(transport.requestedUris, hasLength(2));
      expect(transport.requestHeaders.first['Authorization'], _authorization);
      expect(transport.requestHeaders.last, isEmpty);
    });

    test(
        'activation factory fetches, skips, downloads, and activates the complete manifest',
        () async {
      final transport = _FakeTransport(
        manifestBody: jsonEncode({
          'screenId': 'screen-factory',
          'playlistId': 'playlist-factory',
          'revision': 7,
          'generatedAt': _now.toIso8601String(),
          'expiresAt': DateTime.utc(2027, 1, 1).toIso8601String(),
          'items': [
            {
              ..._item('already-present'),
              'isRequired': false,
              'displayDurationMs': 4500,
            },
            {
              ..._item('missing-item'),
              'isRequired': true,
              'displayDurationMs': 7000,
            },
          ],
        }),
        assetBody: _bytes,
      );
      final storagePort = _UnusedMediaStoragePort();
      final downloadStorage = _FakeDownloadStorage();
      final lookedUp = <String>[];
      final coordinator = createMediaSyncActivationCoordinator(
        storageService: MediaStorageService(storagePort),
        requestProvider: () async => MediaManifestRequest(
          manifestUri: Uri.parse(_manifestUrl),
          headers: const {'Authorization': _authorization},
        ),
        transport: transport,
        clock: () => _now,
        retryDelay: (_) async {},
        downloadStorage: downloadStorage,
        findExisting: (ownerId, assetId) async {
          expect(ownerId, 'owner-1');
          lookedUp.add(assetId);
          return assetId == 'already-present'
              ? MediaDownloadExistingAsset(
                  sha256: _sha256,
                  byteSize: _bytes.length,
                )
              : null;
        },
      );

      final result = await coordinator.run();

      expect(result.status, MediaSyncActivationStatus.activated);
      expect(result.synchronizationResult.status,
          MediaDownloadSyncServiceStatus.completed);
      expect(result.synchronizationResult.manifest, isNotNull);
      expect(result.synchronizationResult.syncResult?.downloadedCount, 1);
      expect(result.synchronizationResult.syncResult?.skippedCount, 1);
      expect(result.synchronizationResult.syncResult?.failedCount, 0);
      expect(lookedUp, ['already-present', 'missing-item']);
      expect(downloadStorage.storedAssetIds, ['missing-item']);
      expect(transport.requestedUris.map((uri) => uri.host),
          ['manifest.example.test', 'cdn.example.test']);
      expect(transport.requestedUris, hasLength(2));
      expect(transport.requestHeaders.first['Authorization'], _authorization);
      expect(transport.requestHeaders.last, isEmpty);
      expect(result.activatedPlaylist, isNotNull);
      final activated = result.activatedPlaylist!;
      expect(activated.ownerId, 'owner-1');
      expect(activated.screenId, 'screen-factory');
      expect(activated.playlistId, 'playlist-factory');
      expect(activated.revision, 7);
      expect(activated.manifestSha256,
          result.synchronizationResult.manifest!.manifestSha256);
      expect(activated.generatedAt, _now);
      expect(activated.expiresAt, DateTime.utc(2027, 1, 1));
      expect(storagePort.activationCalls, 1);
      expect(storagePort.activatedItems, hasLength(2));
      expect(
        storagePort.activatedItems
            .map((item) => [
                  item.assetId,
                  item.position,
                  item.isRequired,
                  item.durationOverrideMs,
                ])
            .toList(),
        [
          ['already-present', 0, false, 4500],
          ['missing-item', 1, true, 7000],
        ],
      );
    });

    test('manifest fetch failure does not download any item', () async {
      final transport = _FakeTransport(
        manifestBody: null,
        assetBody: _bytes,
      );
      final downloadStorage = _FakeDownloadStorage();
      final service = createMediaDownloadSyncService(
        storageService: MediaStorageService(_UnusedMediaStoragePort()),
        requestProvider: () async => MediaManifestRequest(
          manifestUri: Uri.parse(_manifestUrl),
          headers: const {'Authorization': _authorization},
        ),
        transport: transport,
        clock: () => _now,
        retryDelay: (_) async {},
        downloadStorage: downloadStorage,
        findExisting: (ownerId, assetId) async => null,
      );

      final result = await service.synchronize();

      expect(result.status, MediaDownloadSyncServiceStatus.manifestFetchFailed);
      expect(result.syncResult, isNull);
      expect(downloadStorage.storedAssetIds, isEmpty);
      expect(transport.requestedUris, hasLength(1));
    });

    test('failure results and string representations redact URLs and auth',
        () async {
      final transport = _FakeTransport(
        manifestBody: null,
        assetBody: _bytes,
      );
      final service = createMediaDownloadSyncService(
        storageService: MediaStorageService(_UnusedMediaStoragePort()),
        requestProvider: () async => MediaManifestRequest(
          manifestUri: Uri.parse(_manifestUrl),
          headers: const {'Authorization': _authorization},
        ),
        transport: transport,
        clock: () => _now,
        retryDelay: (_) async {},
        downloadStorage: _FakeDownloadStorage(),
        findExisting: (ownerId, assetId) async => null,
      );

      final result = await service.synchronize();
      final rendered = '$result ${service.toString()}';

      expect(result.status, MediaDownloadSyncServiceStatus.manifestFetchFailed);
      expect(rendered, isNot(contains(_manifestUrl)));
      expect(rendered, isNot(contains(_assetUrl)));
      expect(rendered, isNot(contains('manifest-secret')));
      expect(rendered, isNot(contains('asset-secret')));
      expect(rendered, isNot(contains('auth-secret')));
    });
  });
}

/// The production factory receives this required dependency, but tests inject
/// download storage and the lookup so no native channel is reached.
class _UnusedMediaStoragePort implements MediaStoragePort {
  int activationCalls = 0;
  List<MediaPlaylistItem> activatedItems = const [];
  @override
  Future<MediaStorageInfo> resolveStorageInfo() => throw UnimplementedError();
  @override
  Future<String> beginWrite(MediaWriteRequest request) => throw UnimplementedError();
  @override
  Future<void> appendChunk(String writeHandle, Uint8List bytes, {required int offset}) => throw UnimplementedError();
  @override
  Future<VerifiedMediaWrite> verifyWrite(String writeHandle) => throw UnimplementedError();
  @override
  Future<void> commitAsset(String writeHandle, MediaAssetDescriptor asset) => throw UnimplementedError();
  @override
  Future<List<MediaAssetDescriptor>> listAssets(String ownerId) => throw UnimplementedError();
  @override
  Future<MediaActivePlaylist?> getActivePlaylist({
    required String ownerId,
    required String screenId,
  }) async => null;
  @override
  Future<void> deactivateActivePlaylist({
    required String ownerId,
    required String screenId,
  }) => throw UnimplementedError();

  @override
  Future<ResolvedMediaAsset> resolveAsset(String ownerId, String assetId) => throw UnimplementedError();
  @override
  Future<MediaReadHandle> openAsset(String ownerId, String assetId) => throw UnimplementedError();
  @override
  Future<void> closeAsset(String readHandle) => throw UnimplementedError();
  @override
  Future<MediaAssetDescriptor?> getAssetInfo(String assetId) => throw UnimplementedError();
  @override
  Future<MediaAssetDeletionResult> deleteInactiveAsset(String ownerId, String assetId) => throw UnimplementedError();
  @override
  Future<MediaRecoveryRunReport> runRecovery({required int minimumOrphanBlobAgeMillis}) => throw UnimplementedError();
  @override
  Future<MediaActivatedPlaylist> createAndActivatePlaylist({
    required String ownerId,
    required String screenId,
    required String playlistId,
    required int revision,
    required String manifestSha256,
    required DateTime generatedAt,
    DateTime? expiresAt,
    required List<MediaPlaylistItem> items,
  }) async {
    activationCalls++;
    activatedItems = List<MediaPlaylistItem>.unmodifiable(items);
    final now = DateTime.now().toUtc();
    return MediaActivatedPlaylist(
      ownerId: ownerId,
      screenId: screenId,
      playlistId: playlistId,
      revision: revision,
      manifestSha256: manifestSha256,
      state: 'ACTIVE',
      generatedAt: generatedAt,
      expiresAt: expiresAt,
      createdAt: now,
      activatedAt: now,
      items: items,
    );
  }

  @override
  Future<void> removeStaging(String writeHandle) => throw UnimplementedError();
}
