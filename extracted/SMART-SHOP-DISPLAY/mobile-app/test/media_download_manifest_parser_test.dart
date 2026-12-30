import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_download_manifest_parser.dart';
import 'package:smart_shop_display/core/storage/media_download_models.dart';

const _sha =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _temporaryUrl =
    'https://cdn.example.test/private/media?token=manifest-secret';

Map<String, Object?> _imageItem({
  String assetId = 'image-a',
  String ownerScope = 'owner-a',
  String sourceUri = _temporaryUrl,
  String expiresAt = '2027-01-01T00:00:00Z',
}) =>
    {
      'assetId': assetId,
      'ownerScope': ownerScope,
      'sourceUri': sourceUri,
      'expectedBytes': 4096,
      'sha256': _sha,
      'mimeType': 'image/jpeg',
      'extension': 'jpg',
      'expiresAt': expiresAt,
      'futureField': 'ignored',
    };

Map<String, Object?> _videoItem() => {
      'assetId': 'video-a',
      'ownerScope': 'owner-a',
      'sourceUri': 'https://cdn.example.test/video?token=video-secret',
      'expectedBytes': 8192,
      'sha256': _sha,
      'mimeType': 'video/mp4',
      'extension': 'mp4',
      'durationMs': 12000,
      'expiresAt': '2027-01-01T00:00:00Z',
    };

String _manifest({
  Object version = 1,
  String generatedAt = '2026-12-27T12:00:00Z',
  List<Object?>? items,
}) =>
    jsonEncode({
      'version': version,
      'generatedAt': generatedAt,
      'items': items ?? [_imageItem(), _videoItem()],
      'unknownManifestField': {'ignored': true},
    });


Map<String, Object?> _completeManifest({
  String screenId = 'screen-main',
  String playlistId = 'playlist-main',
  int revision = 3,
  String generatedAt = '2026-12-27T12:00:00Z',
  String? expiresAt,
  List<Object?>? items,
}) {
  final manifest = <String, Object?>{
    'screenId': screenId,
    'playlistId': playlistId,
    'revision': revision,
    'generatedAt': generatedAt,
    'items': items ??
        [
          {
            ..._imageItem(assetId: 'asset-one'),
            'isRequired': false,
            'displayDurationMs': 5000,
          },
          _imageItem(assetId: 'asset-two'),
        ],
  };
  if (expiresAt != null) manifest['expiresAt'] = expiresAt;
  return manifest;
}

MediaDownloadManifestParser _parser() => MediaDownloadManifestParser(
      clock: () => DateTime.utc(2026, 12, 27, 12),
    );

