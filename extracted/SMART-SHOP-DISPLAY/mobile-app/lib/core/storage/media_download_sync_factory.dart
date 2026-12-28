import 'media_download_manifest_client.dart';
import 'media_download_manifest_parser.dart';
import 'media_download_service.dart';
import 'media_download_sync_coordinator.dart';
import 'media_sync_activation_coordinator.dart';
import 'media_download_sync_service.dart';
import 'media_http_transport.dart';
import 'media_storage_download_adapter.dart';
import 'media_storage_service.dart';

/// Assembles the production manifest-to-storage synchronization workflow.
///
/// One transport instance is shared by manifest fetching and media downloads.
/// Tests may replace the transport, clock, lookup, and download storage without
/// changing the default production composition. The request provider is
/// invoked per manifest fetch; this factory never stores a URL or credentials.
MediaDownloadSyncService createMediaDownloadSyncService({
  required MediaStorageService storageService,
  required MediaManifestRequestProvider requestProvider,
  MediaHttpTransport? transport,
  DateTime Function()? clock,
  Future<void> Function(Duration delay)? retryDelay,
  MediaDownloadAssetLookup? findExisting,
  MediaDownloadStorage? downloadStorage,
}) {
  final sharedTransport = transport ?? HttpClientMediaHttpTransport();
  final parser = MediaDownloadManifestParser(clock: clock);
  final manifestClient = MediaDownloadManifestClient(
    requestProvider: requestProvider,
    transport: sharedTransport,
    parser: parser,
  );

  final downloader = MediaDownloadService(
    transport: sharedTransport,
    storage: downloadStorage ??
        MediaStorageServiceDownloadAdapter(storageService),
    clock: clock,
    retryDelay: retryDelay,
  );

  Future<MediaDownloadExistingAsset?> lookupExisting(
    String ownerId,
    String assetId,
  ) async {
    final assets = await storageService.listAssets(ownerId);
    for (final asset in assets) {
      if (asset.assetId == assetId) {
        return MediaDownloadExistingAsset(
          sha256: asset.sha256,
          byteSize: asset.byteSize,
        );
      }
    }
    return null;
  }

  final coordinator = MediaDownloadSyncCoordinator(
    findExisting: findExisting ?? lookupExisting,
    downloadItem: downloader.download,
  );

  return MediaDownloadSyncService(
    fetchComplete: manifestClient.fetchComplete,
    synchronizeManifest: coordinator.synchronize,
  );
}

/// Builds a synchronization-and-activation coordinator using the same
/// manifest fetching and media-download composition as
/// [createMediaDownloadSyncService]. Creating the coordinator performs no
/// synchronization or playlist activation.
MediaSyncActivationCoordinator createMediaSyncActivationCoordinator({
  required MediaStorageService storageService,
  required MediaManifestRequestProvider requestProvider,
  MediaHttpTransport? transport,
  DateTime Function()? clock,
  Future<void> Function(Duration delay)? retryDelay,
  MediaDownloadAssetLookup? findExisting,
  MediaDownloadStorage? downloadStorage,
}) {
  final syncService = createMediaDownloadSyncService(
    storageService: storageService,
    requestProvider: requestProvider,
    transport: transport,
    clock: clock,
    retryDelay: retryDelay,
    findExisting: findExisting,
    downloadStorage: downloadStorage,
  );

  return MediaSyncActivationCoordinator(
    synchronize: syncService.synchronize,
    activate: storageService.createAndActivatePlaylist,
  );
}
