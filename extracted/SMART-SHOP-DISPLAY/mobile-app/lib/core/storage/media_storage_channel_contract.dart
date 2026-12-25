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

  static const String resolveStorageInfo = 'resolveStorageInfo';
  static const String beginWrite = 'beginWrite';
  static const String appendChunk = 'appendChunk';
  static const String verifyWrite = 'verifyWrite';
  static const String commitAsset = 'commitAsset';
  static const String removeStaging = 'removeStaging';

  static const String protocolVersionKey = 'protocolVersion';
  static const String ownerNamespaceKey = 'ownerNamespace';
  static const String assetIdKey = 'assetId';
  static const String expectedBytesKey = 'expectedBytes';
  static const String expectedSha256Key = 'expectedSha256';
  static const String mimeTypeKey = 'mimeType';
  static const String extensionKey = 'extension';
  static const String writeHandleKey = 'writeHandle';
  static const String offsetKey = 'offset';
  static const String bytesKey = 'bytes';
  static const String assetKey = 'asset';

  /// Exact argument keys accepted by each method. protocolVersion is mandatory.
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
  };

  /// Stable wire error names. Values deliberately match MediaStorageErrorCode.
  static const Map<MediaStorageErrorCode, String> errorCodes = {
    MediaStorageErrorCode.unsupportedOperation: 'unsupportedOperation',
    MediaStorageErrorCode.permissionDenied: 'permissionDenied',
    MediaStorageErrorCode.insufficientSpace: 'insufficientSpace',
    MediaStorageErrorCode.invalidPath: 'invalidPath',
    MediaStorageErrorCode.invalidMetadata: 'invalidMetadata',
    MediaStorageErrorCode.assetNotFound: 'assetNotFound',
    MediaStorageErrorCode.assetInUse: 'assetInUse',
    MediaStorageErrorCode.integrityCheckFailed: 'integrityCheckFailed',
    MediaStorageErrorCode.sessionNotFound: 'sessionNotFound',
    MediaStorageErrorCode.invalidState: 'invalidState',
    MediaStorageErrorCode.databaseUnavailable: 'databaseUnavailable',
    MediaStorageErrorCode.busy: 'busy',
    MediaStorageErrorCode.platformFailure: 'platformFailure',
    MediaStorageErrorCode.unknown: 'unknown',
  };
}
