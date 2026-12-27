package com.example.vanta_studio

import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var type = ""
    private val allowed = mapOf(
        "video" to listOf("mp4", "mov", "mkv", "webm"),
        "image" to listOf("png", "jpg", "jpeg", "webp", "gif"),
        "audio" to listOf("mp3", "wav", "aac", "m4a"))

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "vanta/media")
            .setMethodCallHandler { call, result ->
                if (call.method != "pick") result.notImplemented()
                else if (pending != null) result.error("busy", "Picker already open", null)
                else {
                    type = call.arguments as String
                    pending = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("$type/*")
                    startActivityForResult(intent, 41)
                }
            }
    }

    override fun onActivityResult(request: Int, code: Int, data: Intent?) {
        super.onActivityResult(request, code, data)
        if (request != 41) return
        val result = pending ?: return
        val uri = data?.data
        if (code != RESULT_OK || uri == null) {
            pending = null
            result.success(null)
            return
        }
        thread {
            try {
                val item = copy(uri)
                runOnUiThread { pending = null; result.success(item) }
            } catch (e: Exception) {
                runOnUiThread { pending = null; result.error("import", e.message, null) }
            }
        }
    }

    // Copies the picked content:// file into app storage, so it survives restarts.
    private fun copy(uri: Uri): Map<String, Any?> {
        var name = "file"
        contentResolver.query(uri, null, null, null, null)?.use {
            val i = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            if (i >= 0 && it.moveToFirst()) name = it.getString(i) ?: name
        }
        val ext = name.substringAfterLast('.', "").lowercase()
        require(ext in allowed.getValue(type)) { "Unsupported file type: $name" }
        val dir = File(filesDir, "media").apply { mkdirs() }
        val file = File(dir, "${System.currentTimeMillis()}.$ext")
        try {
            contentResolver.openInputStream(uri)!!.use { input ->
                file.outputStream().use { input.copyTo(it) }
            }
        } catch (e: Exception) {
            file.delete()
            throw e
        }
        var thumb: String? = null
        var ms = 0L
        if (type != "image") {
            val r = MediaMetadataRetriever()
            try {
                r.setDataSource(file.path)
                ms = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLong() ?: 0L
                if (type == "video") r.getFrameAtTime(0)?.let { frame ->
                    val small = Bitmap.createScaledBitmap(
                        frame, 320, maxOf(1, 320 * frame.height / frame.width), true)
                    val out = File(dir, "${file.nameWithoutExtension}_thumb.jpg")
                    out.outputStream().use { small.compress(Bitmap.CompressFormat.JPEG, 85, it) }
                    thumb = out.path
                }
            } catch (_: Exception) {
                // No thumbnail or duration for this codec; the file is still imported.
            } finally {
                r.release()
            }
        }
        return mapOf("type" to type, "name" to name, "path" to file.path,
            "thumb" to thumb, "ms" to ms)
    }
}
