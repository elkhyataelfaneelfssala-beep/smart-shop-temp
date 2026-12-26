import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'media_storage_channel_contract.dart';
import 'media_storage_port.dart';
import 'storage_errors.dart';
import 'storage_models.dart';

/// MethodChannel-backed implementation of the media storage port.
///
/// Asset listing, resolution, and deletion are implemented here. Other port
/// methods remain explicitly unsupported until their native contracts land.
class MethodChannelMediaStorageAdapter implements MediaStoragePort {
  MethodChannelMediaStorageAdapter({MethodChannel? channel})
      : _channel = channel ??
            const MethodChannel(MediaStorageChannelContract.channelName);

  final MethodChannel _channel;

  Map<String, Object?> _arguments({
    required String ownerId,
    String? assetId,
  }) =>
      <String, Object?>{
        MediaStorageChannelContract.protocolVersionKey:
            MediaStorageChannelContract.protocolVersion,
        MediaStorageChannelContract.ownerIdKey: ownerId,
        if (assetId != null) MediaStorageChannelContract.assetIdKey: assetId,
      };

  @override
  Future<List<MediaAssetDescriptor>> listAssets(String ownerId) async {
    final raw = await _invoke(
      MediaStorageChannelContract.listAssets,
      _arguments(ownerId: ownerId),
    );
    if (raw is! List) {
      throw _protocolError('listAssets must return a list.');
    }
    return List<MediaAssetDescriptor>.unmodifiable(
      raw.map((value) => _parseAsset(value, expectedOwnerId: ownerId)),
    );
  }

  @override
  Future<ResolvedMediaAsset> resolveAsset(
    String ownerId,
    String assetId,
  ) async {
    final raw = await _invoke(
      MediaStorageChannelContract.resolveAsset,
      _arguments(ownerId: ownerId, assetId: assetId),
    );
    final map = _stringMap(raw, 'resolveAsset');
    _requireExactKeys(
      map,
      MediaStorageChannelContract.resolvedAssetResponseKeys,
      'resolveAsset',
    );
    final asset = _parseAsset(map, expectedOwnerId: ownerId);
    final filePath = _requiredString(
      map,
      MediaStorageChannelContract.filePathKey,
    );
    return ResolvedMediaAsset(asset: asset, filePath: filePath);
  }

