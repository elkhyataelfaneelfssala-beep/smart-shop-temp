import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'media_storage_channel_contract.dart';
import 'media_storage_port.dart';
import 'storage_errors.dart';
import 'storage_models.dart';

/// MethodChannel implementation of [MediaStoragePort].
///
/// Phase 6.6C implements owner-scoped asset listing, resolution, and deletion.
/// Other operations remain explicitly unsupported until their channel
/// contracts are implemented in a later phase.
class MethodChannelMediaStorageAdapter implements MediaStoragePort {
  MethodChannelMediaStorageAdapter({MethodChannel? channel})
      : _channel = channel ??
            const MethodChannel(MediaStorageChannelContract.channelName);

  final MethodChannel _channel;

  Map<String, Object?> _assetArguments({
    required String ownerId,
    String? assetId,
  }) {
    return <String, Object?>{
      MediaStorageChannelContract.protocolVersionKey:
          MediaStorageChannelContract.protocolVersion,
      MediaStorageChannelContract.ownerIdKey: ownerId,
      if (assetId != null) MediaStorageChannelContract.assetIdKey: assetId,
    };
  }

  @override
  Future<List<MediaAssetDescriptor>> listAssets(String ownerId) async {
    final response = await _invoke(
      MediaStorageChannelContract.listAssets,
      _assetArguments(ownerId: ownerId),
    );

    if (response is! List) {
      throw _protocolError('listAssets response must be a list.');
    }

    final assets = <MediaAssetDescriptor>[];
    for (final item in response) {
      assets.add(_parseAsset(item, expectedOwnerId: ownerId));
    }
    return List<MediaAssetDescriptor>.unmodifiable(assets);
  }

  @override
  Future<ResolvedMediaAsset> resolveAsset(
    String ownerId,
    String assetId,
  ) async {
    final response = await _invoke(
      MediaStorageChannelContract.resolveAsset,
      _assetArguments(ownerId: ownerId, assetId: assetId),
    );
    final map = _asStringMap(response, 'resolveAsset');

    _requireExactKeys(
      map,
      MediaStorageChannelContract.resolvedAssetResponseKeys,
      'resolveAsset',
    );

    final filePath = _requiredString(
      map,
      MediaStorageChannelContract.filePathKey,
    );
    final assetFields = Map<String, Object?>.of(map)
      ..remove(MediaStorageChannelContract.filePathKey);
    final asset = _parseAsset(assetFields, expectedOwnerId: ownerId);

    return ResolvedMediaAsset(asset: asset, filePath: filePath);
  }

  @override
  Future<MediaAssetDeletionResult> deleteInactiveAsset(
    String ownerId,
    String assetId,
  ) async {
    final response = await _invoke(
      MediaStorageChannelContract.deleteAsset,
      _assetArguments(ownerId: ownerId, assetId: assetId),
    );
    final map = _asStringMap(response, 'deleteAsset');
    const expectedKeys = <String>{
      MediaStorageChannelContract.assetDeletedKey,
      MediaStorageChannelContract.blobDeletedKey,
      MediaStorageChannelContract.blobStillReferencedKey,
      MediaStorageChannelContract.fileDeletedKey,
      MediaStorageChannelContract.filePendingRecoveryKey,
    };
    _requireExactKeys(map, expectedKeys, 'deleteAsset');

    return MediaAssetDeletionResult(
      assetDeleted: _requiredBool(
        map,
        MediaStorageChannelContract.assetDeletedKey,
      ),
      blobDeleted: _requiredBool(
        map,
        MediaStorageChannelContract.blobDeletedKey,
      ),
      blobStillReferenced: _requiredBool(
        map,
        MediaStorageChannelContract.blobStillReferencedKey,
      ),
      fileDeleted: _requiredBool(
        map,
        MediaStorageChannelContract.fileDeletedKey,
      ),
      filePendingRecovery: _requiredBool(
        map,
        MediaStorageChannelContract.filePendingRecoveryKey,
      ),
    );
  }

  Future<Object?> _invoke(
    String method,
    Map<String, Object?> arguments,
  ) async {
    try {
      return await _channel.invokeMethod<Object?>(method, arguments);
    } on PlatformException catch (error) {
      throw _mapPlatformException(error);
    } on MissingPluginException catch (error) {
      throw MediaStorageException(
        code: MediaStorageErrorCode.platformFailure,
        message: 'Media storage platform channel is unavailable.',
        cause: error,
      );
    }
  }

  MediaStorageException _mapPlatformException(PlatformException error) {
    final normalizedCode =
        error.code.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();

    const errorCodeMap = <String, MediaStorageErrorCode>{
      'unsupportedoperation': MediaStorageErrorCode.unsupportedOperation,
      'permissiondenied': MediaStorageErrorCode.permissionDenied,
      'insufficientspace': MediaStorageErrorCode.insufficientSpace,
      'invalidpath': MediaStorageErrorCode.invalidPath,
      'invalidmetadata': MediaStorageErrorCode.invalidMetadata,
      'invalidexpectedmetadata': MediaStorageErrorCode.invalidMetadata,
      'assetnotfound': MediaStorageErrorCode.assetNotFound,
      'assetownermismatch': MediaStorageErrorCode.assetOwnerMismatch,
      'assetfilemissing': MediaStorageErrorCode.assetFileMissing,
      'asseterrorstate': MediaStorageErrorCode.assetInErrorState,
      'assetinerrorstate': MediaStorageErrorCode.assetInErrorState,
      'assetinuse': MediaStorageErrorCode.assetInUse,
      'integritycheckfailed': MediaStorageErrorCode.integrityCheckFailed,
      'sessionnotfound': MediaStorageErrorCode.sessionNotFound,
      'sessionclosed': MediaStorageErrorCode.invalidState,
      'invalidstate': MediaStorageErrorCode.invalidState,
      'databaseunavailable': MediaStorageErrorCode.databaseUnavailable,
      'busy': MediaStorageErrorCode.busy,
      'platformfailure': MediaStorageErrorCode.platformFailure,
      'protocolviolation': MediaStorageErrorCode.protocolViolation,
    };

    return MediaStorageException(
      code: errorCodeMap[normalizedCode] ?? MediaStorageErrorCode.unknown,
      message: error.message ?? 'Media storage platform operation failed.',
      cause: error,
      platformCode: error.code,
    );
  }

