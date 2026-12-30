import 'storage_errors.dart';

/// Versioned, platform-neutral contract for the native media write channel.
///
/// This defines the wire protocol only; it does not install a MethodChannel
/// handler or authenticate the owner namespace.
abstract final class MediaStorageChannelContract {
  static const String channelName =
      'com.smartshopdisplay.smart_shop_display/media_storage_v1';
  static const int protocolVersion = 1;
  static const int maxChunkBytes = 256 * 1024;
  static const int maxVideoDurationMs = 55000;

  static const String resolveStorageInfo = 'resolveStorageInfo';
  static const String beginWrite = 'beginWrite';
  static const String appendChunk = 'appendChunk';
  static const String verifyWrite = 'verifyWrite';
  static const String commitAsset = 'commitAsset';
  static const String removeStaging = 'removeStaging';
  static const String listAssets = 'listAssets';
  static const String resolveAsset = 'resolveAsset';
  static const String deleteAsset = 'deleteAsset';
  static const String openAsset = 'openAsset';
  static const String closeAsset = 'closeAsset';
  static const String runRecovery = 'runRecovery';
  static const String createAndActivatePlaylist = 'createAndActivatePlaylist';
  static const String getActivePlaylist = 'getActivePlaylist';
  static const String deactivateActivePlaylist = 'deactivateActivePlaylist';

  static const String protocolVersionKey = 'protocolVersion';
  static const String ownerNamespaceKey = 'ownerNamespace';
  static const String assetIdKey = 'assetId';
  static const String expectedBytesKey = 'expectedBytes';
  static const String expectedSha256Key = 'expectedSha256';
  static const String mimeTypeKey = 'mimeType';
  static const String extensionKey = 'extension';
  static const String writeHandleKey = 'writeHandle';
  static const String readHandleKey = 'readHandle';
  static const String offsetKey = 'offset';
  static const String bytesKey = 'bytes';
  static const String assetKey = 'asset';
  static const String ownerIdKey = 'ownerId';
  static const String minimumOrphanBlobAgeMillisKey = 'minimumOrphanBlobAgeMillis';
  static const String screenIdKey = 'screenId';
  static const String playlistIdKey = 'playlistId';
  static const String revisionKey = 'revision';
  static const String manifestSha256Key = 'manifestSha256';
  static const String generatedAtKey = 'generatedAt';
  static const String itemsKey = 'items';
  static const String positionKey = 'position';
  static const String isRequiredKey = 'isRequired';
  static const String durationOverrideMsKey = 'durationOverrideMs';
  static const String activatedAtKey = 'activatedAt';
  static const String filePathKey = 'filePath';


  // Recovery response keys.
  static const String allStepsSucceededKey = 'allStepsSucceeded';
  static const String writeSessionCleanupKey = 'writeSessionCleanup';
  static const String orphanBlobCleanupKey = 'orphanBlobCleanup';
  static const String missingAssetMarkingKey = 'missingAssetMarking';
  static const String finalAuditKey = 'finalAudit';
  static const String succeededKey = 'succeeded';
  static const String failureKey = 'failure';
  static const String reportKey = 'report';

  // Recovery report counter keys.
  static const String incompleteStagingFilesDeletedKey = 'incompleteStagingFilesDeleted';
  static const String incompleteSessionRowsDeletedKey = 'incompleteSessionRowsDeleted';
  static const String committedStagingFilesDeletedKey = 'committedStagingFilesDeleted';
  static const String incompleteSessionRowsRetainedKey = 'incompleteSessionRowsRetained';
  static const String failedCountKey = 'failedCount';
  static const String isCleanKey = 'isClean';
  static const String deletedCountKey = 'deletedCount';
  static const String retainedForAgeCountKey = 'retainedForAgeCount';
  static const String registeredPreservedKey = 'registeredPreserved';
  static const String newlyMarkedCountKey = 'newlyMarkedCount';
  static const String alreadyMarkedCountKey = 'alreadyMarkedCount';
  static const String totalMissingCountKey = 'totalMissingCount';
  static const String incompleteWritesWithStagingKey = 'incompleteWritesWithStaging';
  static const String publishedBlobsNotRegisteredKey = 'publishedBlobsNotRegistered';
  static const String registeredAssetsWithMissingFileKey = 'registeredAssetsWithMissingFile';
  static const String committedSessionsWithStagingKey = 'committedSessionsWithStaging';

