import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_storage_service.dart';
import 'package:smart_shop_display/core/storage/storage_errors.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

import 'fakes/fake_media_storage_adapter.dart';

void main() {
  const digest =
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  final createdAt = DateTime.utc(2026, 12, 25);

  MediaRecoveryRunReport recoveryReport() {
    return MediaRecoveryRunReport(
      allStepsSucceeded: true,
      writeSessionCleanup: MediaRecoveryStepReport(
        succeeded: true,
        report: MediaRecoverySessionCleanupReport(
          incompleteStagingFilesDeleted: 0,
          incompleteSessionRowsDeleted: 0,
          committedStagingFilesDeleted: 0,
          incompleteSessionRowsRetained: 0,
          failedCount: 0,
          isClean: true,
        ),
      ),
      orphanBlobCleanup: MediaRecoveryStepReport(
        succeeded: true,
        report: MediaRecoveryOrphanBlobCleanupReport(
          deletedCount: 0,
          retainedForAgeCount: 0,
          registeredPreserved: 0,
          failedCount: 0,
        ),
      ),
      missingAssetMarking: MediaRecoveryStepReport(
        succeeded: true,
        report: MediaRecoveryMissingAssetMarkingReport(
          newlyMarkedCount: 0,
          alreadyMarkedCount: 0,
          totalMissingCount: 0,
        ),
      ),
      finalAudit: MediaRecoveryStepReport(
        succeeded: true,
        report: MediaRecoveryAuditReport(
          incompleteWritesWithStaging: 0,
          publishedBlobsNotRegistered: 0,
          registeredAssetsWithMissingFile: 0,
          committedSessionsWithStaging: 0,
          isClean: true,
        ),
      ),
    );
  }

  MediaWriteRequest request({
    String ownerId = 'owner-a',
    String assetId = 'asset-a',
    String sha = digest,
    int expectedBytes = 4,
  }) =>
      MediaWriteRequest(
        ownerId: ownerId,
        assetId: assetId,
        expectedSha256: sha,
        expectedBytes: expectedBytes,
        mimeType: 'image/jpeg',
        extension: 'jpg',
      );

  MediaAssetDescriptor asset({
    String ownerId = 'owner-a',
    String assetId = 'asset-a',
    String sha = digest,
    MediaAssetState state = MediaAssetState.verified,
    String mimeType = 'image/jpeg',
    String extension = 'jpg',
    int? durationMs,
    int byteSize = 4,
  }) =>
      MediaAssetDescriptor(
        assetId: assetId,
        ownerId: ownerId,
        sha256: sha,
        mimeType: mimeType,
        extension: extension,
        byteSize: byteSize,
        relativePath: 'blobs/aa/$digest.$extension',
        state: state,
        createdAt: createdAt,
        durationMs: durationMs,
      );

  MediaWriteRequest videoRequest() => MediaWriteRequest(
        ownerId: 'owner-a',
        assetId: 'asset-a',
        expectedSha256: digest,
        expectedBytes: 4,
        mimeType: 'video/mp4',
        extension: 'mp4',
      );

  MediaAssetDescriptor videoAsset(int durationMs) => asset(
        mimeType: 'video/mp4',
        extension: 'mp4',
        durationMs: durationMs,
      );

  group('MediaStorageService', () {
    test('stores ordered chunks and exposes committed metadata', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);

      await service.storeMedia(
        request: request(),
        chunks: [Uint8List.fromList([1, 2]), Uint8List.fromList([3, 4])],
        asset: asset(),
      );

      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 1);
      expect((await service.getAssetInfo('asset-a'))?.ownerId, 'owner-a');
      expect((await service.openAsset('owner-a', 'asset-a')).byteSize, 4);
    });

    test('streams small chunks and preserves sequential append offsets', () async {
      final fake = _RecordingMediaStorageAdapter();
      final service = MediaStorageService(fake);

      await service.storeMediaStream(
        request: request(),
        stream: Stream<Uint8List>.fromIterable([
          Uint8List.fromList([1]),
          Uint8List.fromList([2, 3]),
          Uint8List.fromList([4]),
        ]),
        asset: asset(),
      );

      expect(fake.appendOffsets, [0, 1, 3]);
      expect(fake.appendLengths, [1, 2, 1]);
      expect(fake.verifyCallCount, 1);
      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 1);
    });

    test('splits an incoming chunk larger than 256 KiB', () async {
      const payloadSize = MediaStorageService.maxStreamAppendChunkBytes + 7;
      final fake = _RecordingMediaStorageAdapter();
      final service = MediaStorageService(fake);

      await service.storeMediaStream(
        request: request(expectedBytes: payloadSize),
        stream: Stream<Uint8List>.value(Uint8List(payloadSize)),
        asset: asset(byteSize: payloadSize),
      );

      expect(fake.appendOffsets, [0, MediaStorageService.maxStreamAppendChunkBytes]);
      expect(fake.appendLengths, [MediaStorageService.maxStreamAppendChunkBytes, 7]);
      expect(fake.appendLengths.every(
        (length) => length <= MediaStorageService.maxStreamAppendChunkBytes,
      ), isTrue);
      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 1);
    });

    test('rejects a short stream before verification and cleans staging', () async {
      final fake = _RecordingMediaStorageAdapter();
      final service = MediaStorageService(fake);

      await expectLater(
        service.storeMediaStream(
          request: request(),
          stream: Stream<Uint8List>.value(Uint8List.fromList([1, 2, 3])),
          asset: asset(),
        ),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.invalidMetadata,
        )),
      );

      expect(fake.verifyCallCount, 0);
      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 0);
    });

    test('stops and cleans staging when the stream exceeds declared size', () async {
      final fake = _RecordingMediaStorageAdapter();
      final service = MediaStorageService(fake);

      await expectLater(
        service.storeMediaStream(
          request: request(),
          stream: Stream<Uint8List>.value(Uint8List.fromList([1, 2, 3, 4, 5])),
          asset: asset(),
        ),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.invalidMetadata,
        )),
      );

      expect(fake.appendOffsets, [0]);
      expect(fake.appendLengths, [4]);
      expect(fake.verifyCallCount, 0);
      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 0);
    });

    test('cleans staging and preserves an upstream stream error', () async {
      final fake = _RecordingMediaStorageAdapter();
      final service = MediaStorageService(fake);
      final originalError = StateError('upstream stream failed');

      Stream<Uint8List> failingStream() async* {
        yield Uint8List.fromList([1, 2]);
        throw originalError;
      }

      await expectLater(
        service.storeMediaStream(
          request: request(),
          stream: failingStream(),
          asset: asset(),
        ),
        throwsA(same(originalError)),
      );

      expect(fake.appendOffsets, [0]);
      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 0);
    });

    test('cleans staging and preserves an append failure', () async {
      final originalError = StateError('native append failed');
      final fake = _RecordingMediaStorageAdapter(
        appendFailure: originalError,
      );
      final service = MediaStorageService(fake);

      await expectLater(
        service.storeMediaStream(
          request: request(),
          stream: Stream<Uint8List>.value(Uint8List.fromList([1, 2, 3, 4])),
          asset: asset(),
        ),
        throwsA(same(originalError)),
      );

      expect(fake.appendOffsets, [0]);
      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 0);
    });

    test('rejects descriptor mismatch before opening a write session', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);

      await expectLater(
        service.storeMedia(
          request: request(),
          chunks: [Uint8List.fromList([1, 2, 3, 4])],
          asset: asset(ownerId: 'owner-b'),
        ),
        throwsA(
          isA<MediaStorageException>().having(
            (error) => error.code,
            'code',
            MediaStorageErrorCode.invalidMetadata,
          ),
        ),
      );
      expect(fake.stagedWriteCount, 0);
    });

    test('cleans staging when payload is shorter than declared', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);

      await expectLater(
        service.storeMedia(
          request: request(),
          chunks: [Uint8List.fromList([1, 2])],
          asset: asset(),
        ),
        throwsA(isA<MediaStorageException>()),
      );
      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 0);
    });

    test('cleans staging when verified digest does not match', () async {
      final fake = FakeMediaStorageAdapter(
        verifiedSha256Override:
            'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      );
      final service = MediaStorageService(fake);

      await expectLater(
        service.storeMedia(
          request: request(),
          chunks: [Uint8List.fromList([1, 2, 3, 4])],
          asset: asset(),
        ),
        throwsA(
          isA<MediaStorageException>().having(
            (error) => error.code,
            'code',
            MediaStorageErrorCode.integrityCheckFailed,
          ),
        ),
      );
      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 0);
    });

    test('accepts video duration differences within the 1000 ms tolerance', () async {
      final fake = FakeMediaStorageAdapter(verifiedDurationMsOverride: 12000);
      final service = MediaStorageService(fake);

      await service.storeMedia(
        request: videoRequest(),
        chunks: [Uint8List.fromList([1, 2, 3, 4])],
        asset: videoAsset(13000),
      );

      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 1);
    });

    test('rejects video duration differences outside tolerance and cleans staging', () async {
      final fake = FakeMediaStorageAdapter(verifiedDurationMsOverride: 11999);
      final service = MediaStorageService(fake);

      await expectLater(
        service.storeMedia(
          request: videoRequest(),
          chunks: [Uint8List.fromList([1, 2, 3, 4])],
          asset: videoAsset(13000),
        ),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.integrityCheckFailed,
        )),
      );
      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 0);
    });

    test('rejects declared or extracted video duration above 55000 and cleans staging', () async {
      // The descriptor constructor rejects an over-limit declared duration
      // before the service can create a staging session.
      expect(() => videoAsset(55001), throwsArgumentError);

      for (final declaredDuration in [54000, 55000]) {
        final fake = FakeMediaStorageAdapter(
          verifiedDurationMsOverride: 55001,
        );
        final service = MediaStorageService(fake);

        await expectLater(
          service.storeMedia(
            request: videoRequest(),
            chunks: [Uint8List.fromList([1, 2, 3, 4])],
            asset: videoAsset(declaredDuration),
          ),
          throwsA(isA<MediaStorageException>().having(
            (error) => error.code,
            'code',
            MediaStorageErrorCode.integrityCheckFailed,
          )),
        );
        expect(fake.stagedWriteCount, 0);
        expect(fake.committedAssetCount, 0);
      }
    });

    test('keeps image verification duration null on both sides', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);

      await service.storeMedia(
        request: request(),
        chunks: [Uint8List.fromList([1, 2, 3, 4])],
        asset: asset(),
      );

      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 1);
    });

    test('does not allow one owner descriptor to match another owner request',
        () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);

      await service.storeMedia(
        request: request(ownerId: 'owner-a', assetId: 'shared-id'),
        chunks: [Uint8List.fromList([1, 2, 3, 4])],
        asset: asset(ownerId: 'owner-a', assetId: 'shared-id'),
      );
      expect((await service.getAssetInfo('shared-id'))?.ownerId, 'owner-a');

      await expectLater(
        service.storeMedia(
          request: request(ownerId: 'owner-b', assetId: 'shared-id'),
          chunks: [Uint8List.fromList([1, 2, 3, 4])],
          asset: asset(ownerId: 'owner-b', assetId: 'shared-id'),
        ),
        throwsA(isA<MediaStorageException>()),
      );
      expect((await service.getAssetInfo('shared-id'))?.ownerId, 'owner-a');
    });

    test('listAssets returns only the requested owner records', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);
      fake.seedAssetForTest(asset(ownerId: 'owner-a', assetId: 'asset-a'));
      fake.seedAssetForTest(asset(ownerId: 'owner-b', assetId: 'asset-b'));

      expect(
        (await service.listAssets('owner-a')).map((value) => value.assetId),
        ['asset-a'],
      );
      expect(await service.listAssets('owner-missing'), isEmpty);
    });

    test('resolveAsset returns metadata and path only for the owner', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);
      fake.seedAssetForTest(asset());
      fake.seedAssetForTest(asset(ownerId: 'owner-b', assetId: 'foreign'));
      fake.seedAssetForTest(
        asset(assetId: 'broken', state: MediaAssetState.error),
      );

      final resolved = await service.resolveAsset('owner-a', 'asset-a');
      expect(resolved.asset.assetId, 'asset-a');
      expect(resolved.filePath, '/fake/asset-a');

      await expectLater(
        service.resolveAsset('owner-a', 'missing'),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.assetNotFound,
        )),
      );
      await expectLater(
        service.resolveAsset('owner-a', 'foreign'),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.assetOwnerMismatch,
        )),
      );
      await expectLater(
        service.resolveAsset('owner-a', 'broken'),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.assetInErrorState,
        )),
      );
    });

    test('returns deletion outcome for the requested owner', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);
      fake.seedAssetForTest(asset());

      final result = await service.deleteInactiveAsset('owner-a', 'asset-a');
      expect(result.assetDeleted, isTrue);
      expect(result.blobDeleted, isTrue);
      expect(result.blobStillReferenced, isFalse);
      expect(result.fileDeleted, isTrue);
      expect(result.filePendingRecovery, isFalse);
      expect(fake.committedAssetCount, 0);
    });

    test('rejects deletion through a different owner scope', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);
      fake.seedAssetForTest(asset());

      await expectLater(
        service.deleteInactiveAsset('owner-b', 'asset-a'),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.assetOwnerMismatch,
        )),
      );
      expect(fake.committedAssetCount, 1);
    });

    test('protects active assets from deletion', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);
      fake.seedAssetForTest(asset(state: MediaAssetState.active));

      await expectLater(
        service.deleteInactiveAsset('owner-a', 'asset-a'),
        throwsA(
          isA<MediaStorageException>().having(
            (error) => error.code,
            'code',
            MediaStorageErrorCode.assetInUse,
          ),
        ),
      );
      expect(fake.committedAssetCount, 1);
    });

    test('forwards Recovery report and minimum orphan age unchanged', () async {
      final report = recoveryReport();
      final fake = FakeMediaStorageAdapter(recoveryReport: report);
      final service = MediaStorageService(fake);

      final result = await service.runRecovery(
        minimumOrphanBlobAgeMillis: 86400000,
      );

      expect(identical(result, report), isTrue);
      expect(fake.recoveryCallCount, 1);
      expect(fake.lastMinimumOrphanBlobAgeMillis, 86400000);
    });

    test('rejects a negative minimum orphan age before calling the port', () {
      final fake = FakeMediaStorageAdapter(recoveryReport: recoveryReport());
      final service = MediaStorageService(fake);

      expect(
        () => service.runRecovery(minimumOrphanBlobAgeMillis: -1),
        throwsArgumentError,
      );
      expect(fake.recoveryCallCount, 0);
    });

    test('creates and activates a playlist through the storage port', () async {
      final expected = MediaActivatedPlaylist(
        ownerId: 'owner-a',
        screenId: 'screen-a',
        playlistId: 'playlist-a',
        revision: 3,
        manifestSha256: digest,
        state: 'ACTIVE',
        generatedAt: createdAt,
        expiresAt: createdAt.add(const Duration(days: 1)),
        createdAt: createdAt,
        activatedAt: createdAt,
        items: const [
          MediaPlaylistItem(assetId: 'asset-a', position: 0, isRequired: true),
          MediaPlaylistItem(
            assetId: 'asset-b',
            position: 1,
            isRequired: false,
            durationOverrideMs: 5000,
          ),
        ],
      );
      final fake = FakeMediaStorageAdapter()
        ..playlistActivationResult = expected;
      final service = MediaStorageService(fake);

      final result = await service.createAndActivatePlaylist(
        ownerId: 'owner-a',
        screenId: 'screen-a',
        playlistId: 'playlist-a',
        revision: 3,
        manifestSha256: digest,
        generatedAt: createdAt,
        expiresAt: createdAt.add(const Duration(days: 1)),
        items: expected.items,
      );

      expect(identical(result, expected), isTrue);
      expect(fake.playlistActivationCallCount, 1);
      expect(fake.lastPlaylistOwnerId, 'owner-a');
      expect(fake.lastPlaylistScreenId, 'screen-a');
      expect(fake.lastPlaylistId, 'playlist-a');
      expect(fake.lastPlaylistRevision, 3);
      expect(fake.lastPlaylistManifestSha256, digest);
      expect(fake.lastPlaylistGeneratedAt, createdAt);
      expect(fake.lastPlaylistExpiresAt, createdAt.add(const Duration(days: 1)));
      expect(fake.lastPlaylistItems, expected.items);
    });

    test('rejects invalid playlist input before calling the storage port', () async {
      final validItems = <MediaPlaylistItem>[
        const MediaPlaylistItem(assetId: 'asset-a', position: 0, isRequired: true),
      ];

      Future<void> expectRejected({
        String ownerId = 'owner-a',
        String screenId = 'screen-a',
        String playlistId = 'playlist-a',
        int revision = 1,
        String manifestSha256 = digest,
        DateTime? generatedAt,
        DateTime? expiresAt,
        List<MediaPlaylistItem>? items,
      }) async {
        final fake = FakeMediaStorageAdapter();
        final service = MediaStorageService(fake);

        expect(
          () => service.createAndActivatePlaylist(
            ownerId: ownerId,
            screenId: screenId,
            playlistId: playlistId,
            revision: revision,
            manifestSha256: manifestSha256,
            generatedAt: generatedAt ?? createdAt,
            expiresAt: expiresAt,
            items: items ?? validItems,
          ),
          throwsArgumentError,
        );
        expect(fake.playlistActivationCallCount, 0);
      }

      await expectRejected(ownerId: '');
      await expectRejected(screenId: '  ');
      await expectRejected(playlistId: '');
      await expectRejected(revision: 0);
      await expectRejected(manifestSha256: 'g' * 64);
      await expectRejected(manifestSha256: 'a' * 63);
      await expectRejected(
        expiresAt: createdAt,
      );
      await expectRejected(items: []);
      await expectRejected(
        items: List<MediaPlaylistItem>.generate(
          101,
          (index) => MediaPlaylistItem(
            assetId: 'asset-$index',
            position: index,
            isRequired: true,
          ),
        ),
      );
      await expectRejected(items: const [
        MediaPlaylistItem(assetId: 'duplicate', position: 0, isRequired: true),
        MediaPlaylistItem(assetId: 'duplicate', position: 1, isRequired: true),
      ]);
      await expectRejected(items: const [
        MediaPlaylistItem(assetId: 'asset-a', position: 0, isRequired: true),
        MediaPlaylistItem(assetId: 'asset-b', position: 0, isRequired: true),
      ]);
      await expectRejected(items: const [
        MediaPlaylistItem(assetId: 'asset-a', position: -1, isRequired: true),
      ]);
      await expectRejected(items: const [
        MediaPlaylistItem(
          assetId: 'asset-a',
          position: 0,
          isRequired: true,
          durationOverrideMs: 0,
        ),
      ]);
    });

    test('preserves the original playlist activation port error', () async {
      final originalError = StateError('native playlist activation failed');
      final fake = FakeMediaStorageAdapter()
        ..playlistActivationError = originalError;
      final service = MediaStorageService(fake);

      await expectLater(
        service.createAndActivatePlaylist(
          ownerId: 'owner-a',
          screenId: 'screen-a',
          playlistId: 'playlist-a',
          revision: 1,
          manifestSha256: digest,
          generatedAt: createdAt,
          items: const [
            MediaPlaylistItem(assetId: 'asset-a', position: 0, isRequired: true),
          ],
        ),
        throwsA(same(originalError)),
      );

      expect(fake.playlistActivationCallCount, 1);
    });

    group('deactivateActivePlaylist', () {
      test('validates owner and screen before delegating', () async {
        final fake = FakeMediaStorageAdapter();
        final service = MediaStorageService(fake);
        await service.deactivateActivePlaylist(ownerId: 'owner-a', screenId: 'screen-a');
        expect(fake.activePlaylistForTest, isNull);
        expect(() => service.deactivateActivePlaylist(ownerId: '', screenId: 'screen-a'),
            throwsArgumentError);
        expect(() => service.deactivateActivePlaylist(ownerId: 'owner-a', screenId: '  '),
            throwsArgumentError);
      });
    });

    group('getActivePlaylist', () {
      MediaActivePlaylist playlist() => MediaActivePlaylist(
        ownerId: 'owner-a',
        screenId: 'screen-a',
        playlistId: 'playlist-a',
        revision: 4,
        manifestSha256: digest,
        state: 'ACTIVE',
        generatedAt: createdAt,
        expiresAt: createdAt.add(const Duration(days: 1)),
        createdAt: createdAt,
        activatedAt: createdAt,
        items: [
          MediaResolvedPlaylistItem(
            assetId: 'asset-a',
            position: 0,
            isRequired: true,
            mimeType: 'image/jpeg',
            filePath: '/placeholder/a.jpg',
            state: MediaAssetState.verified,
          ),
          MediaResolvedPlaylistItem(
            assetId: 'asset-b',
            position: 1,
            isRequired: false,
            durationOverrideMs: 5000,
            mimeType: 'image/png',
            filePath: '/placeholder/b.png',
            state: MediaAssetState.active,
          ),
        ],
      );

      test('returns null when there is no active playlist', () async {
        final service = MediaStorageService(FakeMediaStorageAdapter());
        expect(await service.getActivePlaylist(
          ownerId: 'owner-a', screenId: 'screen-a'), isNull);
      });

      test('returns ordered items with resolved paths and MIME types', () async {
        final fake = FakeMediaStorageAdapter()
          ..activePlaylistForTest = playlist()
          ..seedAssetForTest(asset(assetId: 'asset-a'))
          ..seedAssetForTest(asset(
            assetId: 'asset-b',
            mimeType: 'image/png',
            extension: 'png',
            state: MediaAssetState.active,
          ));
        final result = await MediaStorageService(fake).getActivePlaylist(
          ownerId: 'owner-a', screenId: 'screen-a');

        expect(result, isNotNull);
        expect(result!.items.map((item) => item.assetId), ['asset-a', 'asset-b']);
        expect(result.items.map((item) => item.position), [0, 1]);
        expect(result.items.map((item) => item.filePath),
            ['/fake/asset-a', '/fake/asset-b']);
        expect(result.items.map((item) => item.mimeType),
            ['image/jpeg', 'image/png']);
        expect(result.items.last.durationOverrideMs, 5000);
      });

      test('does not return a path for an item whose file is missing', () async {
        final fake = FakeMediaStorageAdapter()
          ..activePlaylistForTest = playlist()
          ..seedAssetForTest(asset(assetId: 'asset-a'))
          ..seedAssetForTest(asset(
            assetId: 'asset-b', mimeType: 'image/png', extension: 'png'));
        fake.missingAssetFilesForTest.add('asset-b');

        await expectLater(
          MediaStorageService(fake).getActivePlaylist(
            ownerId: 'owner-a', screenId: 'screen-a'),
          throwsA(isA<MediaStorageException>().having(
            (error) => error.code,
            'code',
            MediaStorageErrorCode.assetFileMissing,
          )),
        );
      });

      test('rejects empty ownerId and screenId', () {
        final service = MediaStorageService(FakeMediaStorageAdapter());
        expect(() => service.getActivePlaylist(
          ownerId: '', screenId: 'screen-a'), throwsArgumentError);
        expect(() => service.getActivePlaylist(
          ownerId: 'owner-a', screenId: '  '), throwsArgumentError);
      });
    });

    test('rejects missing assets when opening', () async {
      final service = MediaStorageService(FakeMediaStorageAdapter());
      await expectLater(
        service.openAsset('owner-a', 'missing'),
        throwsA(isA<MediaStorageException>()),
      );
    });
  });
}

class _RecordingMediaStorageAdapter extends FakeMediaStorageAdapter {
  _RecordingMediaStorageAdapter({this.appendFailure});

  final Object? appendFailure;
  final List<int> appendOffsets = [];
  final List<int> appendLengths = [];
  int verifyCallCount = 0;

  @override
  Future<void> appendChunk(
    String writeHandle,
    Uint8List bytes, {
    required int offset,
  }) async {
    appendOffsets.add(offset);
    appendLengths.add(bytes.length);
    final failure = appendFailure;
    if (failure != null) throw failure;
    await super.appendChunk(writeHandle, bytes, offset: offset);
  }

  @override
  Future<VerifiedMediaWrite> verifyWrite(String writeHandle) async {
    verifyCallCount++;
    return super.verifyWrite(writeHandle);
  }
}
