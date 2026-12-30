package com.smartshopdisplay.smart_shop_display

import com.smartshopdisplay.smart_shop_display.storage.AndroidMediaStorageInfoProvider
import com.smartshopdisplay.smart_shop_display.storage.MediaCacheDatabase
import com.smartshopdisplay.smart_shop_display.storage.MediaFileStore
import com.smartshopdisplay.smart_shop_display.storage.MediaMetadataRepository
import com.smartshopdisplay.smart_shop_display.storage.MediaRecoveryAuditor
import com.smartshopdisplay.smart_shop_display.storage.MediaRecoveryCleaner
import com.smartshopdisplay.smart_shop_display.storage.MediaRecoveryCoordinator
import com.smartshopdisplay.smart_shop_display.storage.MediaOrphanBlobCleaner
import com.smartshopdisplay.smart_shop_display.storage.MediaAssetMissingBlobMarker
import com.smartshopdisplay.smart_shop_display.storage.MediaStorageChannelContract
import com.smartshopdisplay.smart_shop_display.storage.MediaStorageMethodHandler
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

class MainActivity : FlutterActivity() {
    private var mediaCacheDatabase: MediaCacheDatabase? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val taskQueue = flutterEngine.dartExecutor.binaryMessenger.makeBackgroundTaskQueue()
        val database = MediaCacheDatabase(applicationContext)
        mediaCacheDatabase = database
        val fileStore = MediaFileStore(filesDir)
        val metadataRepository = MediaMetadataRepository(database)
        val recoveryCoordinator = MediaRecoveryCoordinator(
            cleanWriteSessions = { MediaRecoveryCleaner(database, filesDir).clean() },
            cleanOrphanBlobs = { age -> MediaOrphanBlobCleaner(database, filesDir).clean(age) },
            markMissingAssets = { MediaAssetMissingBlobMarker(database, filesDir).markMissingBlobAssets() },
            runFinalAudit = { MediaRecoveryAuditor(database, filesDir).audit() },
        )
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MediaStorageChannelContract.CHANNEL_NAME,
            StandardMethodCodec.INSTANCE,
            taskQueue,
        ).setMethodCallHandler(
            MediaStorageMethodHandler(
                storageInfoProvider = AndroidMediaStorageInfoProvider(filesDir),
                mediaFileStore = fileStore,
                metadataRepository = metadataRepository,
                recoveryRunner = { age ->
                    MediaRecoveryCoordinator.toWireMap(recoveryCoordinator.run(age))
                },
            )
        )
    }

    override fun onDestroy() {
        mediaCacheDatabase?.close()
        mediaCacheDatabase = null
        super.onDestroy()
    }
}