  // Native asset response fields.
  static const String sha256Key = 'sha256';
  static const String byteSizeKey = 'byteSize';
  static const String stateKey = 'state';
  static const String createdAtKey = 'createdAt';
  static const String verifiedAtKey = 'verifiedAt';
  static const String lastAccessedAtKey = 'lastAccessedAt';
  static const String relativePathKey = 'relativePath';
  static const String assetDeletedKey = 'assetDeleted';
  static const String blobDeletedKey = 'blobDeleted';
  static const String blobStillReferencedKey = 'blobStillReferenced';
  static const String fileDeletedKey = 'fileDeleted';
  static const String filePendingRecoveryKey = 'filePendingRecovery';
  static const Set<String> openAssetResponseKeys = {
    readHandleKey,
    byteSizeKey,
    mimeTypeKey,
  };

  static const Set<String> assetResponseKeys = {
    assetIdKey,
    ownerIdKey,
    sha256Key,
    mimeTypeKey,
    extensionKey,
    byteSizeKey,
    durationMsKey,
    widthPxKey,
    heightPxKey,
    stateKey,
    expiresAtKey,
    createdAtKey,
    verifiedAtKey,
    lastAccessedAtKey,
    relativePathKey,
  };
  static const Set<String> resolvedAssetResponseKeys = {
    ...assetResponseKeys,
    filePathKey,
  };

  static const String durationMsKey = 'durationMs';
  static const String widthPxKey = 'widthPx';
  static const String heightPxKey = 'heightPx';
  static const String expiresAtKey = 'expiresAt';

  /// Exact top-level argument keys accepted by each method.
  /// Optional asset metadata keys are listed in [optionalAssetMetadataKeys].
  static const Map<String, Set<String>> methodArguments = {
    resolveStorageInfo: {protocolVersionKey},
    beginWrite: {
      protocolVersionKey,
      ownerNamespaceKey,
      assetIdKey,
      expectedBytesKey,
      expectedSha256Key,
      mimeTypeKey,
      extensionKey,
    },
    appendChunk: {
      protocolVersionKey,
      writeHandleKey,
      offsetKey,
      bytesKey,
    },
    verifyWrite: {protocolVersionKey, writeHandleKey},
    commitAsset: {protocolVersionKey, writeHandleKey, assetKey},
    removeStaging: {protocolVersionKey, writeHandleKey},
    listAssets: {protocolVersionKey, ownerIdKey},
    getActivePlaylist: {protocolVersionKey, ownerIdKey, screenIdKey},
    deactivateActivePlaylist: {protocolVersionKey, ownerIdKey, screenIdKey},
    resolveAsset: {protocolVersionKey, ownerIdKey, assetIdKey},
    deleteAsset: {protocolVersionKey, ownerIdKey, assetIdKey},
    openAsset: {protocolVersionKey, ownerIdKey, assetIdKey},
    closeAsset: {protocolVersionKey, readHandleKey},
    runRecovery: {protocolVersionKey, minimumOrphanBlobAgeMillisKey},
    createAndActivatePlaylist: {
      protocolVersionKey,
      ownerIdKey,
      screenIdKey,
      playlistIdKey,
      revisionKey,
      manifestSha256Key,
      generatedAtKey,
      expiresAtKey,
      itemsKey,
    },
  };

  /// Exact fields returned when reading the active playlist.
  static const Set<String> getActivePlaylistResponseKeys = {
    ownerIdKey, screenIdKey, playlistIdKey, revisionKey, manifestSha256Key,
    stateKey, generatedAtKey, expiresAtKey, createdAtKey, activatedAtKey, itemsKey,
  };

  /// Exact fields returned for each resolved active playlist item.
  static const Set<String> activePlaylistItemResponseKeys = {
    assetIdKey, positionKey, isRequiredKey, durationOverrideMsKey,
    mimeTypeKey, filePathKey, stateKey,
  };

  /// Exact fields returned after the playlist has been atomically activated.
  static const Set<String> createAndActivatePlaylistResponseKeys = {
    ownerIdKey,
    screenIdKey,
    playlistIdKey,
    revisionKey,
    manifestSha256Key,
    stateKey,
    generatedAtKey,
    expiresAtKey,
    createdAtKey,
    activatedAtKey,
    itemsKey,
  };