void main() {
  group('MediaDownloadManifestParser', () {
    test('parses valid image and video descriptors and ignores unknown fields',
        () {
      final descriptors = _parser().parse(_manifest());

      expect(descriptors, hasLength(2));
      expect(descriptors[0], isA<MediaDownloadDescriptor>());
      expect(descriptors[0].assetId, 'image-a');
      expect(descriptors[0].ownerScope, 'owner-a');
      expect(descriptors[0].sourceUri.scheme, 'https');
      expect(descriptors[0].mimeType, 'image/jpeg');
      expect(descriptors[0].durationMs, isNull);
      expect(descriptors[1].assetId, 'video-a');
      expect(descriptors[1].mimeType, 'video/mp4');
      expect(descriptors[1].durationMs, 12000);
      expect(descriptors, hasLength(2));
      expect(() => descriptors.add(descriptors.first), throwsUnsupportedError);
    });

    test('rejects a version other than one', () {
      expect(
        () => _parser().parse(_manifest(version: 2)),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects more than one hundred items', () {
      final items = List<Object?>.generate(
        101,
        (index) => _imageItem(assetId: 'asset-$index'),
      );

      expect(
        () => _parser().parse(_manifest(items: items)),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects duplicate assetId values', () {
      expect(
        () => _parser().parse(_manifest(items: [
          _imageItem(assetId: 'duplicate'),
          _imageItem(assetId: 'duplicate'),
        ])),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects differing ownerScope values', () {
      expect(
        () => _parser().parse(_manifest(items: [
          _imageItem(ownerScope: 'owner-a'),
          _imageItem(assetId: 'image-b', ownerScope: 'owner-b'),
        ])),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects an item expired at the injected clock time', () {
      expect(
        () => _parser().parse(_manifest(items: [
          _imageItem(expiresAt: '2026-12-27T12:00:00Z'),
        ])),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects an item with a missing required descriptor field', () {
      final item = _imageItem()..remove('sha256');

      expect(
        () => _parser().parse(_manifest(items: [item])),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects HTTP source through MediaDownloadDescriptor validation',
        () {
      expect(
        () => _parser().parse(_manifest(items: [
          _imageItem(sourceUri: 'http://cdn.example.test/media'),
        ])),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects a non-UTC generatedAt timestamp', () {
      expect(
        () => _parser().parse(_manifest(generatedAt: '2026-12-27T12:00:00+01:00')),
        throwsA(isA<FormatException>()),
      );
    });

    test('does not expose temporary URLs or query credentials in errors',
        () {
      final item = _imageItem(sourceUri: _temporaryUrl)
        ..['mimeType'] = 'application/octet-stream';

      Object? caught;
      try {
        _parser().parse(_manifest(items: [item]));
      } catch (error) {
        caught = error;
      }

      expect(caught, isA<FormatException>());
      expect(caught.toString(), isNot(contains(_temporaryUrl)));
      expect(caught.toString(), isNot(contains('manifest-secret')));
      expect(caught.toString(), isNot(contains('cdn.example.test')));
      expect(_parser().toString(), isNot(contains('cdn.example.test')));
    });

    test('parseComplete returns every manifest and item field in order', () {
      final firstItem = _imageItem(assetId: 'asset-one')
        ..remove('futureField');
      final secondItem = _imageItem(assetId: 'asset-two')
        ..remove('futureField');
      final manifest = _parser().parseComplete(
        jsonEncode(_completeManifest(
          expiresAt: '2027-01-01T00:00:00Z',
          items: [
            {
              ...firstItem,
              'isRequired': false,
              'displayDurationMs': 5000,
            },
            secondItem,
          ],
        )),
        manifestSha256: _sha,
      );

      expect(manifest.screenId, 'screen-main');
      expect(manifest.playlistId, 'playlist-main');
      expect(manifest.revision, 3);
      expect(manifest.generatedAt, DateTime.utc(2026, 12, 27, 12));
      expect(manifest.expiresAt, DateTime.utc(2027));
      expect(manifest.manifestSha256, _sha);
      expect(manifest.items.map((item) => item.assetId).toList(),
          ['asset-one', 'asset-two']);
      expect(manifest.items.first.isRequired, isFalse);
      expect(manifest.items.first.displayDurationMs, 5000);
      expect(manifest.items.last.isRequired, isTrue);
      expect(manifest.items.last.displayDurationMs, isNull);
    });

    test('parseComplete rejects each missing required top-level field', () {
      for (final field in [
        'screenId',
        'playlistId',
        'revision',
        'generatedAt',
        'items',
      ]) {
        final manifest = _completeManifest()..remove(field);
        expect(
          () => _parser().parseComplete(
            jsonEncode(manifest),
            manifestSha256: _sha,
          ),
          throwsA(isA<FormatException>()),
          reason: 'Missing $field must be rejected',
        );
      }
    });

    test('parseComplete rejects unknown top-level and item fields', () {
      final unknownTopLevel = _completeManifest()
        ..['unexpected'] = 'not-supported';
      expect(
        () => _parser().parseComplete(
          jsonEncode(unknownTopLevel),
          manifestSha256: _sha,
        ),
        throwsA(isA<FormatException>()),
      );

      final item = _imageItem()..remove('futureField');
      item['unexpected'] = true;
      expect(
        () => _parser().parseComplete(
          jsonEncode(_completeManifest(items: [item])),
          manifestSha256: _sha,
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('parseComplete rejects assetId values outside the required pattern', () {
      for (final invalidAssetId in [
        '',
        'contains space',
        'contains/slash',
        'contains.dot',
        List.filled(161, 'a').join(),
      ]) {
        expect(
          () => _parser().parseComplete(
            jsonEncode(_completeManifest(
              items: [
                _imageItem(assetId: invalidAssetId)..remove('futureField'),
              ],
            )),
            manifestSha256: _sha,
          ),
          throwsA(isA<FormatException>()),
          reason: 'Invalid assetId must be rejected',
        );
      }
    });

    test('parseComplete rejects an empty items list', () {
      expect(
        () => _parser().parseComplete(
          jsonEncode(_completeManifest(items: const [])),
          manifestSha256: _sha,
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
