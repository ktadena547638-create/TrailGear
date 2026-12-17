package ph.trailgear.app

import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    private val csvChannel = "ph.trailgear.app/csv_export"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, csvChannel)
            .setMethodCallHandler { call, result ->
                val fileName = call.argument<String>("fileName")?.trim().orEmpty()
                val content = call.argument<String>("content").orEmpty()
                if (fileName.isEmpty() || content.isEmpty()) {
                    result.error(
                        "INVALID_CSV",
                        "Cannot export an empty CSV report or filename.",
                        null,
                    )
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "saveCsvToDownloads" -> {
                        try {
                            val saved = writeCsvToDownloads(fileName, content)
                            result.success(saved)
                        } catch (e: Exception) {
                            result.error(
                                "CSV_SAVE_FAILED",
                                e.localizedMessage ?: "Failed to save CSV file.",
                                null,
                            )
                        }
                    }
                    "shareCsv" -> {
                        try {
                            val saved = writeCsvToDownloads(fileName, content)
                            val uriString = saved["uri"] as? String
                            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                                if (uriString != null) {
                                    type = "text/csv"
                                    putExtra(Intent.EXTRA_STREAM, Uri.parse(uriString))
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                } else {
                                    type = "text/plain"
                                    putExtra(Intent.EXTRA_TEXT, content)
                                }
                                putExtra(Intent.EXTRA_SUBJECT, fileName)
                            }
                            startActivity(Intent.createChooser(shareIntent, "Share $fileName"))
                            result.success(saved)
                        } catch (e: Exception) {
                            result.error(
                                "CSV_SHARE_FAILED",
                                e.localizedMessage ?: "Failed to open share sheet.",
                                null,
                            )
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun writeCsvToDownloads(fileName: String, content: String): Map<String, Any?> {
        val bytes = content.toByteArray(Charsets.UTF_8)
        if (bytes.isEmpty()) {
            throw IOException("CSV content is 0 bytes.")
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = applicationContext.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, "text/csv")
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IOException("Could not create file in Downloads.")
            try {
                resolver.openOutputStream(uri)?.use { out ->
                    out.write(bytes)
                    out.flush()
                } ?: throw IOException("Could not open Downloads output stream.")

                val doneValues = ContentValues().apply {
                    put(MediaStore.Downloads.IS_PENDING, 0)
                }
                resolver.update(uri, doneValues, null, null)

                val verifiedSize = resolver.openAssetFileDescriptor(uri, "r")?.use { it.length } ?: -1L
                if (verifiedSize <= 0L) {
                    throw IOException("Saved file verification failed (0 bytes).")
                }
                return mapOf(
                    "fileName" to fileName,
                    "location" to "Downloads/$fileName",
                    "uri" to uri.toString(),
                    "bytes" to verifiedSize,
                )
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
        }

        @Suppress("DEPRECATION")
        val downloadsDir = Environment.getExternalStoragePublicDirectory(
            Environment.DIRECTORY_DOWNLOADS,
        )
        if (!downloadsDir.exists() && !downloadsDir.mkdirs()) {
            throw IOException("Could not access Downloads directory.")
        }
        val target = File(downloadsDir, fileName)
        target.writeBytes(bytes)
        if (!target.exists() || target.length() <= 0L) {
            throw IOException("Saved file verification failed (0 bytes).")
        }
        return mapOf(
            "fileName" to fileName,
            "location" to target.absolutePath,
            "uri" to null,
            "bytes" to target.length(),
        )
    }
}
