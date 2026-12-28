import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_download_manifest_client.dart';
import 'package:smart_shop_display/core/storage/media_download_models.dart';
import 'package:smart_shop_display/core/storage/media_download_sync_coordinator.dart';
import 'package:smart_shop_display/core/storage/media_download_sync_service.dart';
import 'package:smart_shop_display/core/storage/media_http_transport.dart';
import 'package:smart_shop_display/core/storage/media_sync_activation_coordinator.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

final _generatedAt = DateTime.utc(2026, 12, 27, 12);
final _expiresAt = DateTime.utc(2027, 1, 1);

MediaDownloadDescriptor _descriptor({
  required String assetId,
  String ownerScope = 'owner-shared',
  bool isRequired = true,
  int? displayDurationMs,
}) =>
    MediaDownloadDescriptor(
      sourceUri: Uri.parse('https://cdn.example.test/$assetId'),
      assetId: assetId,
      ownerScope: ownerScope,
      expectedBytes: 128,
      sha256: 'a' * 64,
      mimeType: 'image/jpeg',
      extension: 'jpg',
      expiresAt: _expiresAt,
      isRequired: isRequired,
      displayDurationMs: displayDurationMs,
    );

MediaDownloadManifest _manifest() => MediaDownloadManifest(
      screenId: 'screen-exact',
      playlistId: 'playlist-exact',
      revision: 9,
      generatedAt: _generatedAt,
      expiresAt: _expiresAt,
      manifestSha256: 'b' * 64,
      items: [
        _descriptor(
          assetId: 'asset-second',
          isRequired: false,
          displayDurationMs: 4500,
        ),
        _descriptor(
          assetId: 'asset-first',
          displayDurationMs: 7000,
        ),
      ],
    );

MediaDownloadSyncResult _syncResult({bool cancelled = false, bool failed = false}) =>
    MediaDownloadSyncResult(
      downloadedCount: failed ? 0 : 2,
      skippedCount: 0,
      failures: failed
          ? const [
              MediaDownloadSyncItemFailure(
                assetId: 'asset-second',
                reason: MediaDownloadSyncFailureReason.downloadFailed,
              ),
            ]
          : const [],
      cancelled: cancelled,
    );

Future<MediaDownloadSyncServiceResult> _completedResult(
  MediaDownloadManifest manifest,
) =>
    MediaDownloadSyncService(
      fetchComplete: ({cancellationToken}) async => manifest,
      synchronizeManifest: (items, {cancellationToken}) async =>
          _syncResult(),
    ).synchronize();

Future<MediaActivatedPlaylist> _activated({
  required String ownerId,
  required String screenId,
  required String playlistId,
  required int revision,
  required String manifestSha256,
  required DateTime generatedAt,
  DateTime? expiresAt,
  required List<MediaPlaylistItem> items,
}) async =>
    MediaActivatedPlaylist(
      ownerId: ownerId,
      screenId: screenId,
      playlistId: playlistId,
      revision: revision,
      manifestSha256: manifestSha256,
      state: 'ACTIVE',
      generatedAt: generatedAt,
      expiresAt: expiresAt,
      createdAt: _generatedAt,
      activatedAt: _generatedAt,
      items: items,
    );

