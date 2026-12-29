import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_storage_channel_contract.dart';
import 'package:smart_shop_display/core/storage/storage_errors.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

void main() {
  test('channel identity, protocol version and chunk limit are fixed', () {
    expect(
      MediaStorageChannelContract.channelName,
      'com.smartshopdisplay.smart_shop_display/media_storage_v1',
    );
    expect(MediaStorageChannelContract.protocolVersion, 1);
    expect(MediaStorageChannelContract.maxChunkBytes, 262144);
  });

  test('declares approved methods and owner-scoped read argument sets', () {
    expect(
      MediaStorageChannelContract.methodArguments.keys.toSet(),
      {
        'resolveStorageInfo',
        'beginWrite',
        'appendChunk',
        'verifyWrite',
        'commitAsset',
        'removeStaging',
        'listAssets',
        'getActivePlaylist',
        'deactivateActivePlaylist',
        'resolveAsset',
        'deleteAsset',
        'openAsset',
        'closeAsset',
        'runRecovery',
        'createAndActivatePlaylist',
      },
    );
    expect(
      MediaStorageChannelContract.methodArguments['createAndActivatePlaylist'],
      {
        'protocolVersion',
        'ownerId',
        'screenId',
        'playlistId',
        'revision',
        'manifestSha256',
        'generatedAt',
        'expiresAt',
        'items',
      },
    );
    expect(
      MediaStorageChannelContract.createAndActivatePlaylistResponseKeys,
      {
        'ownerId',
        'screenId',
        'playlistId',
        'revision',
        'manifestSha256',
        'state',
        'generatedAt',
        'expiresAt',
        'createdAt',
        'activatedAt',
        'items',
      },
    );
    expect(MediaStorageChannelContract.methodArguments['listAssets'], {'protocolVersion', 'ownerId'});
    expect(
      MediaStorageChannelContract.methodArguments['getActivePlaylist'],
      {'protocolVersion', 'ownerId', 'screenId'},
    );
    expect(
      MediaStorageChannelContract.methodArguments['deactivateActivePlaylist'],
      {'protocolVersion', 'ownerId', 'screenId'},
    );
    expect(MediaStorageChannelContract.methodArguments['resolveAsset'], {'protocolVersion', 'ownerId', 'assetId'});
    expect(MediaStorageChannelContract.methodArguments['deleteAsset'], {'protocolVersion', 'ownerId', 'assetId'});
    expect(MediaStorageChannelContract.methodArguments['openAsset'], {'protocolVersion', 'ownerId', 'assetId'});
    expect(MediaStorageChannelContract.methodArguments['closeAsset'], {'protocolVersion', 'readHandle'});
    expect(
      MediaStorageChannelContract.methodArguments['runRecovery'],
      {'protocolVersion', 'minimumOrphanBlobAgeMillis'},
    );
    expect(MediaStorageChannelContract.runRecovery, 'runRecovery');
    expect(MediaStorageChannelContract.minimumOrphanBlobAgeMillisKey, 'minimumOrphanBlobAgeMillis');
    expect(
      {
        MediaStorageChannelContract.allStepsSucceededKey,
        MediaStorageChannelContract.writeSessionCleanupKey,
        MediaStorageChannelContract.orphanBlobCleanupKey,
        MediaStorageChannelContract.missingAssetMarkingKey,
        MediaStorageChannelContract.finalAuditKey,
        MediaStorageChannelContract.succeededKey,
        MediaStorageChannelContract.failureKey,
        MediaStorageChannelContract.reportKey,
        MediaStorageChannelContract.incompleteStagingFilesDeletedKey,
        MediaStorageChannelContract.incompleteSessionRowsDeletedKey,
        MediaStorageChannelContract.committedStagingFilesDeletedKey,
        MediaStorageChannelContract.incompleteSessionRowsRetainedKey,
        MediaStorageChannelContract.failedCountKey,
        MediaStorageChannelContract.isCleanKey,
        MediaStorageChannelContract.deletedCountKey,
        MediaStorageChannelContract.retainedForAgeCountKey,
        MediaStorageChannelContract.registeredPreservedKey,
        MediaStorageChannelContract.newlyMarkedCountKey,
        MediaStorageChannelContract.alreadyMarkedCountKey,
        MediaStorageChannelContract.totalMissingCountKey,
        MediaStorageChannelContract.incompleteWritesWithStagingKey,
        MediaStorageChannelContract.publishedBlobsNotRegisteredKey,
        MediaStorageChannelContract.registeredAssetsWithMissingFileKey,
        MediaStorageChannelContract.committedSessionsWithStagingKey,
      },
      {
        'allStepsSucceeded', 'writeSessionCleanup', 'orphanBlobCleanup',
        'missingAssetMarking', 'finalAudit', 'succeeded', 'failure', 'report',
        'incompleteStagingFilesDeleted', 'incompleteSessionRowsDeleted',
        'committedStagingFilesDeleted', 'incompleteSessionRowsRetained',
        'failedCount', 'isClean', 'deletedCount', 'retainedForAgeCount',
        'registeredPreserved', 'newlyMarkedCount', 'alreadyMarkedCount',
        'totalMissingCount', 'incompleteWritesWithStaging',
        'publishedBlobsNotRegistered', 'registeredAssetsWithMissingFile',
        'committedSessionsWithStaging',
      },
    );
    expect(
      MediaStorageChannelContract.methodArguments['beginWrite'],
      {
        'protocolVersion',
        'ownerNamespace',
        'assetId',
        'expectedBytes',
        'expectedSha256',
        'mimeType',
        'extension',
      },
    );
    expect(
      MediaStorageChannelContract.methodArguments['appendChunk'],
      {'protocolVersion', 'writeHandle', 'offset', 'bytes'},
    );
    expect(
      MediaStorageChannelContract.methodArguments.values
          .every((keys) => keys.contains('protocolVersion')),
      isTrue,
    );
  });

  test('commitAsset accepts only base asset fields and approved optional metadata', () {
    expect(
      MediaStorageChannelContract.assetDescriptionKeys,
      {
        'assetId',
        'ownerId',
        'sha256',
        'mimeType',
        'extension',
        'byteSize',
        'durationMs',
        'widthPx',
        'heightPx',
        'expiresAt',
      },
    );
    expect(
      MediaStorageChannelContract.optionalAssetMetadataKeys,
      {'durationMs', 'widthPx', 'heightPx', 'expiresAt'},
    );
    expect(MediaStorageChannelContract.assetDescriptionKeys, isNot(contains('state')));
    expect(MediaStorageChannelContract.assetDescriptionKeys, isNot(contains('createdAt')));
    expect(MediaStorageChannelContract.assetDescriptionKeys, isNot(contains('verifiedAt')));
  });

  test('WebM duration is accepted and video duration is mandatory and bounded', () {
    expect(
      () => MediaStorageChannelContract.validateCommitAssetMetadata(
        mimeType: 'video/webm',
        durationMs: 55000,
      ),
      returnsNormally,
    );
    expect(
      () => MediaStorageChannelContract.validateCommitAssetMetadata(
        mimeType: 'video/mp4',
      ),
      throwsArgumentError,
    );
    expect(
      () => MediaStorageChannelContract.validateCommitAssetMetadata(
        mimeType: 'video/webm',
        durationMs: 55001,
      ),
      throwsArgumentError,
    );
  });

  test('dimensions must be both absent or both positive', () {
    expect(
      () => MediaStorageChannelContract.validateCommitAssetMetadata(
        mimeType: 'image/jpeg',
        widthPx: 640,
      ),
      throwsArgumentError,
    );
    expect(
      () => MediaStorageChannelContract.validateCommitAssetMetadata(
        mimeType: 'image/jpeg',
        widthPx: 640,
        heightPx: 480,
      ),
      returnsNormally,
    );
  });

  test('expiry must be a valid ISO-8601 UTC timestamp ending in Z', () {
    expect(
      () => MediaStorageChannelContract.validateCommitAssetMetadata(
        mimeType: 'image/png',
        expiresAt: 'not-a-timestamp',
      ),
      throwsArgumentError,
    );
    expect(
      () => MediaStorageChannelContract.validateCommitAssetMetadata(
        mimeType: 'image/png',
        expiresAt: '2026-02-30T12:30:00Z',
      ),
      throwsArgumentError,
    );
    expect(
      () => MediaStorageChannelContract.validateCommitAssetMetadata(
        mimeType: 'image/png',
        expiresAt: '2026-12-25T12:30:00Z',
      ),
      returnsNormally,
    );
  });

  test('duration on non-video media follows schema: optional, positive if supplied', () {
    expect(
      () => MediaStorageChannelContract.validateCommitAssetMetadata(
        mimeType: 'audio/mpeg',
      ),
      returnsNormally,
    );
    expect(
      () => MediaStorageChannelContract.validateCommitAssetMetadata(
        mimeType: 'image/jpeg',
        durationMs: 0,
      ),
      throwsArgumentError,
    );
  });

  test('Dart format allowlist is the approved seven MIME types and eight pairs', () {
    expect(MediaAssetDescriptor.isSupportedMimeType('audio/mpeg'), isTrue);
    expect(MediaAssetDescriptor.isSupportedExtension('mp3'), isTrue);
    expect(MediaAssetDescriptor.isSupportedMimeType('audio/mp4'), isTrue);
    expect(MediaAssetDescriptor.isSupportedExtension('m4a'), isTrue);
    expect(
      MediaAssetDescriptor.supportedFormats,
      {
        'image/jpeg': {'jpg', 'jpeg'},
        'image/png': {'png'},
        'image/webp': {'webp'},
        'video/mp4': {'mp4'},
        'audio/mpeg': {'mp3'},
        'audio/mp4': {'m4a'},
        'video/webm': {'webm'},
      },
    );
  });

  test('wire error names cover every platform-neutral error code exactly', () {
    expect(
      MediaStorageChannelContract.errorCodes.keys.toSet(),
      MediaStorageErrorCode.values.toSet(),
    );
    expect(MediaStorageChannelContract.errorCodes[MediaStorageErrorCode.assetOwnerMismatch], 'assetOwnerMismatch');
    expect(MediaStorageChannelContract.errorCodes[MediaStorageErrorCode.assetFileMissing], 'assetFileMissing');
    expect(MediaStorageChannelContract.errorCodes[MediaStorageErrorCode.assetInErrorState], 'assetInErrorState');
    for (final code in MediaStorageErrorCode.values) {
      expect(MediaStorageChannelContract.errorCodes[code], code.name);
    }
  });
}
