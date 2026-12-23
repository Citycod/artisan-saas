package com.example.artisan_quote

import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID

class MainActivity : FlutterActivity() {
    private val channelName = "artisan_quote/shared_input"
    private val maxBytes = 15L * 1024L * 1024L
    private var channel: MethodChannel? = null
    private var pending: Map<String, String>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel?.setMethodCallHandler { call, result ->
            if (call.method == "getInitialSharedFile") {
                result.success(pending)
                pending = null
            } else {
                result.notImplemented()
            }
        }
        receive(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        receive(intent)
    }

    private fun receive(incoming: Intent?) {
        if (incoming?.action != Intent.ACTION_SEND) return
        val uri = (incoming.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            ?: incoming.clipData?.getItemAt(0)?.uri) ?: return
        val type = incoming.type ?: contentResolver.getType(uri) ?: ""
        // Avoid reprocessing the same share after an activity recreation.
        setIntent(Intent(Intent.ACTION_MAIN))
        Thread {
            val message = try {
                val extension = extensionFor(uri, type)
                if (extension == null) {
                    mapOf("error" to "This audio or image format is not supported.")
                } else {
                    val directory = File(cacheDir, "shared-input").apply { mkdirs() }
                    val target = File(directory, "${UUID.randomUUID()}.$extension")
                    try {
                        contentResolver.openInputStream(uri)?.use { source ->
                            target.outputStream().use { output ->
                                val buffer = ByteArray(8192)
                                var count = 0L
                                while (true) {
                                    val read = source.read(buffer)
                                    if (read < 0) break
                                    count += read
                                    if (count > maxBytes) throw IllegalArgumentException("too large")
                                    output.write(buffer, 0, read)
                                }
                            }
                        } ?: throw IllegalArgumentException("cannot open")
                        mapOf("path" to target.absolutePath,
                            "kind" to if (extension in setOf("jpg", "jpeg", "png", "webp")) "image" else "audio")
                    } catch (_: Exception) {
                        target.delete()
                        mapOf("error" to "Could not read the shared file. Check that it is under 15 MB.")
                    }
                }
            } catch (_: Exception) {
                mapOf("error" to "Could not read the shared file.")
            }
            Handler(Looper.getMainLooper()).post {
                pending = message
                channel?.invokeMethod("sharedFile", message)
            }
        }.start()
    }

    private fun extensionFor(uri: Uri, type: String): String? {
        val supported = setOf("jpg", "jpeg", "png", "webp", "ogg", "opus", "m4a", "mp3", "wav", "aac")
        val name = try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor: Cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
        } catch (_: Exception) { null }
        val suffix = name?.substringAfterLast('.', "")?.lowercase()
        if (suffix in supported) return suffix
        return when (type.lowercase()) {
            "image/jpeg" -> "jpg"
            "image/png" -> "png"
            "image/webp" -> "webp"
            "audio/ogg", "application/ogg" -> "ogg"
            "audio/opus" -> "opus"
            "audio/mp4", "audio/m4a", "audio/x-m4a" -> "m4a"
            "audio/mpeg", "audio/mp3" -> "mp3"
            "audio/wav", "audio/x-wav" -> "wav"
            "audio/aac" -> "aac"
            else -> null
        }
    }
}
