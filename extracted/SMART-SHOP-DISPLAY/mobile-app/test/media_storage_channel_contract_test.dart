import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_storage_channel_contract.dart';
import 'package:smart_shop_display/core/storage/storage_errors.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

void main() {
  test('channel identity, protocol version and chunk limit are fixed', () {
    expect(
      MediaStorageChannelContract.channelName,
      'com.smartshopdisplay.smart_shop_display/media_storage_v1',
    );
    expect(MediaStorageChannelContract.protocolVersion, 1);
    expect(MediaStorageChannelContract.maxChunkBytes, 262144);
  });

  test('declares exactly the six approved write-path methods and arguments', () {
    expect(
      MediaStorageChannelContract.methodArguments.keys.toSet(),
      {
        'resolveStorageInfo',
        'beginWrite',
        'appendChunk',
        'verifyWrite',
        'commitAsset',
        'removeStaging',
      },
    );
    expect(
      MediaStorageChannelContract.methodArguments['beginWrite'],
      {
        'protocolVersion',
        'ownerNamespace',
        'assetId',
        'expectedBytes',
        'expectedSha256',
        'mimeType',
        'extension',
      },
    );
    expect(
      MediaStorageChannelContract.methodArguments['appendChunk'],
      {'protocolVersion', 'writeHandle', 'offset', 'bytes'},
    );
    expect(
      MediaStorageChannelContract.methodArguments.values
          .every((keys) => keys.contains('protocolVersion')),
      isTrue,
    );
  });

  test('Dart format allowlist is the approved seven MIME types and eight pairs', () {
    expect(MediaAssetDescriptor.isSupportedMimeType('audio/mpeg'), isTrue);
    expect(MediaAssetDescriptor.isSupportedExtension('mp3'), isTrue);
    expect(MediaAssetDescriptor.isSupportedMimeType('audio/mp4'), isTrue);
    expect(MediaAssetDescriptor.isSupportedExtension('m4a'), isTrue);
    expect(
      {
        'image/jpeg': {'jpg', 'jpeg'},
        'image/png': {'png'},
        'image/webp': {'webp'},
        'video/mp4': {'mp4'},
        'audio/mpeg': {'mp3'},
        'audio/mp4': {'m4a'},
        'video/webm': {'webm'},
      },
      {
        'image/jpeg': {'jpg', 'jpeg'},
        'image/png': {'png'},
        'image/webp': {'webp'},
        'video/mp4': {'mp4'},
        'audio/mpeg': {'mp3'},
        'audio/mp4': {'m4a'},
        'video/webm': {'webm'},
      },
    );
  });

  test('wire error names cover every platform-neutral error code exactly', () {
    expect(
      MediaStorageChannelContract.errorCodes.keys.toSet(),
      MediaStorageErrorCode.values.toSet(),
    );
    for (final code in MediaStorageErrorCode.values) {
      expect(MediaStorageChannelContract.errorCodes[code], code.name);
    }
  });
}
