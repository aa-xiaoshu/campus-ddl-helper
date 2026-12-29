package io.github.aaxiaoshu.campus_ddl

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import android.webkit.CookieManager
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    private val cookieChannel = "io.github.aaxiaoshu.campus_ddl/cookies"
    private val attachmentChannel = "io.github.aaxiaoshu.campus_ddl/attachments"
    private val pickFileRequestCode = 9412

    private var pendingPickResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, cookieChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getCookies" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.success("")
                        } else {
                            val mgr = CookieManager.getInstance()
                            mgr.flush()
                            result.success(mgr.getCookie(url) ?: "")
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, attachmentChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickFile" -> {
                        if (pendingPickResult != null) {
                            result.error("BUSY", "文件选择器已打开", null)
                            return@setMethodCallHandler
                        }
                        pendingPickResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }
                        try {
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, pickFileRequestCode)
                        } catch (e: Exception) {
                            pendingPickResult = null
                            result.error("PICK_FAILED", e.message ?: "无法打开系统文件选择器", null)
                        }
                    }
                    "openFile" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_PATH", "附件路径为空", null)
                            return@setMethodCallHandler
                        }
                        openLocalAttachment(path, result)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == pickFileRequestCode) {
            val callback = pendingPickResult
            pendingPickResult = null
            if (callback == null) return

            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                callback.success(null)
                return
            }

            try {
                val uri = data.data!!
                val displayName = resolveDisplayName(uri)
                val safeName = displayName.replace(Regex("""[\\/:*?"<>|]"""), "_")
                val dir = File(filesDir, "attachments")
                if (!dir.exists()) dir.mkdirs()
                val dest = File(dir, "${System.currentTimeMillis()}_$safeName")

                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(dest).use { output ->
                        input.copyTo(output)
                    }
                } ?: throw IllegalStateException("无法读取所选文件内容")

                callback.success(
                    mapOf(
                        "path" to dest.absolutePath,
                        "name" to displayName,
                    )
                )
            } catch (e: Exception) {
                callback.error("COPY_FAILED", e.message ?: "导入文件失败", null)
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun resolveDisplayName(uri: Uri): String {
        try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) {
                        val name = cursor.getString(idx)
                        if (!name.isNullOrBlank()) return name
                    }
                }
            }
        } catch (_: Exception) {
        }
        val last = uri.lastPathSegment?.substringAfterLast('/')
        return if (!last.isNullOrBlank()) last else "附件_${System.currentTimeMillis()}"
    }

    private fun openLocalAttachment(path: String, result: MethodChannel.Result) {
        try {
            val file = File(path)
            if (!file.exists()) {
                result.error("NOT_FOUND", "附件文件不存在或已被清理", null)
                return
            }
            val authority = "${applicationContext.packageName}.attachment.fileprovider"
            val contentUri = FileProvider.getUriForFile(this, authority, file)
            val mimeType = resolveMimeType(file.name)

            val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, mimeType)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            try {
                startActivity(viewIntent)
            } catch (_: Exception) {
                val chooser = Intent.createChooser(viewIntent, "选择应用打开附件")
                chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(chooser)
            }
            result.success(true)
        } catch (e: Exception) {
            result.error("OPEN_FAILED", e.message ?: "未找到可打开该文件的应用", null)
        }
    }

    private fun resolveMimeType(fileName: String): String {
        val ext = fileName.substringAfterLast('.', "").lowercase()
        return when (ext) {
            "pdf" -> "application/pdf"
            "doc" -> "application/msword"
            "docx" -> "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            "xls" -> "application/vnd.ms-excel"
            "xlsx" -> "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            "ppt" -> "application/vnd.ms-powerpoint"
            "pptx" -> "application/vnd.openxmlformats-officedocument.presentationml.presentation"
            "txt", "md", "csv", "log" -> "text/plain"
            "jpg", "jpeg" -> "image/jpeg"
            "png" -> "image/png"
            "webp" -> "image/webp"
            "zip" -> "application/zip"
            else -> MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "*/*"
        }
    }
}
