import 'dart:typed_data';

import 'package:smart_shop_display/core/storage/media_storage_port.dart';
import 'package:smart_shop_display/core/storage/storage_errors.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

/// In-memory test double; it does not hash bytes or touch a real filesystem.
/// Its default verification echoes the requested digest, so it is suitable
/// for orchestration tests, not cryptographic-integrity validation.
class FakeMediaStorageAdapter implements MediaStoragePort {
  FakeMediaStorageAdapter({
    MediaStorageInfo Function()? storageInfo,
    this.verifiedSha256Override,
    this.verifiedDurationMsOverride,
    this.recoveryReport,
  }) : _storageInfo = storageInfo ?? _defaultStorageInfo;

  final MediaStorageInfo Function() _storageInfo;
  final String? verifiedSha256Override;
  final int? verifiedDurationMsOverride;
  MediaRecoveryRunReport? recoveryReport;
  MediaActivatedPlaylist? playlistActivationResult;
  MediaActivePlaylist? activePlaylistForTest;
  final Set<String> missingAssetFilesForTest = <String>{};
  Object? playlistActivationError;
  int recoveryCallCount = 0;
  int playlistActivationCallCount = 0;
  int? lastMinimumOrphanBlobAgeMillis;
  String? lastPlaylistOwnerId;
  String? lastPlaylistScreenId;
  String? lastPlaylistId;
  int? lastPlaylistRevision;
  String? lastPlaylistManifestSha256;
  DateTime? lastPlaylistGeneratedAt;
  DateTime? lastPlaylistExpiresAt;
  List<MediaPlaylistItem>? lastPlaylistItems;

  final Map<String, _FakeWriteSession> _sessions = {};
  final Map<String, MediaAssetDescriptor> _assets = {};
  final Set<String> _readHandles = {};
  int _nextHandle = 0;

  int get stagedWriteCount => _sessions.length;
  int get committedAssetCount => _assets.length;

  /// Seeds metadata for tests that need to model pre-existing cache state.
  void seedAssetForTest(MediaAssetDescriptor asset) {
    _assets[asset.assetId] = asset;
  }

  void seedActivePlaylistForTest(MediaActivePlaylist playlist) {
    activePlaylistForTest = playlist;
  }

  @override
  Future<MediaStorageInfo> resolveStorageInfo() async => _storageInfo();

  @override
  Future<String> beginWrite(MediaWriteRequest request) async {
    if (_assets.containsKey(request.assetId) ||
        _sessions.values.any(
          (session) => session.request.assetId == request.assetId,
        )) {
      throw const MediaStorageException(
        code: MediaStorageErrorCode.invalidState,
        message: 'An asset write with this identifier already exists.',
      );
    }
    final handle = 'fake-write-${_nextHandle++}';
    _sessions[handle] = _FakeWriteSession(request);
    return handle;
  }

  @override
  Future<void> appendChunk(
    String writeHandle,
    Uint8List bytes, {
    required int offset,
  }) async {
    final session = _session(writeHandle);
    if (session.verified != null || offset != session.bytes.length) {
      throw const MediaStorageException(
        code: MediaStorageErrorCode.invalidState,
        message: 'Unexpected write offset or write session state.',
      );
    }
    if (session.bytes.length + bytes.length > session.request.expectedBytes) {
      throw const MediaStorageException(
        code: MediaStorageErrorCode.invalidMetadata,
        message: 'Write exceeds the declared byte size.',
      );
    }
    session.bytes.addAll(bytes);
  }

  @override
  Future<VerifiedMediaWrite> verifyWrite(String writeHandle) async {
    final session = _session(writeHandle);
    if (session.bytes.length != session.request.expectedBytes) {
      throw const MediaStorageException(
        code: MediaStorageErrorCode.integrityCheckFailed,
        message: 'Staged byte count does not match the request.',
      );
    }
    final result = VerifiedMediaWrite(
      sha256: verifiedSha256Override ?? session.request.expectedSha256,
      byteSize: session.bytes.length,
      mimeType: session.request.mimeType,
      durationMs: verifiedDurationMsOverride,
    );
    session.verified = result;
    return result;
  }