  /// Exact accepted fields for each playlist item.
  static const Set<String> playlistItemArgumentKeys = {
    assetIdKey,
    positionKey,
    isRequiredKey,
    durationOverrideMsKey,
  };

  /// Asset description keys accepted by commitAsset. Server/native-generated
  /// timestamps and lifecycle state are intentionally not client inputs.
  static const Set<String> assetDescriptionKeys = {
    'assetId',
    'ownerId',
    'sha256',
    'mimeType',
    'extension',
    'byteSize',
    durationMsKey,
    widthPxKey,
    heightPxKey,
    expiresAtKey,
  };

  static const Set<String> optionalAssetMetadataKeys = {
    durationMsKey,
    widthPxKey,
    heightPxKey,
    expiresAtKey,
  };

  /// Validate optional metadata against the Phase 5 SQLite v1 constraints.
  ///
  /// Video duration is mandatory and bounded to 1..55000 ms. Other supported
  /// media may omit duration; when supplied it must be positive, matching the
  /// schema's general duration_ms CHECK. Dimensions must be both absent or
  /// both positive. Expiry uses the schema document's ISO-8601 UTC Z format.
  static void validateCommitAssetMetadata({
    required String mimeType,
    int? durationMs,
    int? widthPx,
    int? heightPx,
    String? expiresAt,
  }) {
    final isVideo = mimeType == 'video/mp4' || mimeType == 'video/webm';
    if (isVideo) {
      if (durationMs == null || durationMs < 1 ||
          durationMs > maxVideoDurationMs) {
        throw ArgumentError.value(
          durationMs, durationMsKey, 'Video duration must be 1..55000 ms',
        );
      }
    } else if (durationMs != null && durationMs <= 0) {
      throw ArgumentError.value(
        durationMs, durationMsKey, 'Duration must be positive when supplied',
      );
    }

    if ((widthPx == null) != (heightPx == null) ||
        (widthPx != null && widthPx <= 0) ||
        (heightPx != null && heightPx <= 0)) {
      throw ArgumentError('widthPx and heightPx must be absent together or positive together');
    }

    if (expiresAt != null) {
      final utcIso8601 = RegExp(
        r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d+)?Z$',
      );
      final match = utcIso8601.firstMatch(expiresAt);
      final parsed = DateTime.tryParse(expiresAt);
      final validCalendarDate = match != null && parsed != null &&
          parsed.year == int.parse(match[1]!) &&
          parsed.month == int.parse(match[2]!) &&
          parsed.day == int.parse(match[3]!) &&
          parsed.hour == int.parse(match[4]!) &&
          parsed.minute == int.parse(match[5]!) &&
          parsed.second == int.parse(match[6]!);
      if (!validCalendarDate) {
        throw ArgumentError.value(
          expiresAt, expiresAtKey, 'Expiry must be a valid ISO-8601 UTC timestamp ending in Z',
        );
      }
    }
  }

  /// Stable wire error names. Values deliberately match MediaStorageErrorCode.
  static const Map<MediaStorageErrorCode, String> errorCodes = {
    MediaStorageErrorCode.unsupportedOperation: 'unsupportedOperation',
    MediaStorageErrorCode.permissionDenied: 'permissionDenied',
    MediaStorageErrorCode.insufficientSpace: 'insufficientSpace',
    MediaStorageErrorCode.invalidPath: 'invalidPath',
    MediaStorageErrorCode.invalidMetadata: 'invalidMetadata',
    MediaStorageErrorCode.assetNotFound: 'assetNotFound',
    MediaStorageErrorCode.assetOwnerMismatch: 'assetOwnerMismatch',
    MediaStorageErrorCode.assetFileMissing: 'assetFileMissing',
    MediaStorageErrorCode.assetInErrorState: 'assetInErrorState',
    MediaStorageErrorCode.assetInUse: 'assetInUse',
    MediaStorageErrorCode.integrityCheckFailed: 'integrityCheckFailed',
    MediaStorageErrorCode.sessionNotFound: 'sessionNotFound',
    MediaStorageErrorCode.invalidState: 'invalidState',
    MediaStorageErrorCode.databaseUnavailable: 'databaseUnavailable',
    MediaStorageErrorCode.busy: 'busy',
    MediaStorageErrorCode.platformFailure: 'platformFailure',
    MediaStorageErrorCode.protocolViolation: 'protocolViolation',
    MediaStorageErrorCode.unknown: 'unknown',
  };
}
