package com.smartshopdisplay.player

import org.json.JSONObject
import java.io.File

/** Local-first playlist contract. mediaUrl must resolve to a local file for offline playback. */
data class DisplayItem(
    val id: String,
    val type: String,
    val durationSeconds: Int,
    val title: String = "",
    val mediaUrl: String? = null,
    val price: Double? = null,
    val promoPrice: Double? = null
)

data class DisplayPlaylist(
    val schemaVersion: Int,
    val shopId: String,
    val screenId: String,
    val revision: Long,
    val items: List<DisplayItem>
) {
    companion object {
        fun parse(json: String): DisplayPlaylist {
            val root = JSONObject(json)
            require(root.optInt("schemaVersion") == 1) { "Unsupported playlist schema" }
            val array = root.getJSONArray("items")
            val items = (0 until array.length()).map { index ->
                val item = array.getJSONObject(index)
                val type = item.getString("type")
                require(type in setOf("product", "image", "video", "announcement")) { "Unsupported item type: $type" }
                val duration = item.getInt("durationSeconds")
                require(duration in 1..3600) { "Invalid item duration" }
                DisplayItem(
                    id = item.getString("id"), type = type, durationSeconds = duration,
                    title = item.optString("title", ""),
                    mediaUrl = item.optString("mediaUrl").takeIf { it.isNotBlank() },
                    price = if (item.has("price")) item.getDouble("price") else null,
                    promoPrice = if (item.has("promoPrice")) item.getDouble("promoPrice") else null
                )
            }
            require(items.isNotEmpty()) { "Playlist must contain at least one item" }
            return DisplayPlaylist(1, root.getString("shopId"), root.getString("screenId"), root.getLong("revision"), items)
        }
    }
}

object LocalPlaylistStore {
    private const val ACTIVE_FILE = "active-playlist.json"
    fun load(filesDir: File): DisplayPlaylist? = runCatching {
        val file = File(filesDir, ACTIVE_FILE)
        if (!file.isFile) null else DisplayPlaylist.parse(file.readText())
    }.getOrNull()

    /** Validate a candidate before atomically replacing the active file. */
    fun activate(filesDir: File, candidateJson: String): DisplayPlaylist {
        val candidate = DisplayPlaylist.parse(candidateJson)
        val active = load(filesDir)
        require(active == null || candidate.revision > active.revision) { "Playlist revision must increase" }
        val temp = File(filesDir, "$ACTIVE_FILE.tmp")
        temp.writeText(candidateJson)
        val target = File(filesDir, ACTIVE_FILE)
        if (!temp.renameTo(target)) {
            temp.delete()
            error("Could not atomically activate playlist")
        }
        return candidate
    }
}