  @override
  Future<void> commitAsset(
    String writeHandle,
    MediaAssetDescriptor asset,
  ) async {
    final session = _session(writeHandle);
    final verified = session.verified;
    if (verified == null ||
        verified.sha256.toLowerCase() != asset.sha256.toLowerCase() ||
        verified.byteSize != asset.byteSize ||
        verified.mimeType != asset.mimeType ||
        asset.ownerId != session.request.ownerId ||
        asset.assetId != session.request.assetId) {
      throw const MediaStorageException(
        code: MediaStorageErrorCode.integrityCheckFailed,
        message: 'Asset metadata does not match the verified fake write.',
      );
    }
    if (_assets.containsKey(asset.assetId)) {
      throw const MediaStorageException(
        code: MediaStorageErrorCode.invalidState,
        message: 'Asset identifier is already committed.',
      );
    }
    _assets[asset.assetId] = asset;
    _sessions.remove(writeHandle);
  }

  @override
  Future<List<MediaAssetDescriptor>> listAssets(String ownerId) async =>
      List<MediaAssetDescriptor>.unmodifiable(
        _assets.values.where((asset) => asset.ownerId == ownerId),
      );

  @override
  Future<ResolvedMediaAsset> resolveAsset(String ownerId, String assetId) async {
    final asset = _assets[assetId];
    if (asset == null) {
      throw const MediaStorageException(code: MediaStorageErrorCode.assetNotFound, message: 'Media asset was not found.');
    }
    if (asset.ownerId != ownerId) {
      throw const MediaStorageException(code: MediaStorageErrorCode.assetOwnerMismatch, message: 'Media asset belongs to another owner.');
    }
    if (asset.state == MediaAssetState.error) {
      throw const MediaStorageException(code: MediaStorageErrorCode.assetInErrorState, message: 'Media asset is in ERROR state.');
    }
    return ResolvedMediaAsset(asset: asset, filePath: '/fake/' + asset.assetId);
  }

  @override
  Future<void> deactivateActivePlaylist({
    required String ownerId,
    required String screenId,
  }) async {
    if (ownerId.trim().isEmpty || screenId.trim().isEmpty) {
      throw ArgumentError('ownerId and screenId are required.');
    }
    final playlist = activePlaylistForTest;
    if (playlist != null && playlist.ownerId == ownerId && playlist.screenId == screenId) {
      activePlaylistForTest = null;
    }
  }

  @override
  Future<MediaActivePlaylist?> getActivePlaylist({
    required String ownerId,
    required String screenId,
  }) async {
    if (ownerId.trim().isEmpty || screenId.trim().isEmpty) {
      throw ArgumentError('ownerId and screenId are required.');
    }
    final playlist = activePlaylistForTest;
    if (playlist == null ||
        playlist.ownerId != ownerId ||
        playlist.screenId != screenId) {
      return null;
    }
    final resolved = <MediaResolvedPlaylistItem>[];
    for (final item in playlist.items) {
      final asset = _assets[item.assetId];
      if (asset == null || asset.ownerId != ownerId) {
        throw const MediaStorageException(
          code: MediaStorageErrorCode.assetNotFound,
          message: 'Active playlist asset was not found.',
        );
      }
      if (asset.state == MediaAssetState.error) {
        throw const MediaStorageException(
          code: MediaStorageErrorCode.assetInErrorState,
          message: 'Active playlist asset is in ERROR state.',
        );
      }
      if (asset.state != MediaAssetState.verified &&
          asset.state != MediaAssetState.active) {
        throw const MediaStorageException(
          code: MediaStorageErrorCode.invalidState,
          message: 'Active playlist asset is not readable.',
        );
      }
      if (missingAssetFilesForTest.contains(item.assetId)) {
        throw const MediaStorageException(
          code: MediaStorageErrorCode.assetFileMissing,
          message: 'Active playlist asset file is missing.',
        );
      }
      resolved.add(MediaResolvedPlaylistItem(
        assetId: item.assetId,
        position: item.position,
        isRequired: item.isRequired,
        durationOverrideMs: item.durationOverrideMs,
        mimeType: asset.mimeType,
        filePath: '/fake/${asset.assetId}',
        state: asset.state,
      ));
    }
    return MediaActivePlaylist(
      ownerId: playlist.ownerId,
      screenId: playlist.screenId,
      playlistId: playlist.playlistId,
      revision: playlist.revision,
      manifestSha256: playlist.manifestSha256,
      state: playlist.state,
      generatedAt: playlist.generatedAt,
      expiresAt: playlist.expiresAt,
      createdAt: playlist.createdAt,
      activatedAt: playlist.activatedAt,
      items: resolved,
    );
  }

