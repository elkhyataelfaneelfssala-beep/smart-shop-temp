import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_storage_channel_contract.dart';
import 'package:smart_shop_display/core/storage/method_channel_media_storage_adapter.dart';
import 'package:smart_shop_display/core/storage/storage_errors.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(MediaStorageChannelContract.channelName);
  late MethodChannelMediaStorageAdapter adapter;

  const createdAt = '2026-12-25T10:00:00Z';
  const verifiedAt = '2026-12-25T10:00:01Z';

  Map<String, Object?> assetResponse({
    String assetId = 'asset-1',
    String ownerId = 'owner-1',
  }) {
    return <String, Object?>{
      MediaStorageChannelContract.assetIdKey: assetId,
      MediaStorageChannelContract.ownerIdKey: ownerId,
      MediaStorageChannelContract.sha256Key:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      MediaStorageChannelContract.mimeTypeKey: 'image/jpeg',
      MediaStorageChannelContract.extensionKey: 'jpg',
      MediaStorageChannelContract.byteSizeKey: 2048,
      MediaStorageChannelContract.durationMsKey: null,
      MediaStorageChannelContract.widthPxKey: 1920,
      MediaStorageChannelContract.heightPxKey: 1080,
      MediaStorageChannelContract.stateKey: 'VERIFIED',
      MediaStorageChannelContract.expiresAtKey: null,
      MediaStorageChannelContract.createdAtKey: createdAt,
      MediaStorageChannelContract.verifiedAtKey: verifiedAt,
      MediaStorageChannelContract.lastAccessedAtKey: null,
      MediaStorageChannelContract.relativePathKey: 'blobs/aa/asset-1.jpg',
    };
  }

  void setResponse(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, handler);
  }

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  setUp(() {
    adapter = MethodChannelMediaStorageAdapter(channel: channel);
  });


  group('write channel operations', () {
    final request = MediaWriteRequest(
      ownerId: 'owner-1',
      assetId: 'asset-write-1',
      expectedSha256:
          'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      expectedBytes: 4,
      mimeType: 'image/jpeg',
      extension: 'jpg',
    );

    test('resolveStorageInfo sends protocol version and parses exact values',
        () async {
      setResponse((call) async {
        expect(call.method, MediaStorageChannelContract.resolveStorageInfo);
        expect(call.arguments, <String, Object?>{
          MediaStorageChannelContract.protocolVersionKey:
              MediaStorageChannelContract.protocolVersion,
        });
        return <String, Object?>{
          'rootAvailable': true,
          'totalBytes': 1000,
          'usedBytes': 250,
          'availableBytes': 750,
        };
      });

      final info = await adapter.resolveStorageInfo();
      expect(info.rootAvailable, isTrue);
      expect(info.totalBytes, 1000);
      expect(info.usedBytes, 250);
      expect(info.availableBytes, 750);
    });

    test('beginWrite sends every request field and parses opaque handle',
        () async {
      setResponse((call) async {
        expect(call.method, MediaStorageChannelContract.beginWrite);
        expect(call.arguments, <String, Object?>{
          MediaStorageChannelContract.protocolVersionKey:
              MediaStorageChannelContract.protocolVersion,
          MediaStorageChannelContract.ownerNamespaceKey: request.ownerId,
          MediaStorageChannelContract.assetIdKey: request.assetId,
          MediaStorageChannelContract.expectedBytesKey: request.expectedBytes,
          MediaStorageChannelContract.expectedSha256Key: request.expectedSha256,
          MediaStorageChannelContract.mimeTypeKey: request.mimeType,
          MediaStorageChannelContract.extensionKey: request.extension,
        });
        return <String, Object?>{
          MediaStorageChannelContract.writeHandleKey: 'opaque-write-handle',
          MediaStorageChannelContract.assetIdKey: request.assetId,
          MediaStorageChannelContract.expectedBytesKey: request.expectedBytes,
        };
      });

      expect(await adapter.beginWrite(request), 'opaque-write-handle');
    });

    test('appendChunk sends bytes, offset, handle and protocol version',
        () async {
      final bytes = Uint8List.fromList(<int>[1, 2, 3, 4]);
      setResponse((call) async {
        expect(call.method, MediaStorageChannelContract.appendChunk);
        final arguments = call.arguments as Map<Object?, Object?>;
        expect(arguments.keys.toSet(), MediaStorageChannelContract.methodArguments[
          MediaStorageChannelContract.appendChunk
        ]);
        expect(arguments[MediaStorageChannelContract.protocolVersionKey],
            MediaStorageChannelContract.protocolVersion);
        expect(arguments[MediaStorageChannelContract.writeHandleKey],
            'opaque-write-handle');
        expect(arguments[MediaStorageChannelContract.offsetKey], 12);
        expect(arguments[MediaStorageChannelContract.bytesKey], bytes);
        return null;
      });

      await adapter.appendChunk(
        'opaque-write-handle',
        bytes,
        offset: 12,
      );
    });

    test('removeStaging sends handle and protocol version', () async {
      setResponse((call) async {
        expect(call.method, MediaStorageChannelContract.removeStaging);
        expect(call.arguments, <String, Object?>{
          MediaStorageChannelContract.protocolVersionKey:
              MediaStorageChannelContract.protocolVersion,
          MediaStorageChannelContract.writeHandleKey: 'opaque-write-handle',
        });
        return null;
      });

      await adapter.removeStaging('opaque-write-handle');
    });

    test('maps a native platform error from a write operation', () async {
      setResponse((_) async => throw PlatformException(
            code: 'permissionDenied',
            message: 'Write permission denied.',
          ));

      await expectLater(
        adapter.beginWrite(request),
        throwsA(
          isA<MediaStorageException>()
              .having(
                (error) => error.code,
                'code',
                MediaStorageErrorCode.permissionDenied,
              )
              .having(
                (error) => error.platformCode,
                'platformCode',
                'permissionDenied',
              ),
        ),
      );
    });

    test('rejects malformed write responses as protocol violations', () async {
      setResponse((_) async => <String, Object?>{
            'writeHandle': 'opaque-write-handle',
            'assetId': request.assetId,
            'expectedBytes': '4',
          });

      await expectLater(
        adapter.beginWrite(request),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.protocolViolation,
        )),
      );
    });
  });


  group('verifyWrite and commitAsset', () {
    const writeHandle = 'opaque-verified-write';
    const sha =
        'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc';

    MediaAssetDescriptor descriptor() => MediaAssetDescriptor(
          assetId: 'asset-commit-1',
          ownerId: 'owner-1',
          sha256: sha,
          mimeType: 'image/jpeg',
          extension: 'jpg',
          byteSize: 2048,
          relativePath: 'blobs/cc/asset-commit-1.jpg',
          state: MediaAssetState.verified,
          createdAt: DateTime.utc(2026, 12, 25, 10),
          verifiedAt: DateTime.utc(2026, 12, 25, 10, 0, 1),
          widthPx: 1920,
          heightPx: 1080,
        );

    test('verifyWrite sends exact envelope and parses native verified fields',
        () async {
      setResponse((call) async {
        expect(call.method, MediaStorageChannelContract.verifyWrite);
        expect(call.arguments, <String, Object?>{
          MediaStorageChannelContract.protocolVersionKey:
              MediaStorageChannelContract.protocolVersion,
          MediaStorageChannelContract.writeHandleKey: writeHandle,
        });
        return <String, Object?>{
          MediaStorageChannelContract.sha256Key: sha,
          MediaStorageChannelContract.byteSizeKey: 2048,
          MediaStorageChannelContract.mimeTypeKey: 'image/jpeg',
          MediaStorageChannelContract.durationMsKey: null,
        };
      });

      final result = await adapter.verifyWrite(writeHandle);
      expect(result.sha256, sha);
      expect(result.byteSize, 2048);
      expect(result.mimeType, 'image/jpeg');
      expect(result.durationMs, isNull);
    });

    test('verifyWrite accepts a positive integer duration for video', () async {
      setResponse((_) async => <String, Object?>{
            MediaStorageChannelContract.sha256Key: sha,
            MediaStorageChannelContract.byteSizeKey: 2048,
            MediaStorageChannelContract.mimeTypeKey: 'video/mp4',
            MediaStorageChannelContract.durationMsKey: 12500,
          });

      final result = await adapter.verifyWrite(writeHandle);
      expect(result.durationMs, 12500);
    });

    test('verifyWrite rejects missing, extra, and invalid duration fields', () async {
      final base = <String, Object?>{
        MediaStorageChannelContract.sha256Key: sha,
        MediaStorageChannelContract.byteSizeKey: 2048,
        MediaStorageChannelContract.mimeTypeKey: 'video/mp4',
        MediaStorageChannelContract.durationMsKey: 12500,
      };
      final missingDuration = Map<String, Object?>.of(base)
        ..remove(MediaStorageChannelContract.durationMsKey);
      final invalidResponses = <Map<String, Object?>>[
        missingDuration,
        <String, Object?>{
          ...base,
          MediaStorageChannelContract.durationMsKey: null,
        },
        <String, Object?>{
          ...base,
          MediaStorageChannelContract.durationMsKey: 0,
        },
        <String, Object?>{
          ...base,
          MediaStorageChannelContract.durationMsKey: 55001,
        },
        <String, Object?>{
          ...base,
          MediaStorageChannelContract.durationMsKey: 12500.0,
        },
        <String, Object?>{
          ...base,
          'unexpected': true,
        },
        <String, Object?>{
          ...base,
          MediaStorageChannelContract.mimeTypeKey: 'image/jpeg',
        },
      ];

      for (final response in invalidResponses) {
        setResponse((_) async => response);
        await expectLater(
          adapter.verifyWrite(writeHandle),
          throwsA(isA<MediaStorageException>().having(
            (error) => error.code,
            'code',
            MediaStorageErrorCode.protocolViolation,
          )),
        );
      }
    });

    test('commitAsset sends only contract description fields and validates native result',
        () async {
      final asset = descriptor();
      setResponse((call) async {
        expect(call.method, MediaStorageChannelContract.commitAsset);
        final arguments = call.arguments as Map<Object?, Object?>;
        expect(arguments.keys.toSet(), <String>{
          MediaStorageChannelContract.protocolVersionKey,
          MediaStorageChannelContract.writeHandleKey,
          MediaStorageChannelContract.assetKey,
        });
        expect(arguments[MediaStorageChannelContract.protocolVersionKey],
            MediaStorageChannelContract.protocolVersion);
        expect(arguments[MediaStorageChannelContract.writeHandleKey], writeHandle);
        final description =
            arguments[MediaStorageChannelContract.assetKey] as Map<Object?, Object?>;
        expect(description.keys.toSet(), <String>{
          'assetId',
          'ownerId',
          'sha256',
          'mimeType',
          'extension',
          'byteSize',
          'widthPx',
          'heightPx',
        });
        expect(description['assetId'], asset.assetId);
        expect(description['ownerId'], asset.ownerId);
        expect(description['sha256'], asset.sha256);
        expect(description['mimeType'], asset.mimeType);
        expect(description['extension'], asset.extension);
        expect(description['byteSize'], asset.byteSize);
        expect(description['widthPx'], asset.widthPx);
        expect(description['heightPx'], asset.heightPx);
        expect(description.containsKey('relativePath'), isFalse);
        expect(description.containsKey('createdAt'), isFalse);
        expect(description.containsKey('verifiedAt'), isFalse);

        return <String, Object?>{
          'assetId': asset.assetId,
          'ownerId': asset.ownerId,
          'sha256': asset.sha256,
          'byteSize': asset.byteSize,
          'mimeType': asset.mimeType,
          'extension': asset.extension,
          'relativePath': 'media-cache/v1/owners/owner-1/blobs/cc/$sha.jpg',
          'state': 'VERIFIED',
          'reusedExisting': false,
          'sqliteRegistered': true,
          'createdAt': createdAt,
          'verifiedAt': verifiedAt,
        };
      });

      await expectLater(adapter.commitAsset(writeHandle, asset), completes);
    });

    test('maps a native platform error from verifyWrite', () async {
      setResponse((_) async => throw PlatformException(
            code: 'integrityCheckFailed',
            message: 'SHA-256 verification failed.',
          ));

      await expectLater(
        adapter.verifyWrite(writeHandle),
        throwsA(isA<MediaStorageException>()
            .having((error) => error.code, 'code',
                MediaStorageErrorCode.integrityCheckFailed)
            .having((error) => error.platformCode, 'platformCode',
                'integrityCheckFailed')),
      );
    });

    test('rejects malformed verifyWrite response as protocol violation',
        () async {
      setResponse((_) async => <String, Object?>{
            'sha256': sha,
            'byteSize': '2048',
            'mimeType': 'image/jpeg',
          });

      await expectLater(
        adapter.verifyWrite(writeHandle),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.protocolViolation,
        )),
      );
    });

    test('rejects malformed commitAsset response as protocol violation',
        () async {
      final asset = descriptor();
      setResponse((_) async => <String, Object?>{
            'assetId': asset.assetId,
            'ownerId': asset.ownerId,
            'sha256': asset.sha256,
            'byteSize': asset.byteSize,
            'mimeType': asset.mimeType,
            'extension': asset.extension,
            'relativePath': 'blobs/cc/file.jpg',
            'state': 'VERIFIED',
            'reusedExisting': false,
            'sqliteRegistered': true,
            'createdAt': createdAt,
            // verifiedAt intentionally absent: native result is malformed.
          });

      await expectLater(
        adapter.commitAsset(writeHandle, asset),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.protocolViolation,
        )),
      );
    });
  });

  group('listAssets', () {
    test('sends protocol version and owner and parses asset metadata', () async {
      setResponse((call) async {
        expect(call.method, MediaStorageChannelContract.listAssets);
        expect(
          call.arguments,
          <String, Object?>{
            MediaStorageChannelContract.protocolVersionKey:
                MediaStorageChannelContract.protocolVersion,
            MediaStorageChannelContract.ownerIdKey: 'owner-1',
          },
        );
        return <Object?>[assetResponse()];
      });

      final assets = await adapter.listAssets('owner-1');

      expect(assets, hasLength(1));
      expect(assets.single.assetId, 'asset-1');
      expect(assets.single.ownerId, 'owner-1');
      expect(assets.single.state, MediaAssetState.verified);
      expect(assets.single.widthPx, 1920);
      expect(assets.single.heightPx, 1080);
      expect(assets.single.createdAt, DateTime.utc(2026, 12, 25, 10));
      expect(assets.single.verifiedAt, DateTime.utc(2026, 12, 25, 10, 0, 1));
      expect(assets.single.lastAccessedAt, isNull);
    });

    test('rejects malformed list response as protocol violation', () async {
      setResponse((_) async => assetResponse());

      await expectLater(
        adapter.listAssets('owner-1'),
        throwsA(
          isA<MediaStorageException>().having(
            (error) => error.code,
            'code',
            MediaStorageErrorCode.protocolViolation,
          ),
        ),
      );
    });
  });

  group('resolveAsset', () {
    test('sends owner and asset identifiers and resolves the local path',
        () async {
      setResponse((call) async {
        expect(call.method, MediaStorageChannelContract.resolveAsset);
        expect(
          call.arguments,
          <String, Object?>{
            MediaStorageChannelContract.protocolVersionKey:
                MediaStorageChannelContract.protocolVersion,
            MediaStorageChannelContract.ownerIdKey: 'owner-1',
            MediaStorageChannelContract.assetIdKey: 'asset-1',
          },
        );
        return <String, Object?>{
          ...assetResponse(),
          MediaStorageChannelContract.filePathKey:
              '/private/media/asset-1.jpg',
        };
      });

      final resolved = await adapter.resolveAsset('owner-1', 'asset-1');

      expect(resolved, isA<ResolvedMediaAsset>());
      expect(resolved.asset.assetId, 'asset-1');
      expect(resolved.filePath, '/private/media/asset-1.jpg');
    });

    test('maps ASSET_NOT_FOUND and preserves the native error code', () async {
      setResponse(
        (_) async => throw PlatformException(
          code: 'assetNotFound',
          message: 'Media asset was not found.',
        ),
      );

      await expectLater(
        adapter.resolveAsset('owner-1', 'missing'),
        throwsA(
          isA<MediaStorageException>()
              .having(
                (error) => error.code,
                'code',
                MediaStorageErrorCode.assetNotFound,
              )
              .having(
                (error) => error.platformCode,
                'platformCode',
                'assetNotFound',
              ),
        ),
      );
    });

    test('rejects malformed asset metadata as protocol violation', () async {
      setResponse(
        (_) async => <String, Object?>{
          ...assetResponse(),
          MediaStorageChannelContract.widthPxKey: '1920',
        },
      );

      await expectLater(
        adapter.resolveAsset('owner-1', 'asset-1'),
        throwsA(
          isA<MediaStorageException>().having(
            (error) => error.code,
            'code',
            MediaStorageErrorCode.protocolViolation,
          ),
        ),
      );
    });
  });

  group('deleteInactiveAsset', () {
    test('parses all five native deletion result flags', () async {
      setResponse((call) async {
        expect(call.method, MediaStorageChannelContract.deleteAsset);
        expect(
          call.arguments,
          <String, Object?>{
            MediaStorageChannelContract.protocolVersionKey:
                MediaStorageChannelContract.protocolVersion,
            MediaStorageChannelContract.ownerIdKey: 'owner-1',
            MediaStorageChannelContract.assetIdKey: 'asset-1',
          },
        );
        return <String, Object?>{
          MediaStorageChannelContract.assetDeletedKey: true,
          MediaStorageChannelContract.blobDeletedKey: false,
          MediaStorageChannelContract.blobStillReferencedKey: true,
          MediaStorageChannelContract.fileDeletedKey: false,
          MediaStorageChannelContract.filePendingRecoveryKey: false,
        };
      });

      final result = await adapter.deleteInactiveAsset('owner-1', 'asset-1');

      expect(result, isA<MediaAssetDeletionResult>());
      expect(result.assetDeleted, isTrue);
      expect(result.blobDeleted, isFalse);
      expect(result.blobStillReferenced, isTrue);
      expect(result.fileDeleted, isFalse);
      expect(result.filePendingRecovery, isFalse);
    });
  });

  group('runRecovery', () {
    Map<String, Object?> successfulRecoveryResponse({
      bool orphanCleanupSucceeded = true,
    }) {
      return <String, Object?>{
        MediaStorageChannelContract.allStepsSucceededKey:
            orphanCleanupSucceeded,
        MediaStorageChannelContract.writeSessionCleanupKey:
            <String, Object?>{
          MediaStorageChannelContract.succeededKey: true,
          MediaStorageChannelContract.failureKey: null,
          MediaStorageChannelContract.reportKey: <String, Object?>{
            MediaStorageChannelContract.incompleteStagingFilesDeletedKey: 2,
            MediaStorageChannelContract.incompleteSessionRowsDeletedKey: 2,
            MediaStorageChannelContract.committedStagingFilesDeletedKey: 1,
            MediaStorageChannelContract.incompleteSessionRowsRetainedKey: 0,
            MediaStorageChannelContract.failedCountKey: 0,
            MediaStorageChannelContract.isCleanKey: true,
          },
        },
        MediaStorageChannelContract.orphanBlobCleanupKey:
            <String, Object?>{
          MediaStorageChannelContract.succeededKey: orphanCleanupSucceeded,
          MediaStorageChannelContract.failureKey:
              orphanCleanupSucceeded ? null : 'stepFailed',
          MediaStorageChannelContract.reportKey: orphanCleanupSucceeded
              ? <String, Object?>{
                  MediaStorageChannelContract.deletedCountKey: 3,
                  MediaStorageChannelContract.retainedForAgeCountKey: 4,
                  MediaStorageChannelContract.registeredPreservedKey: 5,
                  MediaStorageChannelContract.failedCountKey: 0,
                }
              : null,
        },
        MediaStorageChannelContract.missingAssetMarkingKey:
            <String, Object?>{
          MediaStorageChannelContract.succeededKey: true,
          MediaStorageChannelContract.failureKey: null,
          MediaStorageChannelContract.reportKey: <String, Object?>{
            MediaStorageChannelContract.newlyMarkedCountKey: 1,
            MediaStorageChannelContract.alreadyMarkedCountKey: 2,
            MediaStorageChannelContract.totalMissingCountKey: 3,
          },
        },
        MediaStorageChannelContract.finalAuditKey:
            <String, Object?>{
          MediaStorageChannelContract.succeededKey: true,
          MediaStorageChannelContract.failureKey: null,
          MediaStorageChannelContract.reportKey: <String, Object?>{
            MediaStorageChannelContract.incompleteWritesWithStagingKey: 0,
            MediaStorageChannelContract.publishedBlobsNotRegisteredKey: 0,
            MediaStorageChannelContract.registeredAssetsWithMissingFileKey: 0,
            MediaStorageChannelContract.committedSessionsWithStagingKey: 0,
            MediaStorageChannelContract.isCleanKey: true,
          },
        },
      };
    }

    test('sends exact recovery envelope and parses all four reports',
        () async {
      setResponse((call) async {
        expect(call.method, MediaStorageChannelContract.runRecovery);
        expect(call.arguments, <String, Object?>{
          MediaStorageChannelContract.protocolVersionKey:
              MediaStorageChannelContract.protocolVersion,
          MediaStorageChannelContract.minimumOrphanBlobAgeMillisKey: 86400000,
        });
        return successfulRecoveryResponse();
      });

      final result = await adapter.runRecovery(
        minimumOrphanBlobAgeMillis: 86400000,
      );

      expect(result.allStepsSucceeded, isTrue);
      expect(result.writeSessionCleanup.succeeded, isTrue);
      expect(result.writeSessionCleanup.report!.incompleteStagingFilesDeleted, 2);
      expect(result.orphanBlobCleanup.report!.deletedCount, 3);
      expect(result.missingAssetMarking.report!.totalMissingCount, 3);
      expect(result.finalAudit.report!.isClean, isTrue);
    });

    test('parses stepFailed while preserving successful remaining steps',
        () async {
      setResponse((_) async =>
          successfulRecoveryResponse(orphanCleanupSucceeded: false));

      final result = await adapter.runRecovery(
        minimumOrphanBlobAgeMillis: 86400000,
      );

      expect(result.allStepsSucceeded, isFalse);
      expect(result.writeSessionCleanup.succeeded, isTrue);
      expect(result.orphanBlobCleanup.succeeded, isFalse);
      expect(result.orphanBlobCleanup.failure, 'stepFailed');
      expect(result.orphanBlobCleanup.report, isNull);
      expect(result.missingAssetMarking.succeeded, isTrue);
      expect(result.finalAudit.succeeded, isTrue);
    });

    test('rejects malformed recovery response as protocol violation',
        () async {
      final malformed = successfulRecoveryResponse();
      ((malformed[MediaStorageChannelContract.finalAuditKey]
                  as Map<String, Object?>)[MediaStorageChannelContract.reportKey]
              as Map<String, Object?>)
          .remove(MediaStorageChannelContract.isCleanKey);
      setResponse((_) async => malformed);

      await expectLater(
        adapter.runRecovery(minimumOrphanBlobAgeMillis: 86400000),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.protocolViolation,
        )),
      );
    });

    test('maps native Recovery platform errors', () async {
      setResponse((_) async => throw PlatformException(
            code: 'databaseUnavailable',
            message: 'Recovery database unavailable.',
          ));

      await expectLater(
        adapter.runRecovery(minimumOrphanBlobAgeMillis: 86400000),
        throwsA(isA<MediaStorageException>()
            .having((error) => error.code, 'code',
                MediaStorageErrorCode.databaseUnavailable)
            .having((error) => error.platformCode, 'platformCode',
                'databaseUnavailable')),
      );
    });
  });

  group('openAsset and closeAsset', () {
    const readHandle = 'opaque-read-handle';

    Map<String, Object?> validOpenResponse() => <String, Object?>{
          MediaStorageChannelContract.readHandleKey: readHandle,
          MediaStorageChannelContract.byteSizeKey: 2048,
          MediaStorageChannelContract.mimeTypeKey: 'image/jpeg',
        };

    test('openAsset sends protocol version, owner and asset and parses result',
        () async {
      setResponse((call) async {
        expect(call.method, MediaStorageChannelContract.openAsset);
        expect(call.arguments, <String, Object?>{
          MediaStorageChannelContract.protocolVersionKey:
              MediaStorageChannelContract.protocolVersion,
          MediaStorageChannelContract.ownerIdKey: 'owner-1',
          MediaStorageChannelContract.assetIdKey: 'asset-1',
        });
        return validOpenResponse();
      });

      final result = await adapter.openAsset('owner-1', 'asset-1');
      expect(result, isA<MediaReadHandle>());
      expect(result.handle, readHandle);
      expect(result.byteSize, 2048);
      expect(result.mimeType, 'image/jpeg');
    });

    test('openAsset rejects an extra response field', () async {
      setResponse((_) async => <String, Object?>{
            ...validOpenResponse(),
            'unexpected': true,
          });

      await expectLater(
        adapter.openAsset('owner-1', 'asset-1'),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.protocolViolation,
        )),
      );
    });

    test('openAsset rejects a missing response field', () async {
      setResponse((_) async => <String, Object?>{
            MediaStorageChannelContract.readHandleKey: readHandle,
            MediaStorageChannelContract.byteSizeKey: 2048,
          });

      await expectLater(
        adapter.openAsset('owner-1', 'asset-1'),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.protocolViolation,
        )),
      );
    });

    test('openAsset rejects a response field with the wrong type', () async {
      setResponse((_) async => <String, Object?>{
            MediaStorageChannelContract.readHandleKey: readHandle,
            MediaStorageChannelContract.byteSizeKey: '2048',
            MediaStorageChannelContract.mimeTypeKey: 'image/jpeg',
          });

      await expectLater(
        adapter.openAsset('owner-1', 'asset-1'),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.protocolViolation,
        )),
      );
    });

    test('openAsset maps busy at the native read-lease limit', () async {
      setResponse((_) async => throw PlatformException(
            code: 'busy',
            message: 'Read lease limit reached.',
          ));

      await expectLater(
        adapter.openAsset('owner-1', 'asset-1'),
        throwsA(isA<MediaStorageException>()
            .having((error) => error.code, 'code', MediaStorageErrorCode.busy)
            .having((error) => error.platformCode, 'platformCode', 'busy')),
      );
    });

    test('closeAsset sends protocol version and opaque read handle',
        () async {
      setResponse((call) async {
        expect(call.method, MediaStorageChannelContract.closeAsset);
        expect(call.arguments, <String, Object?>{
          MediaStorageChannelContract.protocolVersionKey:
              MediaStorageChannelContract.protocolVersion,
          MediaStorageChannelContract.readHandleKey: readHandle,
        });
        return null;
      });

      await expectLater(adapter.closeAsset(readHandle), completes);
    });

    test('closeAsset permits repeated close requests at the channel boundary',
        () async {
      var calls = 0;
      setResponse((call) async {
        calls++;
        expect(call.method, MediaStorageChannelContract.closeAsset);
        expect(call.arguments, <String, Object?>{
          MediaStorageChannelContract.protocolVersionKey:
              MediaStorageChannelContract.protocolVersion,
          MediaStorageChannelContract.readHandleKey: readHandle,
        });
        return null;
      });

      await adapter.closeAsset(readHandle);
      await adapter.closeAsset(readHandle);
      expect(calls, 2);
    });
  });

}
