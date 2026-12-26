/// Stable error categories exposed by the platform storage adapters.
enum MediaStorageErrorCode {
  unsupportedOperation,
  permissionDenied,
  insufficientSpace,
  invalidPath,
  invalidMetadata,
  assetNotFound,
  assetOwnerMismatch,
  assetFileMissing,
  assetInErrorState,
  assetInUse,
  integrityCheckFailed,
  sessionNotFound,
  invalidState,
  databaseUnavailable,
  busy,
  platformFailure,
  protocolViolation,
  unknown,
}

/// A platform-neutral storage failure.
///
/// [message] should be safe for logs and UI: callers must not include secrets,
/// access tokens, or absolute private filesystem paths.
class MediaStorageException implements Exception {
  const MediaStorageException({
    required this.code,
    required this.message,
    this.isRetryable = false,
    this.cause,
    this.platformCode,
  });

  final MediaStorageErrorCode code;
  final String message;
  final bool isRetryable;
  final Object? cause;
  final String? platformCode;

  @override
  String toString() =>
      'MediaStorageException(${code.name}, retryable: $isRetryable): $message';
}