  @override
  Future<MediaReadHandle> openAsset(String ownerId, String assetId) async {
    final asset = _assets[assetId];
    if (asset == null) {
      throw const MediaStorageException(
        code: MediaStorageErrorCode.assetNotFound,
        message: 'Media asset was not found.',
      );
    }
    if (asset.ownerId != ownerId) {
      throw const MediaStorageException(
        code: MediaStorageErrorCode.assetOwnerMismatch,
        message: 'Media asset belongs to another owner.',
      );
    }
    if (asset.state != MediaAssetState.verified &&
        asset.state != MediaAssetState.active) {
      throw const MediaStorageException(
        code: MediaStorageErrorCode.assetInErrorState,
        message: 'Media asset is not available for reading.',
      );
    }
    final handle = 'fake-read-${_nextHandle++}';
    _readHandles.add(handle);
    return MediaReadHandle(
      handle: handle,
      byteSize: asset.byteSize,
      mimeType: asset.mimeType,
    );
  }

  @override
  Future<void> closeAsset(String readHandle) async {
    // Closing an already released or unknown fake lease is intentionally safe.
    _readHandles.remove(readHandle);
  }

  @override
  Future<MediaAssetDescriptor?> getAssetInfo(String assetId) async =>
      _assets[assetId];

  @override
  Future<MediaAssetDeletionResult> deleteInactiveAsset(
    String ownerId,
    String assetId,
  ) async {
    final asset = _assets[assetId];
    if (asset == null) {
      return const MediaAssetDeletionResult(
        assetDeleted: false,
        blobDeleted: false,
        blobStillReferenced: false,
        fileDeleted: false,
        filePendingRecovery: false,
      );
    }
    if (asset.ownerId != ownerId) {
      throw const MediaStorageException(
        code: MediaStorageErrorCode.assetOwnerMismatch,
        message: 'Media asset belongs to another owner.',
      );
    }
    if (asset.state == MediaAssetState.active) {
      throw const MediaStorageException(
        code: MediaStorageErrorCode.assetInUse,
        message: 'Active media assets cannot be deleted.',
      );
    }
    _assets.remove(assetId);
    return const MediaAssetDeletionResult(
      assetDeleted: true,
      blobDeleted: true,
      blobStillReferenced: false,
      fileDeleted: true,
      filePendingRecovery: false,
    );
  }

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
    playlistActivationCallCount++;
    lastPlaylistOwnerId = ownerId;
    lastPlaylistScreenId = screenId;
    lastPlaylistId = playlistId;
    lastPlaylistRevision = revision;
    lastPlaylistManifestSha256 = manifestSha256;
    lastPlaylistGeneratedAt = generatedAt;
    lastPlaylistExpiresAt = expiresAt;
    lastPlaylistItems = List<MediaPlaylistItem>.unmodifiable(items);

    final error = playlistActivationError;
    if (error != null) throw error;
    final configuredResult = playlistActivationResult;
    if (configuredResult != null) return configuredResult;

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
  Future<MediaRecoveryRunReport> runRecovery({
    required int minimumOrphanBlobAgeMillis,
  }) async {
    recoveryCallCount++;
    lastMinimumOrphanBlobAgeMillis = minimumOrphanBlobAgeMillis;
    final report = recoveryReport;
    if (report == null) {
      throw StateError('Fake recoveryReport must be configured by the test.');
    }
    return report;
  }

  @override
  Future<void> removeStaging(String writeHandle) async {
    if (_sessions.remove(writeHandle) == null) {
      throw const MediaStorageException(
        code: MediaStorageErrorCode.sessionNotFound,
        message: 'Staging write handle was not found.',
      );
    }
  }

  _FakeWriteSession _session(String handle) {
    final session = _sessions[handle];
    if (session == null) {
      throw const MediaStorageException(
        code: MediaStorageErrorCode.sessionNotFound,
        message: 'Staging write handle was not found.',
      );
    }
    return session;
  }
}

MediaStorageInfo _defaultStorageInfo() => MediaStorageInfo(
      rootAvailable: true,
      totalBytes: 1024 * 1024 * 1024,
      usedBytes: 128 * 1024 * 1024,
      availableBytes: 896 * 1024 * 1024,
    );

class _FakeWriteSession {
  _FakeWriteSession(this.request);

  final MediaWriteRequest request;
  final List<int> bytes = [];
  VerifiedMediaWrite? verified;
}
