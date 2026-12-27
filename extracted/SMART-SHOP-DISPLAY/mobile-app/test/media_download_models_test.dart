import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_download_models.dart';

void main() {
  const validSha =
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  final expiresAt = DateTime.utc(2027, 1, 1);

  MediaDownloadDescriptor image({
    Uri? sourceUri,
    String assetId = 'asset-image',
    String ownerScope = 'opaque-owner-scope',
    int expectedBytes = 2048,
    String sha256 = validSha,
    String mimeType = 'image/jpeg',
    String extension = 'jpg',
    int? durationMs,
  }) =>
      MediaDownloadDescriptor(
        sourceUri: sourceUri ?? Uri.parse('https://cdn.example.test/temp/image?token=secret-token'),
        assetId: assetId,
        ownerScope: ownerScope,
        expectedBytes: expectedBytes,
        sha256: sha256,
        mimeType: mimeType,
        extension: extension,
        durationMs: durationMs,
        expiresAt: expiresAt,
      );

  test('accepts a valid image download descriptor', () {
    final descriptor = image();

    expect(descriptor.assetId, 'asset-image');
    expect(descriptor.ownerScope, 'opaque-owner-scope');
    expect(descriptor.expectedBytes, 2048);
    expect(descriptor.mimeType, 'image/jpeg');
    expect(descriptor.extension, 'jpg');
    expect(descriptor.durationMs, isNull);
    expect(descriptor.expiresAt, expiresAt);
  });

  test('accepts a valid video download descriptor', () {
    final descriptor = MediaDownloadDescriptor(
      sourceUri: Uri.parse('https://cdn.example.test/temp/video?sig=temporary'),
      assetId: 'asset-video',
      ownerScope: 'opaque-owner-scope',
      expectedBytes: 4096,
      sha256: validSha,
      mimeType: 'video/mp4',
      extension: 'mp4',
      durationMs: 55000,
      expiresAt: expiresAt,
    );

    expect(descriptor.durationMs, 55000);
    expect(descriptor.mimeType, 'video/mp4');
  });

  test('rejects HTTP source URLs', () {
    expect(
      () => image(sourceUri: Uri.parse('http://cdn.example.test/image')),
      throwsArgumentError,
    );
  });

  test('rejects source URLs containing embedded user information', () {
    expect(
      () => image(
        sourceUri: Uri.parse('https://user:password@cdn.example.test/image?token=secret'),
      ),
      throwsArgumentError,
    );
  });

  test('rejects zero and oversized expected byte counts', () {
    expect(() => image(expectedBytes: 0), throwsArgumentError);
    expect(
      () => image(expectedBytes: MediaDownloadDescriptor.maxDownloadBytes + 1),
      throwsArgumentError,
    );
  });

  test('rejects malformed SHA-256 values', () {
    expect(() => image(sha256: 'xyz'), throwsArgumentError);
    expect(() => image(sha256: List.filled(64, 'g').join()), throwsArgumentError);
  });

  test('rejects WebM MIME type', () {
    expect(
      () => image(mimeType: 'video/webm', extension: 'webm'),
      throwsArgumentError,
    );
  });

  test('rejects extensions that do not match MIME type', () {
    expect(
      () => image(mimeType: 'image/jpeg', extension: 'png'),
      throwsArgumentError,
    );
  });

  test('rejects a duration for an image', () {
    expect(() => image(durationMs: 1000), throwsArgumentError);
  });

  test('rejects a video without duration', () {
    expect(
      () => MediaDownloadDescriptor(
        sourceUri: Uri.parse('https://cdn.example.test/video'),
        assetId: 'asset-video',
        ownerScope: 'opaque-owner-scope',
        expectedBytes: 4096,
        sha256: validSha,
        mimeType: 'video/mp4',
        extension: 'mp4',
        expiresAt: expiresAt,
      ),
      throwsArgumentError,
    );
  });

  test('rejects video duration above 55000 milliseconds', () {
    expect(
      () => MediaDownloadDescriptor(
        sourceUri: Uri.parse('https://cdn.example.test/video'),
        assetId: 'asset-video',
        ownerScope: 'opaque-owner-scope',
        expectedBytes: 4096,
        sha256: validSha,
        mimeType: 'video/mp4',
        extension: 'mp4',
        durationMs: 55001,
        expiresAt: expiresAt,
      ),
      throwsArgumentError,
    );
  });

  test('toString never exposes source URL or query parameters', () {
    const secretUrl = 'https://cdn.example.test/temp/image?token=do-not-leak';
    final descriptor = image(sourceUri: Uri.parse(secretUrl));
    final rendered = descriptor.toString();

    expect(rendered, isNot(contains(secretUrl)));
    expect(rendered, isNot(contains('do-not-leak')));
    expect(rendered, isNot(contains('cdn.example.test')));
  });

  MediaDownloadDescriptor manifestItem({
    String assetId = 'manifest-asset',
    String ownerScope = 'shared-owner',
    bool isRequired = true,
    int? displayDurationMs,
  }) =>
      MediaDownloadDescriptor(
        sourceUri: Uri.parse('https://cdn.example.test/temp/manifest-item'),
        assetId: assetId,
        ownerScope: ownerScope,
        expectedBytes: 2048,
        sha256: validSha,
        mimeType: 'image/jpeg',
        extension: 'jpg',
        expiresAt: expiresAt,
        isRequired: isRequired,
        displayDurationMs: displayDurationMs,
      );

  MediaDownloadManifest validManifest({
    String screenId = 'screen-1',
    String playlistId = 'playlist-1',
    int revision = 1,
    DateTime? generatedAt,
    DateTime? manifestExpiresAt,
    String manifestSha256 = validSha,
    List<MediaDownloadDescriptor>? items,
  }) =>
      MediaDownloadManifest(
        screenId: screenId,
        playlistId: playlistId,
        revision: revision,
        generatedAt: generatedAt ?? DateTime.utc(2026, 12, 1),
        expiresAt: manifestExpiresAt,
        manifestSha256: manifestSha256,
        items: items ?? [manifestItem()],
      );

  test('descriptor defaults required to true and display duration to null', () {
    final descriptor = image();
    expect(descriptor.isRequired, isTrue);
    expect(descriptor.displayDurationMs, isNull);
  });

  test('accepts display duration at both inclusive boundaries', () {
    expect(image().displayDurationMs, isNull);
    expect(manifestItem(displayDurationMs: 1000).displayDurationMs, 1000);
    expect(manifestItem(displayDurationMs: 60000).displayDurationMs, 60000);
  });

  test('rejects display duration outside 1000 through 60000 milliseconds', () {
    expect(() => manifestItem(displayDurationMs: 999), throwsArgumentError);
    expect(() => manifestItem(displayDurationMs: 60001), throwsArgumentError);
  });

  test('creates a complete immutable manifest and reflects every field', () {
    final generated = DateTime.utc(2026, 12, 1);
    final manifestExpiry = DateTime.utc(2027, 1, 1);
    final item = manifestItem(
      assetId: 'manifest-asset',
      ownerScope: 'shared-owner',
      isRequired: false,
      displayDurationMs: 12000,
    );
    final sourceItems = <MediaDownloadDescriptor>[item];
    final manifest = validManifest(
      screenId: 'screen-main',
      playlistId: 'playlist-main',
      revision: 7,
      generatedAt: generated,
      manifestExpiresAt: manifestExpiry,
      manifestSha256: validSha,
      items: sourceItems,
    );

    expect(manifest.screenId, 'screen-main');
    expect(manifest.playlistId, 'playlist-main');
    expect(manifest.revision, 7);
    expect(manifest.generatedAt, generated);
    expect(manifest.expiresAt, manifestExpiry);
    expect(manifest.manifestSha256, validSha);
    expect(manifest.items, hasLength(1));
    expect(manifest.items.single, same(item));
    expect(manifest.items.single.isRequired, isFalse);
    expect(manifest.items.single.displayDurationMs, 12000);
    sourceItems.clear();
    expect(manifest.items, hasLength(1));
    expect(() => manifest.items.add(manifestItem(assetId: 'other')), throwsUnsupportedError);
  });

  test('allows an omitted manifest expiry', () {
    expect(validManifest().expiresAt, isNull);
  });

  test('rejects blank screen and playlist identifiers', () {
    expect(() => validManifest(screenId: '  '), throwsArgumentError);
    expect(() => validManifest(playlistId: ''), throwsArgumentError);
  });

  test('rejects non-positive manifest revisions', () {
    expect(() => validManifest(revision: 0), throwsArgumentError);
    expect(() => validManifest(revision: -1), throwsArgumentError);
  });

  test('rejects manifest expiry not later than generatedAt', () {
    final generated = DateTime.utc(2026, 12, 1);
    expect(
      () => validManifest(generatedAt: generated, manifestExpiresAt: generated),
      throwsArgumentError,
    );
    expect(
      () => validManifest(
        generatedAt: generated,
        manifestExpiresAt: DateTime.utc(2026, 11, 30),
      ),
      throwsArgumentError,
    );
  });

  test('rejects manifest SHA-256 unless 64 lowercase hexadecimal characters', () {
    expect(() => validManifest(manifestSha256: 'xyz'), throwsArgumentError);
    expect(() => validManifest(manifestSha256: List.filled(64, 'A').join()), throwsArgumentError);
    expect(() => validManifest(manifestSha256: List.filled(64, 'g').join()), throwsArgumentError);
    expect(() => validManifest(manifestSha256: List.filled(63, 'a').join()), throwsArgumentError);
  });

  test('rejects empty manifests and manifests with more than 100 items', () {
    expect(() => validManifest(items: const []), throwsArgumentError);
    final tooMany = List<MediaDownloadDescriptor>.generate(
      101,
      (index) => manifestItem(assetId: 'asset-$index'),
    );
    expect(() => validManifest(items: tooMany), throwsArgumentError);
  });

  test('rejects duplicate asset identifiers in a manifest', () {
    expect(
      () => validManifest(items: [
        manifestItem(assetId: 'duplicate'),
        manifestItem(assetId: 'duplicate'),
      ]),
      throwsArgumentError,
    );
  });

  test('rejects differing owner scopes among manifest items', () {
    expect(
      () => validManifest(items: [
        manifestItem(assetId: 'first', ownerScope: 'owner-a'),
        manifestItem(assetId: 'second', ownerScope: 'owner-b'),
      ]),
      throwsArgumentError,
    );
  });
}
