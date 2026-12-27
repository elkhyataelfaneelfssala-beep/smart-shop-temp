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
}
