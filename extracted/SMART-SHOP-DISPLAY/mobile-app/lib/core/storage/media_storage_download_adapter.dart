import 'dart:typed_data';

import 'media_download_service.dart';
import 'media_http_transport.dart';
import 'media_storage_service.dart';
import 'storage_models.dart';

/// Adapts the production storage service to the downloader's narrow port.
///
/// Arguments, stream instances, results, and thrown errors are forwarded
/// unchanged; this class adds no validation or error translation.
class MediaStorageServiceDownloadAdapter implements MediaDownloadStorage {
  const MediaStorageServiceDownloadAdapter(this._storageService);

  final MediaStorageService _storageService;

  @override
  Future<void> storeMediaStream({
    required MediaWriteRequest request,
    required Stream<Uint8List> stream,
    required MediaAssetDescriptor asset,
  }) =>
      _storageService.storeMediaStream(
        request: request,
        stream: stream,
        asset: asset,
      );

  @override
  Future<ResolvedMediaAsset> resolveAsset(String ownerId, String assetId) =>
      _storageService.resolveAsset(ownerId, assetId);
}

/// Builds the download workflow around the real dart:io HTTPS transport by
/// default. Tests and alternate hosts can inject another transport.
MediaDownloadService createMediaDownloadService({
  required MediaStorageService storageService,
  MediaHttpTransport? transport,
  DateTime Function()? clock,
  Future<void> Function(Duration delay)? retryDelay,
}) =>
    MediaDownloadService(
      transport: transport ?? HttpClientMediaHttpTransport(),
      storage: MediaStorageServiceDownloadAdapter(storageService),
      clock: clock,
      retryDelay: retryDelay,
    );
