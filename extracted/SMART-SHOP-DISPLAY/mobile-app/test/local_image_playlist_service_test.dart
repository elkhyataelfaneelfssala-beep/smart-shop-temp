import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/local_image_playlist_service.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

void main() {
  final fixedTime = DateTime.utc(2026, 12, 28, 12, 34, 56);

  MediaActivatedPlaylist activatedPlaylist({
    required String ownerId,
    required String screenId,
    required String playlistId,
    required int revision,
    required String manifestSha256,
    required DateTime generatedAt,
    required List<MediaPlaylistItem> items,
  }) {
    return MediaActivatedPlaylist(
      ownerId: ownerId,
      screenId: screenId,
      playlistId: playlistId,
      revision: revision,
      manifestSha256: manifestSha256,
      state: 'active',
      generatedAt: generatedAt,
      createdAt: generatedAt,
      activatedAt: generatedAt,
      items: items,
    );
  }

  group('LocalImagePlaylistService', () {
    test('empty import returns null without activating', () async {
      var importCalls = 0;
      var activationCalls = 0;
      final service = LocalImagePlaylistService(
        importImages: ({required String ownerId}) async {
          importCalls++;
          expect(ownerId, 'owner-a');
          return const <String>[];
        },
        createAndActivatePlaylist: ({
          required ownerId,
          required screenId,
          required playlistId,
          required revision,
          required manifestSha256,
          required generatedAt,
          expiresAt,
          required items,
        }) async {
          activationCalls++;
          throw StateError('Activation must not be called.');
        },
        clock: () => fixedTime,
      );

      expect(
        await service.importAndActivate(ownerId: 'owner-a', screenId: 'screen-a'),
        isNull,
      );
      expect(importCalls, 1);
      expect(activationCalls, 0);
    });

    test('activates two images with the expected canonical metadata', () async {
      var importCalls = 0;
      var activationCalls = 0;
      Map<String, Object?>? activationArguments;
      MediaActivatedPlaylist? returnedPlaylist;
      const ownerId = 'owner-a';
      const screenId = 'screen-a';
      const assetIds = <String>['asset-first', 'asset-second'];
      final canonical = <String>[ownerId, screenId, ...assetIds].join('\n');
      final expectedDigest = sha256.convert(canonical.codeUnits).toString();
      final expectedPlaylistId = 'local_${expectedDigest.substring(0, 24)}';
      final expectedRevision =
          fixedTime.millisecondsSinceEpoch ~/ Duration.millisecondsPerSecond;

      final service = LocalImagePlaylistService(
        importImages: ({required String ownerId}) async {
          importCalls++;
          expect(ownerId, 'owner-a');
          return assetIds;
        },
        createAndActivatePlaylist: ({
          required String ownerId,
          required String screenId,
          required String playlistId,
          required int revision,
          required String manifestSha256,
          required DateTime generatedAt,
          DateTime? expiresAt,
          required List<MediaPlaylistItem> items,
        }) async {
          activationCalls++;
          activationArguments = {
            'ownerId': ownerId,
            'screenId': screenId,
            'playlistId': playlistId,
            'revision': revision,
            'manifestSha256': manifestSha256,
            'generatedAt': generatedAt,
            'expiresAt': expiresAt,
            'items': items,
          };
          returnedPlaylist = activatedPlaylist(
            ownerId: ownerId,
            screenId: screenId,
            playlistId: playlistId,
            revision: revision,
            manifestSha256: manifestSha256,
            generatedAt: generatedAt,
            items: items,
          );
          return returnedPlaylist!;
        },
        clock: () => fixedTime,
      );

      final result = await service.importAndActivate(
        ownerId: ownerId,
        screenId: screenId,
      );

      expect(importCalls, 1);
      expect(activationCalls, 1);
      expect(result, same(returnedPlaylist));
      expect(activationArguments!['ownerId'], ownerId);
      expect(activationArguments!['screenId'], screenId);
      expect(activationArguments!['playlistId'], expectedPlaylistId);
      expect(activationArguments!['revision'], expectedRevision);
      expect(activationArguments!['manifestSha256'], expectedDigest);
      expect(activationArguments!['generatedAt'], fixedTime);
      expect(activationArguments!['expiresAt'], isNull);

      final items =
          activationArguments!['items']! as List<MediaPlaylistItem>;
      expect(items, hasLength(2));
      expect(items.map((item) => item.assetId), assetIds);
      expect(items.map((item) => item.position), [0, 1]);
      expect(items.every((item) => item.isRequired), isTrue);
      expect(items.every((item) => item.durationOverrideMs == null), isTrue);
    });

    test('removes duplicates while preserving first-seen order', () async {
      var activationCalls = 0;
      List<MediaPlaylistItem>? activatedItems;
      final service = LocalImagePlaylistService(
        importImages: ({required String ownerId}) async =>
            ['asset-b', 'asset-a', 'asset-b', 'asset-c', 'asset-a'],
        createAndActivatePlaylist: ({
          required ownerId,
          required screenId,
          required playlistId,
          required revision,
          required manifestSha256,
          required generatedAt,
          expiresAt,
          required items,
        }) async {
          activationCalls++;
          activatedItems = items;
          return activatedPlaylist(
            ownerId: ownerId,
            screenId: screenId,
            playlistId: playlistId,
            revision: revision,
            manifestSha256: manifestSha256,
            generatedAt: generatedAt,
            items: items,
          );
        },
        clock: () => fixedTime,
      );

      await service.importAndActivate(ownerId: 'owner-a', screenId: 'screen-a');

      expect(activationCalls, 1);
      expect(
        activatedItems!.map((item) => item.assetId),
        ['asset-b', 'asset-a', 'asset-c'],
      );
      expect(activatedItems!.map((item) => item.position), [0, 1, 2]);
    });

    test('rejects more than 100 unique assets without activation', () async {
      var activationCalls = 0;
      final ids = List<String>.generate(101, (index) => 'asset-$index');
      final service = LocalImagePlaylistService(
        importImages: ({required String ownerId}) async =>
            [...ids, ids.first, ids.last],
        createAndActivatePlaylist: ({
          required ownerId,
          required screenId,
          required playlistId,
          required revision,
          required manifestSha256,
          required generatedAt,
          expiresAt,
          required items,
        }) async {
          activationCalls++;
          throw StateError('Activation must not be called.');
        },
        clock: () => fixedTime,
      );

      await expectLater(
        service.importAndActivate(ownerId: 'owner-a', screenId: 'screen-a'),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'A playlist can contain no more than 100 unique images.',
          ),
        ),
      );
      expect(activationCalls, 0);
    });

    test('propagates import errors without activating', () async {
      final failure = StateError('import failed');
      var activationCalls = 0;
      final service = LocalImagePlaylistService(
        importImages: ({required String ownerId}) => Future<List<String>>.error(failure),
        createAndActivatePlaylist: ({
          required ownerId,
          required screenId,
          required playlistId,
          required revision,
          required manifestSha256,
          required generatedAt,
          expiresAt,
          required items,
        }) async {
          activationCalls++;
          throw StateError('Activation must not be called.');
        },
        clock: () => fixedTime,
      );

      await expectLater(
        service.importAndActivate(ownerId: 'owner-a', screenId: 'screen-a'),
        throwsA(same(failure)),
      );
      expect(activationCalls, 0);
    });

    test('propagates activation errors after exactly one activation call',
        () async {
      final failure = StateError('activation failed');
      var activationCalls = 0;
      final service = LocalImagePlaylistService(
        importImages: ({required String ownerId}) async => ['asset-a'],
        createAndActivatePlaylist: ({
          required ownerId,
          required screenId,
          required playlistId,
          required revision,
          required manifestSha256,
          required generatedAt,
          expiresAt,
          required items,
        }) {
          activationCalls++;
          return Future<MediaActivatedPlaylist>.error(failure);
        },
        clock: () => fixedTime,
      );

      await expectLater(
        service.importAndActivate(ownerId: 'owner-a', screenId: 'screen-a'),
        throwsA(same(failure)),
      );
      expect(activationCalls, 1);
    });
  });
}