  @override
  Future<MediaAssetDeletionResult> deleteInactiveAsset(
    String ownerId,
    String assetId,
  ) async {
    final raw = await _invoke(
      MediaStorageChannelContract.deleteAsset,
      _arguments(ownerId: ownerId, assetId: assetId),
    );
    final map = _stringMap(raw, 'deleteAsset');
    _requireExactKeys(
      map,
      {
        MediaStorageChannelContract.assetDeletedKey,
        MediaStorageChannelContract.blobDeletedKey,
        MediaStorageChannelContract.blobStillReferencedKey,
        MediaStorageChannelContract.fileDeletedKey,
        MediaStorageChannelContract.filePendingRecoveryKey,
      },
      'deleteAsset',
    );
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
      throw _fromPlatformException(error);
    } on MissingPluginException catch (error) {
      throw MediaStorageException(
        code: MediaStorageErrorCode.platformFailure,
        message: 'Media storage platform channel is unavailable.',
        cause: error,
      );
    }
  }

  MediaStorageException _fromPlatformException(PlatformException error) {
    final normalized =
        error.code.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toLowerCase();
    const codes = <String, MediaStorageErrorCode>{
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
    };
    return MediaStorageException(
      code: codes[normalized] ?? MediaStorageErrorCode.unknown,
      message: error.message ?? 'Media storage platform operation failed.',
      cause: error,
      platformCode: error.code,
    );
  }

  MediaAssetDescriptor _parseAsset(
    Object? value, {
    required String expectedOwnerId,
  }) {
    final map = _stringMap(value, 'asset');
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
      throw _protocolError('Asset ownerId does not match the requested owner.');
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
    final expiresAt = _optionalDateTime(
      map,
      MediaStorageChannelContract.expiresAtKey,
    );
    final createdAt = _requiredDateTime(
      map,
      MediaStorageChannelContract.createdAtKey,
    );
    final verifiedAt = _optionalDateTime(
      map,
      MediaStorageChannelContract.verifiedAtKey,
    );
    final lastAccessedAt = _optionalDateTime(
      map,
      MediaStorageChannelContract.lastAccessedAtKey,
    );
    final state = _parseState(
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
        'Asset metadata violates the Dart model: \${error.message}',
      );
    }
  }

  MediaAssetState _parseState(String value) {
    switch (value.toUpperCase()) {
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
        throw _protocolError('Unknown media asset state: $value');
    }
  }

  Map<String, Object?> _stringMap(Object? value, String operation) {
    if (value is! Map) {
      throw _protocolError('$operation must return a map.');
    }
    final result = <String, Object?>{};
    for (final entry in value.entries) {
      if (entry.key is! String) {
        throw _protocolError('$operation returned a non-string map key.');
      }
      result[entry.key as String] = entry.value;
    }
    return result;
  }

  void _requireExactKeys(
    Map<String, Object?> map,
    Set<String> expected,
    String operation,
  ) {
    if (map.keys.toSet().difference(expected).isNotEmpty ||
        expected.difference(map.keys.toSet()).isNotEmpty) {
      throw _protocolError('$operation returned missing or unexpected fields.');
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
    if (map[key] == null) return null;
    return _requiredInt(map, key);
  }

  DateTime _requiredDateTime(Map<String, Object?> map, String key) {
    if (!map.containsKey(key)) {
      throw _protocolError('Missing timestamp field: $key.');
    }
    final value = map[key];
    if (value is! String) {
      throw _protocolError('Missing or invalid timestamp field: $key.');
    }
    final isoUtc = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d+)?Z
  }

  DateTime? _optionalDateTime(Map<String, Object?> map, String key) {
    if (!map.containsKey(key)) {
      throw _protocolError('Missing optional timestamp field: $key.');
    }
    if (map[key] == null) return null;
    return _requiredDateTime(map, key);
  }

  MediaStorageException _protocolError(String message) =>
      MediaStorageException(
        code: MediaStorageErrorCode.protocolViolation,
        message: message,
      );

  @override
  Future<MediaStorageInfo> resolveStorageInfo() =>
      _notImplemented('resolveStorageInfo');

  @override
  Future<String> beginWrite(MediaWriteRequest request) =>
      _notImplemented('beginWrite');

  @override
  Future<void> appendChunk(
    String writeHandle,
    Uint8List bytes, {
    required int offset,
  }) =>
      _notImplemented('appendChunk');

  @override
  Future<VerifiedMediaWrite> verifyWrite(String writeHandle) =>
      _notImplemented('verifyWrite');

  @override
  Future<void> commitAsset(
    String writeHandle,
    MediaAssetDescriptor asset,
  ) =>
      _notImplemented('commitAsset');

  @override
  Future<MediaReadHandle> openAsset(String assetId) =>
      _notImplemented('openAsset');

  @override
  Future<MediaAssetDescriptor?> getAssetInfo(String assetId) =>
      _notImplemented('getAssetInfo');

  @override
  Future<List<MediaRecoveryCandidate>> listRecoveryCandidates() =>
      _notImplemented('listRecoveryCandidates');

  @override
  Future<void> removeStaging(String writeHandle) =>
      _notImplemented('removeStaging');

  Future<T> _notImplemented<T>(String operation) =>
      Future<T>.error(
        UnsupportedError(
          'MethodChannelMediaStorageAdapter.$operation is not implemented yet.',
        ),
      );
}
,
    );
    final match = isoUtc.firstMatch(value);
    final parsed = DateTime.tryParse(value);
    final validCalendarValue = match != null &&
        parsed != null &&
        parsed.isUtc &&
        parsed.year == int.parse(match[1]!) &&
        parsed.month == int.parse(match[2]!) &&
        parsed.day == int.parse(match[3]!) &&
        parsed.hour == int.parse(match[4]!) &&
        parsed.minute == int.parse(match[5]!) &&
        parsed.second == int.parse(match[6]!);
    if (!validCalendarValue) {
      throw _protocolError('Malformed timestamp field: $key.');
    }
    return parsed!;
  }

  DateTime? _optionalDateTime(Map<String, Object?> map, String key) {
    if (!map.containsKey(key)) {
      throw _protocolError('Missing optional timestamp field: $key.');
    }
    if (map[key] == null) return null;
    return _requiredDateTime(map, key);
  }

  MediaStorageException _protocolError(String message) =>
      MediaStorageException(
        code: MediaStorageErrorCode.protocolViolation,
        message: message,
      );

  @override
  Future<MediaStorageInfo> resolveStorageInfo() =>
      _notImplemented('resolveStorageInfo');

  @override
  Future<String> beginWrite(MediaWriteRequest request) =>
      _notImplemented('beginWrite');

  @override
  Future<void> appendChunk(
    String writeHandle,
    Uint8List bytes, {
    required int offset,
  }) =>
      _notImplemented('appendChunk');

  @override
  Future<VerifiedMediaWrite> verifyWrite(String writeHandle) =>
      _notImplemented('verifyWrite');

  @override
  Future<void> commitAsset(
    String writeHandle,
    MediaAssetDescriptor asset,
  ) =>
      _notImplemented('commitAsset');

  @override
  Future<MediaReadHandle> openAsset(String assetId) =>
      _notImplemented('openAsset');

  @override
  Future<MediaAssetDescriptor?> getAssetInfo(String assetId) =>
      _notImplemented('getAssetInfo');

  @override
  Future<List<MediaRecoveryCandidate>> listRecoveryCandidates() =>
      _notImplemented('listRecoveryCandidates');

  @override
  Future<void> removeStaging(String writeHandle) =>
      _notImplemented('removeStaging');

  Future<T> _notImplemented<T>(String operation) =>
      Future<T>.error(
        UnsupportedError(
          'MethodChannelMediaStorageAdapter.$operation is not implemented yet.',
        ),
      );
}