  MediaAssetDescriptor _parseAsset(
    Object? value, {
    required String expectedOwnerId,
  }) {
    final map = _asStringMap(value, 'asset');
    _requireExactKeys(
      map,
      MediaStorageChannelContract.assetResponseKeys,
      'asset',
    );

    final ownerId = _requiredString(
      map,
      MediaStorageChannelContract.ownerIdKey,
    );
    if (ownerId != expectedOwnerId) {
      throw _protocolError(
        'Native asset ownerId does not match the requested owner.',
      );
    }

    final mimeType = _requiredString(
      map,
      MediaStorageChannelContract.mimeTypeKey,
    );
    final extension = _requiredString(
      map,
      MediaStorageChannelContract.extensionKey,
    );
    final byteSize = _requiredInt(
      map,
      MediaStorageChannelContract.byteSizeKey,
    );
    final durationMs = _optionalInt(
      map,
      MediaStorageChannelContract.durationMsKey,
    );
    if (durationMs != null && durationMs <= 0) {
      throw _protocolError('durationMs must be positive when supplied.');
    }

    final widthPx = _optionalInt(
      map,
      MediaStorageChannelContract.widthPxKey,
    );
    final heightPx = _optionalInt(
      map,
      MediaStorageChannelContract.heightPxKey,
    );
    final createdAt = _requiredUtcDateTime(
      map,
      MediaStorageChannelContract.createdAtKey,
    );
    final expiresAt = _optionalUtcDateTime(
      map,
      MediaStorageChannelContract.expiresAtKey,
    );
    final verifiedAt = _optionalUtcDateTime(
      map,
      MediaStorageChannelContract.verifiedAtKey,
    );
    final lastAccessedAt = _optionalUtcDateTime(
      map,
      MediaStorageChannelContract.lastAccessedAtKey,
    );
    final state = _parseAssetState(
      _requiredString(map, MediaStorageChannelContract.stateKey),
    );

    try {
      return MediaAssetDescriptor(
        assetId: _requiredString(
          map,
          MediaStorageChannelContract.assetIdKey,
        ),
        ownerId: ownerId,
        sha256: _requiredString(
          map,
          MediaStorageChannelContract.sha256Key,
        ),
        mimeType: mimeType,
        extension: extension,
        byteSize: byteSize,
        relativePath: _requiredString(
          map,
          MediaStorageChannelContract.relativePathKey,
        ),
        state: state,
        createdAt: createdAt,
        expiresAt: expiresAt,
        durationMs: durationMs,
        widthPx: widthPx,
        heightPx: heightPx,
        verifiedAt: verifiedAt,
        lastAccessedAt: lastAccessedAt,
      );
    } on ArgumentError catch (error) {
      throw _protocolError(
        'Native asset metadata violates the Dart model: ${error.message}',
      );
    }
  }

  MediaAssetState _parseAssetState(String value) {
    switch (value) {
      case 'STAGED':
        return MediaAssetState.staged;
      case 'DOWNLOADING':
        return MediaAssetState.downloading;
      case 'VERIFIED':
        return MediaAssetState.verified;
      case 'ACTIVE':
        return MediaAssetState.active;
      case 'EXPIRED':
        return MediaAssetState.expired;
      case 'ERROR':
        return MediaAssetState.error;
      default:
        throw _protocolError('Unknown native asset state: $value.');
    }
  }

  Map<String, Object?> _asStringMap(Object? value, String operation) {
    if (value is! Map) {
      throw _protocolError('$operation response must be a map.');
    }

    final result = <String, Object?>{};
    for (final entry in value.entries) {
      if (entry.key is! String) {
        throw _protocolError('$operation response contains a non-string key.');
      }
      result[entry.key as String] = entry.value;
    }
    return result;
  }

  void _requireExactKeys(
    Map<String, Object?> map,
    Set<String> expectedKeys,
    String operation,
  ) {
    final actualKeys = map.keys.toSet();
    if (actualKeys.length != expectedKeys.length ||
        !actualKeys.containsAll(expectedKeys)) {
      throw _protocolError(
        '$operation response has missing or unexpected fields.',
      );
    }
  }

