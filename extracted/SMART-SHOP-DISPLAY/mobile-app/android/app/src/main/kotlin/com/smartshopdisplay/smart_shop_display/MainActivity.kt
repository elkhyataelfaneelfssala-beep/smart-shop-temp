package com.smartshopdisplay.smart_shop_display

import com.smartshopdisplay.smart_shop_display.storage.AndroidMediaStorageInfoProvider
import com.smartshopdisplay.smart_shop_display.storage.MediaCacheDatabase
import com.smartshopdisplay.smart_shop_display.storage.MediaFileStore
import com.smartshopdisplay.smart_shop_display.storage.MediaMetadataRepository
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
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MediaStorageChannelContract.CHANNEL_NAME,
            StandardMethodCodec.INSTANCE,
            taskQueue,
        ).setMethodCallHandler(
            MediaStorageMethodHandler(
                AndroidMediaStorageInfoProvider(filesDir),
                MediaFileStore(filesDir),
                MediaMetadataRepository(database),
            )
        )
    }

    override fun onDestroy() {
        mediaCacheDatabase?.close()
        mediaCacheDatabase = null
        super.onDestroy()
    }
}