void main() {
  group('MediaSyncActivationCoordinator', () {
    test('activates once with the complete manifest and ordered playlist data',
        () async {
      final manifest = _manifest();
      final syncResult = await _completedResult(manifest);
      var activationCalls = 0;
      Map<String, Object?>? received;
      final activated = await _activated(
        ownerId: 'owner-shared',
        screenId: manifest.screenId,
        playlistId: manifest.playlistId,
        revision: manifest.revision,
        manifestSha256: manifest.manifestSha256,
        generatedAt: manifest.generatedAt,
        expiresAt: manifest.expiresAt,
        items: const [],
      );
      final coordinator = MediaSyncActivationCoordinator(
        synchronize: ({cancellationToken}) async => syncResult,
        activate: ({
          required ownerId,
          required screenId,
          required playlistId,
          required revision,
          required manifestSha256,
          required generatedAt,
          expiresAt,
          required items,
        }) async {
          activationCalls++;
          received = {
            'ownerId': ownerId,
            'screenId': screenId,
            'playlistId': playlistId,
            'revision': revision,
            'manifestSha256': manifestSha256,
            'generatedAt': generatedAt,
            'expiresAt': expiresAt,
            'items': items,
          };
          return activated;
        },
      );

      final result = await coordinator.run();

      expect(activationCalls, 1);
      expect(result.status, MediaSyncActivationStatus.activated);
      expect(identical(result.synchronizationResult, syncResult), isTrue);
      expect(identical(result.activatedPlaylist, activated), isTrue);
      expect(received, {
        'ownerId': 'owner-shared',
        'screenId': 'screen-exact',
        'playlistId': 'playlist-exact',
        'revision': 9,
        'manifestSha256': 'b' * 64,
        'generatedAt': _generatedAt,
        'expiresAt': _expiresAt,
        'items': isA<List<MediaPlaylistItem>>(),
      });
      final receivedItems = received!['items'] as List<MediaPlaylistItem>;
      expect(
        receivedItems
            .map((item) => [
                  item.assetId,
                  item.position,
                  item.isRequired,
                  item.durationOverrideMs,
                ])
            .toList(),
        [
          ['asset-second', 0, false, 4500],
          ['asset-first', 1, true, 7000],
        ],
      );
    });

    test('does not activate after synchronizationFailed', () async {
      final manifest = _manifest();
      final syncResult = await MediaDownloadSyncService(
        fetchComplete: ({cancellationToken}) async => manifest,
        synchronizeManifest: (items, {cancellationToken}) async =>
            _syncResult(failed: true),
      ).synchronize();
      var activationCalls = 0;
      final coordinator = MediaSyncActivationCoordinator(
        synchronize: ({cancellationToken}) async => syncResult,
        activate: ({
          required ownerId,
          required screenId,
          required playlistId,
          required revision,
          required manifestSha256,
          required generatedAt,
          expiresAt,
          required items,
        }) async {
          activationCalls++;
          return _activated(
            ownerId: ownerId,
            screenId: screenId,
            playlistId: playlistId,
            revision: revision,
            manifestSha256: manifestSha256,
            generatedAt: generatedAt,
            expiresAt: expiresAt,
            items: items,
          );
        },
      );

      final result = await coordinator.run();

      expect(syncResult.status, MediaDownloadSyncServiceStatus.synchronizationFailed);
      expect(result.status, MediaSyncActivationStatus.synchronizationNotCompleted);
      expect(identical(result.synchronizationResult, syncResult), isTrue);
      expect(activationCalls, 0);
    });

    test('does not activate after manifestFetchFailed', () async {
      final syncResult = await MediaDownloadSyncService(
        fetchComplete: ({cancellationToken}) async {
          throw const MediaManifestFetchException(
            MediaManifestFetchFailure.transport,
          );
        },
        synchronizeManifest: (items, {cancellationToken}) async =>
            _syncResult(),
      ).synchronize();
      var activationCalls = 0;
      final coordinator = MediaSyncActivationCoordinator(
        synchronize: ({cancellationToken}) async => syncResult,
        activate: ({
          required ownerId,
          required screenId,
          required playlistId,
          required revision,
          required manifestSha256,
          required generatedAt,
          expiresAt,
          required items,
        }) async {
          activationCalls++;
          throw StateError('must not be called');
        },
      );

      final result = await coordinator.run();

      expect(syncResult.status, MediaDownloadSyncServiceStatus.manifestFetchFailed);
      expect(result.status, MediaSyncActivationStatus.synchronizationNotCompleted);
      expect(activationCalls, 0);
    });

    test('does not activate after cancellation', () async {
      final token = MediaHttpCancellationToken();
      final started = Completer<void>();
      final service = MediaDownloadSyncService(
        fetchComplete: ({cancellationToken}) async {
          started.complete();
          await cancellationToken!.whenCancelled;
          throw const MediaManifestFetchException(
            MediaManifestFetchFailure.cancelled,
          );
        },
        synchronizeManifest: (items, {cancellationToken}) async =>
            _syncResult(),
      );
      var activationCalls = 0;
      final coordinator = MediaSyncActivationCoordinator(
        synchronize: ({cancellationToken}) =>
            service.synchronize(cancellationToken: cancellationToken),
        activate: ({
          required ownerId,
          required screenId,
          required playlistId,
          required revision,
          required manifestSha256,
          required generatedAt,
          expiresAt,
          required items,
        }) async {
          activationCalls++;
          throw StateError('must not be called');
        },
      );

      final pending = coordinator.run(cancellationToken: token);
      await started.future;
      token.cancel();
      final result = await pending;

      expect(result.synchronizationResult.status,
          MediaDownloadSyncServiceStatus.cancelled);
      expect(result.status,
          MediaSyncActivationStatus.synchronizationNotCompleted);
      expect(activationCalls, 0);
    });

    test('does not activate when synchronization service is busy', () async {
      final fetchStarted = Completer<void>();
      final releaseFetch = Completer<MediaDownloadManifest>();
      final service = MediaDownloadSyncService(
        fetchComplete: ({cancellationToken}) {
          fetchStarted.complete();
          return releaseFetch.future;
        },
        synchronizeManifest: (items, {cancellationToken}) async =>
            _syncResult(),
      );
      final first = service.synchronize();
      await fetchStarted.future;
      var activationCalls = 0;
      final coordinator = MediaSyncActivationCoordinator(
        synchronize: ({cancellationToken}) =>
            service.synchronize(cancellationToken: cancellationToken),
        activate: ({
          required ownerId,
          required screenId,
          required playlistId,
          required revision,
          required manifestSha256,
          required generatedAt,
          expiresAt,
          required items,
        }) async {
          activationCalls++;
          throw StateError('must not be called');
        },
      );

      final result = await coordinator.run();
      releaseFetch.complete(_manifest());
      await first;

      expect(result.synchronizationResult.status,
          MediaDownloadSyncServiceStatus.busy);
      expect(result.status,
          MediaSyncActivationStatus.synchronizationNotCompleted);
      expect(activationCalls, 0);
    });

    test('retains synchronization result and activation exception on failure',
        () async {
      final syncResult = await _completedResult(_manifest());
      final activationError = StateError('activation rejected');
      var activationCalls = 0;
      final coordinator = MediaSyncActivationCoordinator(
        synchronize: ({cancellationToken}) async => syncResult,
        activate: ({
          required ownerId,
          required screenId,
          required playlistId,
          required revision,
          required manifestSha256,
          required generatedAt,
          expiresAt,
          required items,
        }) async {
          activationCalls++;
          throw activationError;
        },
      );

      final result = await coordinator.run();

      expect(activationCalls, 1);
      expect(result.status, MediaSyncActivationStatus.activationFailed);
      expect(identical(result.synchronizationResult, syncResult), isTrue);
      expect(identical(result.activationError, activationError), isTrue);
      expect(result.activatedPlaylist, isNull);
    });
  });
}
