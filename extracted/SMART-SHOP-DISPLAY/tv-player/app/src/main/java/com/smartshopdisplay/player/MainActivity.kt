package com.smartshopdisplay.player

import android.app.Activity
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.media3.common.MediaItem as PlayerMediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.PlayerView
import java.io.File

/** Full-screen signage player. It reads only the active, locally cached playlist. */
class MainActivity : Activity() {
    private val handler = Handler(Looper.getMainLooper())
    private var player: ExoPlayer? = null
    private lateinit var root: FrameLayout
    private lateinit var videoView: PlayerView
    private lateinit var imageView: ImageView
    private lateinit var titleView: TextView
    private lateinit var priceView: TextView
    private var playlist: DisplayPlaylist? = null
    private var index = 0
    private val advance = Runnable { showNext() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or View.SYSTEM_UI_FLAG_LAYOUT_STABLE)
        buildScreen()
        playlist = LocalPlaylistStore.load(filesDir)
        if (playlist == null) showMessage("SMART SHOP DISPLAY", "ضع active-playlist.json والوسائط المحلية داخل مساحة التطبيق لبدء العرض")
        else showCurrent()
    }

    private fun buildScreen() {
        root = FrameLayout(this).apply { setBackgroundColor(0xFF101418.toInt()) }
        imageView = ImageView(this).apply { scaleType = ImageView.ScaleType.FIT_CENTER; visibility = View.GONE }
        videoView = PlayerView(this).apply { useController = false; visibility = View.GONE }
        root.addView(imageView, FrameLayout.LayoutParams(-1, -1))
        root.addView(videoView, FrameLayout.LayoutParams(-1, -1))
        val overlay = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; setPadding(36, 18, 36, 18)
            setBackgroundColor(0xB9000000.toInt())
        }
        titleView = TextView(this).apply { textSize = 26f; setTextColor(0xFFFFFFFF.toInt()) }
        priceView = TextView(this).apply { textSize = 22f; setTextColor(0xFFFFD54F.toInt()) }
        overlay.addView(titleView); overlay.addView(priceView)
        root.addView(overlay, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM))
        setContentView(root)
    }

    private fun showMessage(title: String, message: String) {
        titleView.text = title; priceView.text = message
        imageView.visibility = View.GONE; videoView.visibility = View.GONE
    }

    private fun showCurrent() {
        val list = playlist ?: return
        handler.removeCallbacks(advance)
        if (index !in list.items.indices) index = 0
        val item = list.items[index]
        titleView.text = item.title
        priceView.text = when {
            item.promoPrice != null && item.price != null -> "${item.promoPrice} MAD  |  قبل التخفيض ${item.price} MAD"
            item.price != null -> "${item.price} MAD"
            else -> ""
        }
        if (item.type == "video") playVideo(item) else showImageOrText(item)
    }

    private fun showImageOrText(item: DisplayItem) {
        player?.pause()
        videoView.visibility = View.GONE
        val file = resolveLocalFile(item.mediaUrl)
        val bitmap = if (file != null && file.isFile) BitmapFactory.decodeFile(file.absolutePath) else null
        if (bitmap != null) {
            imageView.setImageBitmap(bitmap); imageView.visibility = View.VISIBLE
        } else {
            imageView.visibility = View.GONE
            if (item.type == "image" || item.type == "product") priceView.text = "${priceView.text}\nالصورة غير متوفرة محلياً"
        }
        handler.postDelayed(advance, item.durationSeconds * 1000L)
    }

    private fun playVideo(item: DisplayItem) {
        val file = resolveLocalFile(item.mediaUrl)
        if (file == null || !file.isFile) {
            showMessage(item.title, "ملف الفيديو غير متوفر محلياً")
            handler.postDelayed(advance, item.durationSeconds * 1000L)
            return
        }
        imageView.visibility = View.GONE
        videoView.visibility = View.VISIBLE
        if (player == null) {
            player = ExoPlayer.Builder(this).build().also { exo ->
                videoView.player = exo
                exo.repeatMode = Player.REPEAT_MODE_OFF
                exo.addListener(object : Player.Listener {
                    override fun onPlaybackStateChanged(playbackState: Int) {
                        if (playbackState == Player.STATE_ENDED) showNext()
                    }
                })
            }
        }
        player?.setMediaItem(PlayerMediaItem.fromUri(Uri.fromFile(file)))
        player?.prepare(); player?.play()
        handler.postDelayed(advance, item.durationSeconds * 1000L)
    }

    private fun resolveLocalFile(value: String?): File? {
        if (value.isNullOrBlank()) return null
        val raw = if (value.startsWith("file://")) Uri.parse(value).path else value
        val file = File(raw ?: return null)
        return if (file.isAbsolute) file else File(filesDir, file.path)
    }

    private fun showNext() {
        handler.removeCallbacks(advance)
        val list = playlist ?: return
        index = (index + 1) % list.items.size
        showCurrent()
    }

    override fun onStop() { super.onStop(); handler.removeCallbacks(advance); player?.pause() }
    override fun onStart() { super.onStart(); if (playlist != null) showCurrent() }
    override fun onDestroy() { handler.removeCallbacksAndMessages(null); player?.release(); player = null; super.onDestroy() }
}
