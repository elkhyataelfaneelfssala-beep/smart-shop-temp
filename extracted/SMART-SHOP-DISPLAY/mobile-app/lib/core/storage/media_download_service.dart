import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'media_download_models.dart';
import 'media_http_transport.dart';
import 'media_storage_service.dart';
import 'storage_models.dart';

/// The two storage operations required by the downloader; deliberately
/// independent of MethodChannel so the workflow can be tested with fakes.
abstract interface class MediaDownloadStorage {
  Future<void> storeMediaStream({
    required MediaWriteRequest request,
    required Stream<Uint8List> stream,
    required MediaAssetDescriptor asset,
  });

  Future<ResolvedMediaAsset> resolveAsset(String ownerId, String assetId);
}

class MediaStorageDownloadAdapter implements MediaDownloadStorage {
  const MediaStorageDownloadAdapter(this._service);

  final MediaStorageService _service;

  @override
  Future<void> storeMediaStream({
    required MediaWriteRequest request,
    required Stream<Uint8List> stream,
    required MediaAssetDescriptor asset,
  }) =>
      _service.storeMediaStream(
        request: request,
        stream: stream,
        asset: asset,
      );

  @override
  Future<ResolvedMediaAsset> resolveAsset(String ownerId, String assetId) =>
      _service.resolveAsset(ownerId, assetId);
}

enum MediaDownloadFailure {
  cancelled,
  httpStatus,
  transport,
  integrityOrStorage,
  postPublish,
  expired,
}

/// Safe failure type: it never retains the URI, response body, or original
/// exception, all of which could contain temporary credentials.
class MediaDownloadException implements Exception {
  const MediaDownloadException(this.failure, this.message);

  final MediaDownloadFailure failure;
  final String message;

  @override
  String toString() => 'MediaDownloadException(${failure.name}): $message';
}

class MediaDownloadService {
  MediaDownloadService({
    required MediaHttpTransport transport,
    required MediaDownloadStorage storage,
    DateTime Function()? clock,
    Future<void> Function(Duration delay)? retryDelay,
    Duration connectionTimeout = const Duration(seconds: 15),
    Duration idleTimeout = const Duration(seconds: 30),
  })  : _transport = transport,
        _storage = storage,
        _clock = clock ?? DateTime.now,
        _retryDelay = retryDelay ?? _defaultRetryDelay,
        _connectionTimeout = connectionTimeout,
        _idleTimeout = idleTimeout;

  static const int maxAttempts = 3;

  final MediaHttpTransport _transport;
  final MediaDownloadStorage _storage;
  final DateTime Function() _clock;
  final Future<void> Function(Duration delay) _retryDelay;
  final Duration _connectionTimeout;
  final Duration _idleTimeout;

  static Future<void> _defaultRetryDelay(Duration delay) =>
      Future<void>.delayed(delay);

