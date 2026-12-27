import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_download_manifest_client.dart';
import 'package:smart_shop_display/core/storage/media_download_models.dart';
import 'package:smart_shop_display/core/storage/media_download_sync_coordinator.dart';
import 'package:smart_shop_display/core/storage/media_download_sync_service.dart';
import 'package:smart_shop_display/core/storage/media_http_transport.dart';

const _secretUrl = 'https://cdn.example.test/manifest?token=private-sync-token';

MediaDownloadDescriptor _descriptor({String assetId = 'asset-one'}) =>
    MediaDownloadDescriptor(
      sourceUri: Uri.parse(_secretUrl),
      assetId: assetId,
      ownerScope: 'owner-one',
      expectedBytes: 128,
      sha256: 'a' * 64,
      mimeType: 'image/jpeg',
      extension: 'jpg',
      expiresAt: DateTime.utc(2027, 1, 1),
    );

MediaDownloadSyncResult _syncResult({bool cancelled = false}) =>
    MediaDownloadSyncResult(
      downloadedCount: 1,
      skippedCount: 0,
      failures: const [],
      cancelled: cancelled,
    );

void main() {
  group('MediaDownloadSyncService', () {
    test('fetches manifest and passes the same descriptors to synchronization',
        () async {
      final descriptors = [_descriptor(), _descriptor(assetId: 'asset-two')];
      List<MediaDownloadDescriptor>? received;
      MediaHttpCancellationToken? fetchToken;
      MediaHttpCancellationToken? syncToken;
      final service = MediaDownloadSyncService(
        fetchManifest: ({cancellationToken}) async {
          fetchToken = cancellationToken;
          return descriptors;
        },
        synchronizeManifest: (items, {cancellationToken}) async {
          received = items;
          syncToken = cancellationToken;
          return _syncResult();
        },
      );
      final token = MediaHttpCancellationToken();

      final result = await service.synchronize(cancellationToken: token);

      expect(result.status, MediaDownloadSyncServiceStatus.completed);
      expect(result.syncResult?.downloadedCount, 1);
      expect(identical(received, descriptors), isTrue);
      expect(identical(fetchToken, token), isTrue);
      expect(identical(syncToken, token), isTrue);
      expect(service.isRunning, isFalse);
    });

    test('fetch failure is classified and never invokes synchronization',
        () async {
      var syncCalls = 0;
      final service = MediaDownloadSyncService(
        fetchManifest: ({cancellationToken}) async {
          throw const MediaManifestFetchException(
            MediaManifestFetchFailure.httpStatus,
            statusCode: 503,
          );
        },
        synchronizeManifest: (items, {cancellationToken}) async {
          syncCalls++;
          return _syncResult();
        },
      );

      final result = await service.synchronize();

      expect(result.status, MediaDownloadSyncServiceStatus.manifestFetchFailed);
      expect(result.fetchFailure, MediaManifestFetchFailure.httpStatus);
      expect(syncCalls, 0);
      expect(service.isRunning, isFalse);
    });

    test('a concurrent request returns busy without starting another fetch',
        () async {
      final fetchStarted = Completer<void>();
      final releaseFetch = Completer<List<MediaDownloadDescriptor>>();
      var fetchCalls = 0;
      final service = MediaDownloadSyncService(
        fetchManifest: ({cancellationToken}) {
          fetchCalls++;
          fetchStarted.complete();
          return releaseFetch.future;
        },
        synchronizeManifest: (items, {cancellationToken}) async =>
            _syncResult(),
      );

      final first = service.synchronize();
      await fetchStarted.future;
      final second = await service.synchronize();

      expect(second.status, MediaDownloadSyncServiceStatus.busy);
      expect(fetchCalls, 1);
      releaseFetch.complete([_descriptor()]);
      expect((await first).status, MediaDownloadSyncServiceStatus.completed);
      expect(fetchCalls, 1);
    });

    test('cancellation during fetch reaches fetch and prevents synchronization',
        () async {
      final token = MediaHttpCancellationToken();
      final fetchStarted = Completer<void>();
      var receivedTokenIsSame = false;
      var syncCalls = 0;
      final service = MediaDownloadSyncService(
        fetchManifest: ({cancellationToken}) async {
          receivedTokenIsSame = identical(cancellationToken, token);
          fetchStarted.complete();
          await cancellationToken!.whenCancelled;
          throw const MediaManifestFetchException(
            MediaManifestFetchFailure.cancelled,
          );
        },
        synchronizeManifest: (items, {cancellationToken}) async {
          syncCalls++;
          return _syncResult();
        },
      );

      final pending = service.synchronize(cancellationToken: token);
      await fetchStarted.future;
      token.cancel();
      final result = await pending;

      expect(receivedTokenIsSame, isTrue);
      expect(result.status, MediaDownloadSyncServiceStatus.cancelled);
      expect(syncCalls, 0);
      expect(service.isRunning, isFalse);
    });

    test('cancellation during synchronization reaches the coordinator',
        () async {
      final token = MediaHttpCancellationToken();
      final syncStarted = Completer<void>();
      var receivedTokenIsSame = false;
      final service = MediaDownloadSyncService(
        fetchManifest: ({cancellationToken}) async => [_descriptor()],
        synchronizeManifest: (items, {cancellationToken}) async {
          receivedTokenIsSame = identical(cancellationToken, token);
          syncStarted.complete();
          await cancellationToken!.whenCancelled;
          return _syncResult(cancelled: true);
        },
      );

      final pending = service.synchronize(cancellationToken: token);
      await syncStarted.future;
      token.cancel();
      final result = await pending;

      expect(receivedTokenIsSame, isTrue);
      expect(result.status, MediaDownloadSyncServiceStatus.cancelled);
      expect(service.isRunning, isFalse);
    });

    test('a new request succeeds after a previous synchronization failure',
        () async {
      var syncCalls = 0;
      final service = MediaDownloadSyncService(
        fetchManifest: ({cancellationToken}) async => [_descriptor()],
        synchronizeManifest: (items, {cancellationToken}) async {
          syncCalls++;
          if (syncCalls == 1) throw StateError('temporary private failure');
          return _syncResult();
        },
      );

      final failed = await service.synchronize();
      final succeeded = await service.synchronize();

      expect(failed.status, MediaDownloadSyncServiceStatus.synchronizationFailed);
      expect(succeeded.status, MediaDownloadSyncServiceStatus.completed);
      expect(syncCalls, 2);
      expect(service.isRunning, isFalse);
    });

    test('result and error rendering never expose manifest URLs or tokens',
        () async {
      final service = MediaDownloadSyncService(
        fetchManifest: ({cancellationToken}) async {
          throw StateError('request failed: $_secretUrl');
        },
        synchronizeManifest: (items, {cancellationToken}) async =>
            _syncResult(),
      );

      final result = await service.synchronize();
      final rendered = '$result ${result.fetchFailure}';

      expect(result.status, MediaDownloadSyncServiceStatus.manifestFetchFailed);
      expect(rendered, isNot(contains(_secretUrl)));
      expect(rendered, isNot(contains('private-sync-token')));
      expect(rendered, isNot(contains('cdn.example.test')));
      expect(service.toString(), isNot(contains('cdn.example.test')));
    });
  });
}
