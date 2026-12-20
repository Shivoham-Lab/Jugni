package com.shivohamlabs.jugni

import android.app.Activity
import android.content.Intent
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.ArrayDeque
import kotlin.concurrent.thread

class MusicFolders(private val activity: Activity) : MethodChannel.MethodCallHandler {
    companion object { const val PICK = 0x4a47 }
    private val resolver = activity.contentResolver
    private var pending: MethodChannel.Result? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "pick") {
            if (pending != null) return result.error("busy", "Folder picker already open", null)
            pending = result
            try {
                activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                        Intent.FLAG_GRANT_PREFIX_URI_PERMISSION), PICK)
            } catch (e: Exception) {
                pending = null
                result.error("picker", e.message, null)
            }
            return
        }
        thread {
            try {
                val uri = Uri.parse(call.arguments as String)
                val value: Any? = when (call.method) {
                    "list" -> list(uri)
                    "tags" -> tags(uri)
                    "release" -> resolver.releasePersistableUriPermission(uri,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION).let { null }
                    "stage" -> {
                        val file = File.createTempFile("jugni-eq-", ".audio", activity.cacheDir)
                        try {
                            checkNotNull(resolver.openInputStream(uri)).use { input ->
                                file.outputStream().use { input.copyTo(it) }
                            }
                            file.path
                        } catch (e: Exception) {
                            file.delete()
                            throw e
                        }
                    }
                    else -> return@thread activity.runOnUiThread { result.notImplemented() }
                }
                activity.runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                activity.runOnUiThread { result.error("folder", e.message, null) }
            }
        }
    }

    fun picked(code: Int, intent: Intent?) {
        val result = pending ?: return
        pending = null
        val uri = intent?.data
        if (code != Activity.RESULT_OK || uri == null) return result.success(null)
        try {
            resolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            result.success(uri.toString())
        } catch (e: SecurityException) {
            result.error("grant", "Could not keep access. Choose a local music folder.", null)
        }
    }

    private fun list(tree: Uri): List<Map<String, Any?>> {
        val columns = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME,
            Document.COLUMN_MIME_TYPE, Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED)
        val root = DocumentsContract.getTreeDocumentId(tree)
        val pendingDirs = ArrayDeque<Pair<String, String>>()
        pendingDirs.add(root to root.substringAfter(':').substringAfterLast('/'))
        val seen = mutableSetOf<String>()
        val files = mutableListOf<Map<String, Any?>>()
        while (pendingDirs.isNotEmpty()) {
            val (parent, folder) = pendingDirs.removeFirst()
            if (!seen.add(parent)) continue
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parent)
            checkNotNull(resolver.query(children, columns, null, null, null)).use { cursor ->
                while (cursor.moveToNext()) {
                    val id = cursor.getString(0) ?: continue
                    val name = cursor.getString(1) ?: continue
                    val mime = cursor.getString(2).orEmpty()
                    if (mime == Document.MIME_TYPE_DIR) {
                        pendingDirs.add(id to "$folder/$name")
                    } else if (cursor.isNull(3) || cursor.getLong(3) > 0) {
                        files.add(mapOf(
                            "path" to DocumentsContract.buildDocumentUriUsingTree(tree, id).toString(),
                            "document" to "${tree.authority}:$id",
                            "display" to "$folder/$name", "mime" to mime,
                            "size" to cursor.getLong(3), "modified" to cursor.getLong(4)
                        ))
                    }
                }
            }
        }
        return files
    }

    private fun tags(uri: Uri): Map<String, Any> {
        val info = mutableMapOf<String, Any>()
        val reader = MediaMetadataRetriever()
        try {
            reader.setDataSource(activity, uri)
            for ((key, code) in mapOf(
                "title" to MediaMetadataRetriever.METADATA_KEY_TITLE,
                "artist" to MediaMetadataRetriever.METADATA_KEY_ARTIST,
                "album" to MediaMetadataRetriever.METADATA_KEY_ALBUM,
                "genre" to MediaMetadataRetriever.METADATA_KEY_GENRE,
                "track" to MediaMetadataRetriever.METADATA_KEY_CD_TRACK_NUMBER
            )) reader.extractMetadata(code)?.trim()?.takeIf { it.isNotEmpty() }?.let { info[key] = it }
            reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
                ?.let { info["length"] = it / 1000 }
        } finally {
            reader.release()
        }
        return info
    }
}