  Future<ResolvedMediaAsset> download(
    MediaDownloadDescriptor descriptor, {
    MediaHttpCancellationToken? cancellationToken,
  }) async {
    final token = cancellationToken ?? MediaHttpCancellationToken();
    if (token.isCancelled) {
      throw const MediaDownloadException(
        MediaDownloadFailure.cancelled,
        'Media download was cancelled.',
      );
    }
    if (!_clock().toUtc().isBefore(descriptor.expiresAt.toUtc())) {
      throw const MediaDownloadException(
        MediaDownloadFailure.expired,
        'Media download descriptor has expired.',
      );
    }

    final ownerId = descriptor.ownerScope;
    final request = MediaWriteRequest(
      ownerId: ownerId,
      assetId: descriptor.assetId,
      expectedSha256: descriptor.sha256,
      expectedBytes: descriptor.expectedBytes,
      mimeType: descriptor.mimeType,
      extension: descriptor.extension,
    );

    // This descriptor is input metadata only. Its path is a temporary,
    // untrusted placeholder and MUST NOT determine the published file path.
    // Kotlin storage allocates the real path during publication.
    final temporaryAsset = MediaAssetDescriptor(
      assetId: descriptor.assetId,
      ownerId: ownerId,
      sha256: descriptor.sha256,
      mimeType: descriptor.mimeType,
      extension: descriptor.extension,
      byteSize: descriptor.expectedBytes,
      relativePath:
          'blobs/${descriptor.sha256.substring(0, 2)}/${descriptor.sha256}.${descriptor.extension}',
      state: MediaAssetState.verified,
      createdAt: _clock().toUtc(),
      expiresAt: descriptor.expiresAt.toUtc(),
      durationMs: descriptor.durationMs,
    );

    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      _throwIfCancelled(token);
      MediaHttpResponse response;
      try {
        response = await _transport
            .get(
              descriptor.sourceUri,
              connectionTimeout: _connectionTimeout,
              idleTimeout: _idleTimeout,
              cancellationToken: token,
            )
            .timeout(_connectionTimeout);
      } catch (error) {
        if (token.isCancelled) _throwCancelled();
        if (_isTransientTransportError(error) && attempt < maxAttempts) {
          await _retryDelay(_delayFor(attempt));
          continue;
        }
        throw const MediaDownloadException(
          MediaDownloadFailure.transport,
          'Media transport failed.',
        );
      }

      if (response.statusCode != 200) {
        await _discardBody(response.body);
        if (_isRetryableStatus(response.statusCode) && attempt < maxAttempts) {
          await _retryDelay(_delayFor(attempt));
          continue;
        }
        throw const MediaDownloadException(
          MediaDownloadFailure.httpStatus,
          'Media server returned an unacceptable status.',
        );
      }

      try {
        await _storage.storeMediaStream(
          request: request,
          stream: _cancellableBytes(response.body, token),
          asset: temporaryAsset,
        );
      } catch (error) {
        if (token.isCancelled) _throwCancelled();
        if (error is _RetryableBodyFailure && attempt < maxAttempts) {
          await _retryDelay(_delayFor(attempt));
          continue;
        }
        throw const MediaDownloadException(
          MediaDownloadFailure.integrityOrStorage,
          'Media could not be verified or stored.',
        );
      }

      // Publication has succeeded. Any resolve or metadata failure is final:
      // retrying could download and publish a duplicate or overwrite an asset.
      late ResolvedMediaAsset resolved;
      try {
        resolved = await _storage.resolveAsset(ownerId, descriptor.assetId);
      } catch (_) {
        throw const MediaDownloadException(
          MediaDownloadFailure.postPublish,
          'Media was published but could not be resolved.',
        );
      }
      if (resolved.asset.ownerId != ownerId ||
          resolved.asset.assetId != descriptor.assetId ||
          resolved.asset.sha256.toLowerCase() != descriptor.sha256.toLowerCase()) {
        throw const MediaDownloadException(
          MediaDownloadFailure.postPublish,
          'Published media metadata does not match the download descriptor.',
        );
      }
      return resolved;
    }

    throw const MediaDownloadException(
      MediaDownloadFailure.transport,
      'Media download attempts were exhausted.',
    );
  }

  static Duration _delayFor(int attempt) =>
      Duration(milliseconds: 250 * (1 << (attempt - 1)));

  static bool _isRetryableStatus(int status) =>
      status == 408 || status == 429 || (status >= 500 && status <= 599);

  static bool _isTransientTransportError(Object error) =>
      error is TimeoutException ||
      error is SocketException ||
      error is HttpException ||
      error is _RetryableBodyFailure;

  static Future<void> _discardBody(Stream<List<int>> body) async {
    final subscription = body.listen((_) {});
    await subscription.cancel();
  }

  static void _throwIfCancelled(MediaHttpCancellationToken token) {
    if (token.isCancelled) _throwCancelled();
  }

  static Never _throwCancelled() => throw const MediaDownloadException(
        MediaDownloadFailure.cancelled,
        'Media download was cancelled.',
      );

  static Stream<Uint8List> _cancellableBytes(
    Stream<List<int>> source,
    MediaHttpCancellationToken token,
  ) {
    late StreamController<Uint8List> controller;
    StreamSubscription<List<int>>? subscription;
    var finished = false;

    Future<void> cancelSource() async {
      if (finished) return;
      finished = true;
      await subscription?.cancel();
      if (!controller.isClosed) {
        controller.addError(const MediaDownloadException(
          MediaDownloadFailure.cancelled,
          'Media download was cancelled.',
        ));
        await controller.close();
      }
    }

    controller = StreamController<Uint8List>(
      onListen: () {
        if (token.isCancelled) {
          cancelSource();
          return;
        }
        token.whenCancelled.then((_) => cancelSource());
        subscription = source.listen(
          (bytes) {
            if (!finished && !controller.isClosed) {
              controller.add(Uint8List.fromList(bytes));
            }
          },
          onError: (Object error, StackTrace stack) {
            if (finished || controller.isClosed) return;
            finished = true;
            if (_isTransientTransportError(error)) {
              controller.addError(_RetryableBodyFailure());
            } else {
              controller.addError(const MediaDownloadException(
                MediaDownloadFailure.transport,
                'Media response stream failed.',
              ));
            }
            controller.close();
          },
          onDone: () {
            if (finished) return;
            finished = true;
            controller.close();
          },
          cancelOnError: true,
        );
      },
      onCancel: () async {
        finished = true;
        await subscription?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  String toString() => 'MediaDownloadService(<redacted>)';
}

class _RetryableBodyFailure implements Exception {
  @override
  String toString() => 'Retryable media response stream failure';
}