  String _requiredString(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is! String || value.isEmpty) {
      throw _protocolError('Missing or invalid string field: $key.');
    }
    return value;
  }

  bool _requiredBool(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is! bool) {
      throw _protocolError('Missing or invalid boolean field: $key.');
    }
    return value;
  }

  int _requiredInt(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is! num || !value.isFinite || value != value.toInt()) {
      throw _protocolError('Missing or invalid integer field: $key.');
    }
    return value.toInt();
  }

  int? _optionalInt(Map<String, Object?> map, String key) {
    if (!map.containsKey(key)) {
      throw _protocolError('Missing optional integer field: $key.');
    }
    final value = map[key];
    if (value == null) return null;
    return _requiredInt(map, key);
  }

  DateTime _requiredUtcDateTime(Map<String, Object?> map, String key) {
    if (!map.containsKey(key)) {
      throw _protocolError('Missing timestamp field: $key.');
    }
    final value = map[key];
    if (value is! String) {
      throw _protocolError('Missing or invalid timestamp field: $key.');
    }

    final isoUtc = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d+)?Z$',
    );
    final match = isoUtc.firstMatch(value);
    final parsed = DateTime.tryParse(value);
    final isValidUtcTimestamp = match != null &&
        parsed != null &&
        parsed.isUtc &&
        parsed.year == int.parse(match[1]!) &&
        parsed.month == int.parse(match[2]!) &&
        parsed.day == int.parse(match[3]!) &&
        parsed.hour == int.parse(match[4]!) &&
        parsed.minute == int.parse(match[5]!) &&
        parsed.second == int.parse(match[6]!);

    if (!isValidUtcTimestamp) {
      throw _protocolError('Malformed UTC timestamp field: $key.');
    }
    return parsed;
  }

  DateTime? _optionalUtcDateTime(Map<String, Object?> map, String key) {
    if (!map.containsKey(key)) {
      throw _protocolError('Missing optional timestamp field: $key.');
    }
    if (map[key] == null) return null;
    return _requiredUtcDateTime(map, key);
  }

  MediaStorageException _protocolError(String message) {
    return MediaStorageException(
      code: MediaStorageErrorCode.protocolViolation,
      message: message,
    );
  }

  @override
  Future<MediaStorageInfo> resolveStorageInfo() async {
    final response = await _invoke(
      MediaStorageChannelContract.resolveStorageInfo,
      <String, Object?>{
        MediaStorageChannelContract.protocolVersionKey:
            MediaStorageChannelContract.protocolVersion,
      },
    );
    final map = _asStringMap(response, 'resolveStorageInfo');
    const expectedKeys = <String>{
      'rootAvailable',
      'totalBytes',
      'usedBytes',
      'availableBytes',
    };
    _requireExactKeys(map, expectedKeys, 'resolveStorageInfo');
    final rootAvailable = map['rootAvailable'];
    if (rootAvailable is! bool) {
      throw _protocolError('rootAvailable must be a boolean.');
    }
    try {
      return MediaStorageInfo(
        rootAvailable: rootAvailable,
        totalBytes: _requiredInt(map, 'totalBytes'),
        usedBytes: _requiredInt(map, 'usedBytes'),
        availableBytes: _requiredInt(map, 'availableBytes'),
      );
    } on ArgumentError catch (error) {
      throw _protocolError(
        'Native storage information violates the Dart model: ${error.message}',
      );
    }
  }

  @override
  Future<String> beginWrite(MediaWriteRequest request) async {
    final response = await _invoke(
      MediaStorageChannelContract.beginWrite,
      <String, Object?>{
        MediaStorageChannelContract.protocolVersionKey:
            MediaStorageChannelContract.protocolVersion,
        MediaStorageChannelContract.ownerNamespaceKey: request.ownerId,
        MediaStorageChannelContract.assetIdKey: request.assetId,
        MediaStorageChannelContract.expectedBytesKey: request.expectedBytes,
        MediaStorageChannelContract.expectedSha256Key: request.expectedSha256,
        MediaStorageChannelContract.mimeTypeKey: request.mimeType,
        MediaStorageChannelContract.extensionKey: request.extension,
      },
    );
    final map = _asStringMap(response, 'beginWrite');
    const expectedKeys = <String>{
      'writeHandle',
      'assetId',
      'expectedBytes',
    };
    _requireExactKeys(map, expectedKeys, 'beginWrite');
    final handle = _requiredString(
      map,
      MediaStorageChannelContract.writeHandleKey,
    );
    final assetId = _requiredString(map, MediaStorageChannelContract.assetIdKey);
    final expectedBytes = _requiredInt(
      map,
      MediaStorageChannelContract.expectedBytesKey,
    );
    if (assetId != request.assetId || expectedBytes != request.expectedBytes) {
      throw _protocolError('beginWrite response does not match the request.');
    }
    return handle;
  }

  @override
  Future<void> appendChunk(
    String writeHandle,
    List<int> bytes, {
    required int offset,
  }) async {
    final response = await _invoke(
      MediaStorageChannelContract.appendChunk,
      <String, Object?>{
        MediaStorageChannelContract.protocolVersionKey:
            MediaStorageChannelContract.protocolVersion,
        MediaStorageChannelContract.writeHandleKey: writeHandle,
        MediaStorageChannelContract.offsetKey: offset,
        MediaStorageChannelContract.bytesKey: Uint8List.fromList(bytes),
      },
    );
    if (response != null) {
      throw _protocolError('appendChunk response must be null.');
    }
  }

  @override
  Future<VerifiedMediaWrite> verifyWrite(String writeHandle) async {
    final response = await _invoke(
      MediaStorageChannelContract.verifyWrite,
      <String, Object?>{
        MediaStorageChannelContract.protocolVersionKey:
            MediaStorageChannelContract.protocolVersion,
        MediaStorageChannelContract.writeHandleKey: writeHandle,
      },
    );
    final map = _asStringMap(response, 'verifyWrite');
    const expectedKeys = <String>{
      MediaStorageChannelContract.sha256Key,
      MediaStorageChannelContract.byteSizeKey,
      MediaStorageChannelContract.mimeTypeKey,
      MediaStorageChannelContract.durationMsKey,
    };
    _requireExactKeys(map, expectedKeys, 'verifyWrite');

    final sha256 = _requiredString(map, MediaStorageChannelContract.sha256Key);
    final byteSize = _requiredInt(map, MediaStorageChannelContract.byteSizeKey);
    final mimeType = _requiredString(map, MediaStorageChannelContract.mimeTypeKey);
    final isVideo = mimeType == 'video/mp4' || mimeType == 'video/webm';
    final durationValue = map[MediaStorageChannelContract.durationMsKey];
    int? durationMs;
    if (isVideo) {
      if (durationValue is! int ||
          durationValue <= 0 ||
          durationValue > MediaStorageChannelContract.maxVideoDurationMs) {
        throw _protocolError(
          'verifyWrite durationMs must be a positive bounded integer for video.',
        );
      }
      durationMs = durationValue;
    } else if (durationValue != null) {
      throw _protocolError(
        'verifyWrite durationMs must be null for non-video media.',
      );
    }
    if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sha256) ||
        byteSize <= 0 ||
        byteSize > MediaAssetDescriptor.maxMediaBytes ||
        !MediaAssetDescriptor.isSupportedMimeType(mimeType)) {
      throw _protocolError('verifyWrite returned invalid verified metadata.');
    }
    return VerifiedMediaWrite(
      sha256: sha256,
      byteSize: byteSize,
      mimeType: mimeType,
      durationMs: durationMs,
    );
  }

  @override
  Future<void> commitAsset(
    String writeHandle,
    MediaAssetDescriptor asset,
  ) async {
    final expiresAt = asset.expiresAt?.toUtc().toIso8601String();
    MediaStorageChannelContract.validateCommitAssetMetadata(
      mimeType: asset.mimeType,
      durationMs: asset.durationMs,
      widthPx: asset.widthPx,
      heightPx: asset.heightPx,
      expiresAt: expiresAt,
    );

    final description = <String, Object?>{
      MediaStorageChannelContract.assetIdKey: asset.assetId,
      MediaStorageChannelContract.ownerIdKey: asset.ownerId,
      MediaStorageChannelContract.sha256Key: asset.sha256,
      MediaStorageChannelContract.mimeTypeKey: asset.mimeType,
      MediaStorageChannelContract.extensionKey: asset.extension,
      MediaStorageChannelContract.byteSizeKey: asset.byteSize,
      if (asset.durationMs != null)
        MediaStorageChannelContract.durationMsKey: asset.durationMs,
      if (asset.widthPx != null)
        MediaStorageChannelContract.widthPxKey: asset.widthPx,
      if (asset.heightPx != null)
        MediaStorageChannelContract.heightPxKey: asset.heightPx,
      if (expiresAt != null)
        MediaStorageChannelContract.expiresAtKey: expiresAt,
    };
    if (!MediaStorageChannelContract.assetDescriptionKeys
        .containsAll(description.keys)) {
      throw _protocolError('commitAsset request contains unsupported fields.');
    }

    final response = await _invoke(
      MediaStorageChannelContract.commitAsset,
      <String, Object?>{
        MediaStorageChannelContract.protocolVersionKey:
            MediaStorageChannelContract.protocolVersion,
        MediaStorageChannelContract.writeHandleKey: writeHandle,
        MediaStorageChannelContract.assetKey: description,
      },
    );
    final map = _asStringMap(response, 'commitAsset');
    const expectedKeys = <String>{
      'assetId',
      'ownerId',
      'sha256',
      'byteSize',
      'mimeType',
      'extension',
      'relativePath',
      'state',
      'reusedExisting',
      'sqliteRegistered',
      'createdAt',
      'verifiedAt',
    };
    _requireExactKeys(map, expectedKeys, 'commitAsset');

    if (_requiredString(map, 'assetId') != asset.assetId ||
        _requiredString(map, 'ownerId') != asset.ownerId ||
        _requiredString(map, 'sha256').toLowerCase() != asset.sha256.toLowerCase() ||
        _requiredInt(map, 'byteSize') != asset.byteSize ||
        _requiredString(map, 'mimeType') != asset.mimeType ||
        _requiredString(map, 'extension') != asset.extension.replaceFirst('.', '') ||
        _requiredString(map, 'state') != 'VERIFIED' ||
        !_requiredBool(map, 'sqliteRegistered')) {
      throw _protocolError('commitAsset response does not match the descriptor.');
    }
    _requiredString(map, 'relativePath');
    _requiredBool(map, 'reusedExisting');
    _requiredUtcDateTime(map, 'createdAt');
    _requiredUtcDateTime(map, 'verifiedAt');
  }

  @override
  Future<MediaReadHandle> openAsset(String ownerId, String assetId) async {
    final response = await _invoke(
      MediaStorageChannelContract.openAsset,
      _assetArguments(ownerId: ownerId, assetId: assetId),
    );
    final map = _asStringMap(response, 'openAsset');
    _requireExactKeys(
      map,
      MediaStorageChannelContract.openAssetResponseKeys,
      'openAsset',
    );

    final handle = _requiredString(
      map,
      MediaStorageChannelContract.readHandleKey,
    );
    final byteSizeValue = map[MediaStorageChannelContract.byteSizeKey];
    if (byteSizeValue is! int ||
        byteSizeValue <= 0 ||
        byteSizeValue > MediaAssetDescriptor.maxMediaBytes) {
      throw _protocolError('openAsset byteSize must be a valid positive integer.');
    }
    final mimeType = _requiredString(
      map,
      MediaStorageChannelContract.mimeTypeKey,
    );
    if (!MediaAssetDescriptor.isSupportedMimeType(mimeType)) {
      throw _protocolError('openAsset returned an unsupported MIME type.');
    }
    return MediaReadHandle(
      handle: handle,
      byteSize: byteSizeValue,
      mimeType: mimeType,
    );
  }

  @override
  Future<void> closeAsset(String readHandle) async {
    final response = await _invoke(
      MediaStorageChannelContract.closeAsset,
      <String, Object?>{
        MediaStorageChannelContract.protocolVersionKey:
            MediaStorageChannelContract.protocolVersion,
        MediaStorageChannelContract.readHandleKey: readHandle,
      },
    );
    if (response != null) {
      throw _protocolError('closeAsset response must be null.');
    }
  }

  @override
  Future<MediaAssetDescriptor?> getAssetInfo(String assetId) =>
      _notImplemented('getAssetInfo');

  @override
  Future<MediaRecoveryRunReport> runRecovery({
    required int minimumOrphanBlobAgeMillis,
  }) async {
    if (minimumOrphanBlobAgeMillis < 0) {
      throw ArgumentError.value(
        minimumOrphanBlobAgeMillis,
        'minimumOrphanBlobAgeMillis',
        'Recovery age cannot be negative.',
      );
    }

    final response = await _invoke(
      MediaStorageChannelContract.runRecovery,
      <String, Object?>{
        MediaStorageChannelContract.protocolVersionKey:
            MediaStorageChannelContract.protocolVersion,
        MediaStorageChannelContract.minimumOrphanBlobAgeMillisKey:
            minimumOrphanBlobAgeMillis,
      },
    );
    return _parseRecoveryRunReport(response);
  }

  MediaRecoveryRunReport _parseRecoveryRunReport(Object? value) {
    final map = _asStringMap(value, 'runRecovery');
    _requireExactKeys(map, <String>{
      MediaStorageChannelContract.allStepsSucceededKey,
      MediaStorageChannelContract.writeSessionCleanupKey,
      MediaStorageChannelContract.orphanBlobCleanupKey,
      MediaStorageChannelContract.missingAssetMarkingKey,
      MediaStorageChannelContract.finalAuditKey,
    }, 'runRecovery');

    try {
      return MediaRecoveryRunReport(
        allStepsSucceeded: _requiredBool(
          map,
          MediaStorageChannelContract.allStepsSucceededKey,
        ),
        writeSessionCleanup: _parseRecoveryStep<MediaRecoverySessionCleanupReport>(
          map[MediaStorageChannelContract.writeSessionCleanupKey],
          'writeSessionCleanup',
          _parseSessionCleanupReport,
        ),
        orphanBlobCleanup: _parseRecoveryStep<MediaRecoveryOrphanBlobCleanupReport>(
          map[MediaStorageChannelContract.orphanBlobCleanupKey],
          'orphanBlobCleanup',
          _parseOrphanBlobCleanupReport,
        ),
        missingAssetMarking:
            _parseRecoveryStep<MediaRecoveryMissingAssetMarkingReport>(
          map[MediaStorageChannelContract.missingAssetMarkingKey],
          'missingAssetMarking',
          _parseMissingAssetMarkingReport,
        ),
        finalAudit: _parseRecoveryStep<MediaRecoveryAuditReport>(
          map[MediaStorageChannelContract.finalAuditKey],
          'finalAudit',
          _parseAuditReport,
        ),
      );
    } on ArgumentError catch (error) {
      throw _protocolError(
        'Recovery response violates the Dart report model: ${error.message}',
      );
    }
  }

  MediaRecoveryStepReport<T> _parseRecoveryStep<T>(
    Object? value,
    String operation,
    T Function(Object?) parseReport,
  ) {
    final map = _asStringMap(value, operation);
    _requireExactKeys(map, <String>{
      MediaStorageChannelContract.succeededKey,
      MediaStorageChannelContract.failureKey,
      MediaStorageChannelContract.reportKey,
    }, operation);

    final succeeded = _requiredBool(
      map,
      MediaStorageChannelContract.succeededKey,
    );
    final failureValue = map[MediaStorageChannelContract.failureKey];
    final reportValue = map[MediaStorageChannelContract.reportKey];

    if (succeeded) {
      if (failureValue != null || reportValue == null) {
        throw _protocolError(
          '$operation success must include a report and no failure.',
        );
      }
      return MediaRecoveryStepReport<T>(
        succeeded: true,
        report: parseReport(reportValue),
      );
    }

    if (failureValue is! String || failureValue.isEmpty || reportValue != null) {
      throw _protocolError(
        '$operation failure must include a failure string and no report.',
      );
    }
    if (failureValue != 'stepFailed') {
      throw _protocolError(
        '$operation returned an unsupported failure value.',
      );
    }
    return MediaRecoveryStepReport<T>(
      succeeded: false,
      failure: failureValue,
    );
  }

  MediaRecoverySessionCleanupReport _parseSessionCleanupReport(Object? value) {
    final map = _asStringMap(value, 'writeSessionCleanup.report');
    _requireExactKeys(map, <String>{
      MediaStorageChannelContract.incompleteStagingFilesDeletedKey,
      MediaStorageChannelContract.incompleteSessionRowsDeletedKey,
      MediaStorageChannelContract.committedStagingFilesDeletedKey,
      MediaStorageChannelContract.incompleteSessionRowsRetainedKey,
      MediaStorageChannelContract.failedCountKey,
      MediaStorageChannelContract.isCleanKey,
    }, 'writeSessionCleanup.report');
    return MediaRecoverySessionCleanupReport(
      incompleteStagingFilesDeleted: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.incompleteStagingFilesDeletedKey),
      incompleteSessionRowsDeleted: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.incompleteSessionRowsDeletedKey),
      committedStagingFilesDeleted: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.committedStagingFilesDeletedKey),
      incompleteSessionRowsRetained: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.incompleteSessionRowsRetainedKey),
      failedCount: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.failedCountKey),
      isClean: _requiredBool(map, MediaStorageChannelContract.isCleanKey),
    );
  }

  MediaRecoveryOrphanBlobCleanupReport _parseOrphanBlobCleanupReport(
    Object? value,
  ) {
    final map = _asStringMap(value, 'orphanBlobCleanup.report');
    _requireExactKeys(map, <String>{
      MediaStorageChannelContract.deletedCountKey,
      MediaStorageChannelContract.retainedForAgeCountKey,
      MediaStorageChannelContract.registeredPreservedKey,
      MediaStorageChannelContract.failedCountKey,
    }, 'orphanBlobCleanup.report');
    return MediaRecoveryOrphanBlobCleanupReport(
      deletedCount: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.deletedCountKey),
      retainedForAgeCount: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.retainedForAgeCountKey),
      registeredPreserved: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.registeredPreservedKey),
      failedCount: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.failedCountKey),
    );
  }

  MediaRecoveryMissingAssetMarkingReport _parseMissingAssetMarkingReport(
    Object? value,
  ) {
    final map = _asStringMap(value, 'missingAssetMarking.report');
    _requireExactKeys(map, <String>{
      MediaStorageChannelContract.newlyMarkedCountKey,
      MediaStorageChannelContract.alreadyMarkedCountKey,
      MediaStorageChannelContract.totalMissingCountKey,
    }, 'missingAssetMarking.report');
    return MediaRecoveryMissingAssetMarkingReport(
      newlyMarkedCount: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.newlyMarkedCountKey),
      alreadyMarkedCount: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.alreadyMarkedCountKey),
      totalMissingCount: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.totalMissingCountKey),
    );
  }

  MediaRecoveryAuditReport _parseAuditReport(Object? value) {
    final map = _asStringMap(value, 'finalAudit.report');
    _requireExactKeys(map, <String>{
      MediaStorageChannelContract.incompleteWritesWithStagingKey,
      MediaStorageChannelContract.publishedBlobsNotRegisteredKey,
      MediaStorageChannelContract.registeredAssetsWithMissingFileKey,
      MediaStorageChannelContract.committedSessionsWithStagingKey,
      MediaStorageChannelContract.isCleanKey,
    }, 'finalAudit.report');
    return MediaRecoveryAuditReport(
      incompleteWritesWithStaging: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.incompleteWritesWithStagingKey),
      publishedBlobsNotRegistered: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.publishedBlobsNotRegisteredKey),
      registeredAssetsWithMissingFile: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.registeredAssetsWithMissingFileKey),
      committedSessionsWithStaging: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.committedSessionsWithStagingKey),
      isClean: _requiredBool(map, MediaStorageChannelContract.isCleanKey),
    );
  }

  int _requiredNonNegativeInt(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is! int) {
      throw _protocolError('Recovery counter must be an integer: $key.');
    }
    if (value < 0) {
      throw _protocolError('Recovery counter cannot be negative: $key.');
    }
    return value;
  }

  @override
  Future<void> removeStaging(String writeHandle) async {
    final response = await _invoke(
      MediaStorageChannelContract.removeStaging,
      <String, Object?>{
        MediaStorageChannelContract.protocolVersionKey:
            MediaStorageChannelContract.protocolVersion,
        MediaStorageChannelContract.writeHandleKey: writeHandle,
      },
    );
    if (response != null) {
      throw _protocolError('removeStaging response must be null.');
    }
  }

  Future<T> _notImplemented<T>(String operation) {
    throw UnsupportedError(
      'MethodChannelMediaStorageAdapter.$operation is not implemented yet.',
    );
  }
}
).hasMatch(sha256) ||
        byteSize <= 0 ||
        byteSize > MediaAssetDescriptor.maxMediaBytes ||
        !MediaAssetDescriptor.isSupportedMimeType(mimeType)) {
      throw _protocolError('verifyWrite returned invalid verified metadata.');
    }
    return VerifiedMediaWrite(
      sha256: sha256,
      byteSize: byteSize,
      mimeType: mimeType,
      durationMs: durationMs,
    );
  }

  @override
  Future<void> commitAsset(
    String writeHandle,
    MediaAssetDescriptor asset,
  ) async {
    final expiresAt = asset.expiresAt?.toUtc().toIso8601String();
    MediaStorageChannelContract.validateCommitAssetMetadata(
      mimeType: asset.mimeType,
      durationMs: asset.durationMs,
      widthPx: asset.widthPx,
      heightPx: asset.heightPx,
      expiresAt: expiresAt,
    );

    final description = <String, Object?>{
      MediaStorageChannelContract.assetIdKey: asset.assetId,
      MediaStorageChannelContract.ownerIdKey: asset.ownerId,
      MediaStorageChannelContract.sha256Key: asset.sha256,
      MediaStorageChannelContract.mimeTypeKey: asset.mimeType,
      MediaStorageChannelContract.extensionKey: asset.extension,
      MediaStorageChannelContract.byteSizeKey: asset.byteSize,
      if (asset.durationMs != null)
        MediaStorageChannelContract.durationMsKey: asset.durationMs,
      if (asset.widthPx != null)
        MediaStorageChannelContract.widthPxKey: asset.widthPx,
      if (asset.heightPx != null)
        MediaStorageChannelContract.heightPxKey: asset.heightPx,
      if (expiresAt != null)
        MediaStorageChannelContract.expiresAtKey: expiresAt,
    };
    if (!MediaStorageChannelContract.assetDescriptionKeys
        .containsAll(description.keys)) {
      throw _protocolError('commitAsset request contains unsupported fields.');
    }

    final response = await _invoke(
      MediaStorageChannelContract.commitAsset,
      <String, Object?>{
        MediaStorageChannelContract.protocolVersionKey:
            MediaStorageChannelContract.protocolVersion,
        MediaStorageChannelContract.writeHandleKey: writeHandle,
        MediaStorageChannelContract.assetKey: description,
      },
    );
    final map = _asStringMap(response, 'commitAsset');
    const expectedKeys = <String>{
      'assetId',
      'ownerId',
      'sha256',
      'byteSize',
      'mimeType',
      'extension',
      'relativePath',
      'state',
      'reusedExisting',
      'sqliteRegistered',
      'createdAt',
      'verifiedAt',
    };
    _requireExactKeys(map, expectedKeys, 'commitAsset');

    if (_requiredString(map, 'assetId') != asset.assetId ||
        _requiredString(map, 'ownerId') != asset.ownerId ||
        _requiredString(map, 'sha256').toLowerCase() != asset.sha256.toLowerCase() ||
        _requiredInt(map, 'byteSize') != asset.byteSize ||
        _requiredString(map, 'mimeType') != asset.mimeType ||
        _requiredString(map, 'extension') != asset.extension.replaceFirst('.', '') ||
        _requiredString(map, 'state') != 'VERIFIED' ||
        !_requiredBool(map, 'sqliteRegistered')) {
      throw _protocolError('commitAsset response does not match the descriptor.');
    }
    _requiredString(map, 'relativePath');
    _requiredBool(map, 'reusedExisting');
    _requiredUtcDateTime(map, 'createdAt');
    _requiredUtcDateTime(map, 'verifiedAt');
  }

  @override
  Future<MediaReadHandle> openAsset(String ownerId, String assetId) async {
    final response = await _invoke(
      MediaStorageChannelContract.openAsset,
      _assetArguments(ownerId: ownerId, assetId: assetId),
    );
    final map = _asStringMap(response, 'openAsset');
    _requireExactKeys(
      map,
      MediaStorageChannelContract.openAssetResponseKeys,
      'openAsset',
    );

    final handle = _requiredString(
      map,
      MediaStorageChannelContract.readHandleKey,
    );
    final byteSizeValue = map[MediaStorageChannelContract.byteSizeKey];
    if (byteSizeValue is! int ||
        byteSizeValue <= 0 ||
        byteSizeValue > MediaAssetDescriptor.maxMediaBytes) {
      throw _protocolError('openAsset byteSize must be a valid positive integer.');
    }
    final mimeType = _requiredString(
      map,
      MediaStorageChannelContract.mimeTypeKey,
    );
    if (!MediaAssetDescriptor.isSupportedMimeType(mimeType)) {
      throw _protocolError('openAsset returned an unsupported MIME type.');
    }
    return MediaReadHandle(
      handle: handle,
      byteSize: byteSizeValue,
      mimeType: mimeType,
    );
  }

  @override
  Future<void> closeAsset(String readHandle) async {
    final response = await _invoke(
      MediaStorageChannelContract.closeAsset,
      <String, Object?>{
        MediaStorageChannelContract.protocolVersionKey:
            MediaStorageChannelContract.protocolVersion,
        MediaStorageChannelContract.readHandleKey: readHandle,
      },
    );
    if (response != null) {
      throw _protocolError('closeAsset response must be null.');
    }
  }

  @override
  Future<MediaAssetDescriptor?> getAssetInfo(String assetId) =>
      _notImplemented('getAssetInfo');

  @override
  Future<MediaRecoveryRunReport> runRecovery({
    required int minimumOrphanBlobAgeMillis,
  }) async {
    if (minimumOrphanBlobAgeMillis < 0) {
      throw ArgumentError.value(
        minimumOrphanBlobAgeMillis,
        'minimumOrphanBlobAgeMillis',
        'Recovery age cannot be negative.',
      );
    }

    final response = await _invoke(
      MediaStorageChannelContract.runRecovery,
      <String, Object?>{
        MediaStorageChannelContract.protocolVersionKey:
            MediaStorageChannelContract.protocolVersion,
        MediaStorageChannelContract.minimumOrphanBlobAgeMillisKey:
            minimumOrphanBlobAgeMillis,
      },
    );
    return _parseRecoveryRunReport(response);
  }

  MediaRecoveryRunReport _parseRecoveryRunReport(Object? value) {
    final map = _asStringMap(value, 'runRecovery');
    _requireExactKeys(map, <String>{
      MediaStorageChannelContract.allStepsSucceededKey,
      MediaStorageChannelContract.writeSessionCleanupKey,
      MediaStorageChannelContract.orphanBlobCleanupKey,
      MediaStorageChannelContract.missingAssetMarkingKey,
      MediaStorageChannelContract.finalAuditKey,
    }, 'runRecovery');

    try {
      return MediaRecoveryRunReport(
        allStepsSucceeded: _requiredBool(
          map,
          MediaStorageChannelContract.allStepsSucceededKey,
        ),
        writeSessionCleanup: _parseRecoveryStep<MediaRecoverySessionCleanupReport>(
          map[MediaStorageChannelContract.writeSessionCleanupKey],
          'writeSessionCleanup',
          _parseSessionCleanupReport,
        ),
        orphanBlobCleanup: _parseRecoveryStep<MediaRecoveryOrphanBlobCleanupReport>(
          map[MediaStorageChannelContract.orphanBlobCleanupKey],
          'orphanBlobCleanup',
          _parseOrphanBlobCleanupReport,
        ),
        missingAssetMarking:
            _parseRecoveryStep<MediaRecoveryMissingAssetMarkingReport>(
          map[MediaStorageChannelContract.missingAssetMarkingKey],
          'missingAssetMarking',
          _parseMissingAssetMarkingReport,
        ),
        finalAudit: _parseRecoveryStep<MediaRecoveryAuditReport>(
          map[MediaStorageChannelContract.finalAuditKey],
          'finalAudit',
          _parseAuditReport,
        ),
      );
    } on ArgumentError catch (error) {
      throw _protocolError(
        'Recovery response violates the Dart report model: ${error.message}',
      );
    }
  }

  MediaRecoveryStepReport<T> _parseRecoveryStep<T>(
    Object? value,
    String operation,
    T Function(Object?) parseReport,
  ) {
    final map = _asStringMap(value, operation);
    _requireExactKeys(map, <String>{
      MediaStorageChannelContract.succeededKey,
      MediaStorageChannelContract.failureKey,
      MediaStorageChannelContract.reportKey,
    }, operation);

    final succeeded = _requiredBool(
      map,
      MediaStorageChannelContract.succeededKey,
    );
    final failureValue = map[MediaStorageChannelContract.failureKey];
    final reportValue = map[MediaStorageChannelContract.reportKey];

    if (succeeded) {
      if (failureValue != null || reportValue == null) {
        throw _protocolError(
          '$operation success must include a report and no failure.',
        );
      }
      return MediaRecoveryStepReport<T>(
        succeeded: true,
        report: parseReport(reportValue),
      );
    }

    if (failureValue is! String || failureValue.isEmpty || reportValue != null) {
      throw _protocolError(
        '$operation failure must include a failure string and no report.',
      );
    }
    if (failureValue != 'stepFailed') {
      throw _protocolError(
        '$operation returned an unsupported failure value.',
      );
    }
    return MediaRecoveryStepReport<T>(
      succeeded: false,
      failure: failureValue,
    );
  }

  MediaRecoverySessionCleanupReport _parseSessionCleanupReport(Object? value) {
    final map = _asStringMap(value, 'writeSessionCleanup.report');
    _requireExactKeys(map, <String>{
      MediaStorageChannelContract.incompleteStagingFilesDeletedKey,
      MediaStorageChannelContract.incompleteSessionRowsDeletedKey,
      MediaStorageChannelContract.committedStagingFilesDeletedKey,
      MediaStorageChannelContract.incompleteSessionRowsRetainedKey,
      MediaStorageChannelContract.failedCountKey,
      MediaStorageChannelContract.isCleanKey,
    }, 'writeSessionCleanup.report');
    return MediaRecoverySessionCleanupReport(
      incompleteStagingFilesDeleted: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.incompleteStagingFilesDeletedKey),
      incompleteSessionRowsDeleted: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.incompleteSessionRowsDeletedKey),
      committedStagingFilesDeleted: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.committedStagingFilesDeletedKey),
      incompleteSessionRowsRetained: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.incompleteSessionRowsRetainedKey),
      failedCount: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.failedCountKey),
      isClean: _requiredBool(map, MediaStorageChannelContract.isCleanKey),
    );
  }

  MediaRecoveryOrphanBlobCleanupReport _parseOrphanBlobCleanupReport(
    Object? value,
  ) {
    final map = _asStringMap(value, 'orphanBlobCleanup.report');
    _requireExactKeys(map, <String>{
      MediaStorageChannelContract.deletedCountKey,
      MediaStorageChannelContract.retainedForAgeCountKey,
      MediaStorageChannelContract.registeredPreservedKey,
      MediaStorageChannelContract.failedCountKey,
    }, 'orphanBlobCleanup.report');
    return MediaRecoveryOrphanBlobCleanupReport(
      deletedCount: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.deletedCountKey),
      retainedForAgeCount: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.retainedForAgeCountKey),
      registeredPreserved: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.registeredPreservedKey),
      failedCount: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.failedCountKey),
    );
  }

  MediaRecoveryMissingAssetMarkingReport _parseMissingAssetMarkingReport(
    Object? value,
  ) {
    final map = _asStringMap(value, 'missingAssetMarking.report');
    _requireExactKeys(map, <String>{
      MediaStorageChannelContract.newlyMarkedCountKey,
      MediaStorageChannelContract.alreadyMarkedCountKey,
      MediaStorageChannelContract.totalMissingCountKey,
    }, 'missingAssetMarking.report');
    return MediaRecoveryMissingAssetMarkingReport(
      newlyMarkedCount: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.newlyMarkedCountKey),
      alreadyMarkedCount: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.alreadyMarkedCountKey),
      totalMissingCount: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.totalMissingCountKey),
    );
  }

  MediaRecoveryAuditReport _parseAuditReport(Object? value) {
    final map = _asStringMap(value, 'finalAudit.report');
    _requireExactKeys(map, <String>{
      MediaStorageChannelContract.incompleteWritesWithStagingKey,
      MediaStorageChannelContract.publishedBlobsNotRegisteredKey,
      MediaStorageChannelContract.registeredAssetsWithMissingFileKey,
      MediaStorageChannelContract.committedSessionsWithStagingKey,
      MediaStorageChannelContract.isCleanKey,
    }, 'finalAudit.report');
    return MediaRecoveryAuditReport(
      incompleteWritesWithStaging: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.incompleteWritesWithStagingKey),
      publishedBlobsNotRegistered: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.publishedBlobsNotRegisteredKey),
      registeredAssetsWithMissingFile: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.registeredAssetsWithMissingFileKey),
      committedSessionsWithStaging: _requiredNonNegativeInt(
        map, MediaStorageChannelContract.committedSessionsWithStagingKey),
      isClean: _requiredBool(map, MediaStorageChannelContract.isCleanKey),
    );
  }

  int _requiredNonNegativeInt(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is! int) {
      throw _protocolError('Recovery counter must be an integer: $key.');
    }
    if (value < 0) {
      throw _protocolError('Recovery counter cannot be negative: $key.');
    }
    return value;
  }

  @override
  Future<void> removeStaging(String writeHandle) async {
    final response = await _invoke(
      MediaStorageChannelContract.removeStaging,
      <String, Object?>{
        MediaStorageChannelContract.protocolVersionKey:
            MediaStorageChannelContract.protocolVersion,
        MediaStorageChannelContract.writeHandleKey: writeHandle,
      },
    );
    if (response != null) {
      throw _protocolError('removeStaging response must be null.');
    }
  }

  Future<T> _notImplemented<T>(String operation) {
    throw UnsupportedError(
      'MethodChannelMediaStorageAdapter.$operation is not implemented yet.',
    );
  }
}
