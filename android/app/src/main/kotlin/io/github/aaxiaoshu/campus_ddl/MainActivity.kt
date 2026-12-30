package io.github.aaxiaoshu.campus_ddl

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.provider.Settings
import android.webkit.CookieManager
import android.webkit.MimeTypeMap
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    private val cookieChannelName = "io.github.aaxiaoshu.campus_ddl/cookies"
    private val attachmentChannelName = "io.github.aaxiaoshu.campus_ddl/attachments"
    private val shareChannelName = "io.github.aaxiaoshu.campus_ddl/share_intake"
    private val reminderChannelName = "io.github.aaxiaoshu.campus_ddl/reminders"

    private val pickFileRequestCode = 9412
    private val notificationPermRequestCode = 9413

    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingPermResult: MethodChannel.Result? = null
    private var shareChannel: MethodChannel? = null
    private var pendingInitialShare: Map<String, String>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        extractSharePayload(intent)?.let { pendingInitialShare = it }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val payload = extractSharePayload(intent) ?: return
        if (shareChannel != null) {
            shareChannel?.invokeMethod("onShareReceived", payload)
        } else {
            pendingInitialShare = payload
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, cookieChannelName)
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

        MethodChannel(messenger, attachmentChannelName)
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

        shareChannel = MethodChannel(messenger, shareChannelName).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialShare" -> {
                        val payload = pendingInitialShare
                        pendingInitialShare = null
                        result.success(payload)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        MethodChannel(messenger, reminderChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "syncReminders" -> {
                        @Suppress("UNCHECKED_CAST")
                        val list = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
                        val count = DdlReminderScheduler.syncReminders(this, list)
                        result.success(count)
                    }
                    "scheduleTestReminder" -> {
                        val delay = call.argument<Int>("delaySeconds") ?: 5
                        DdlReminderScheduler.scheduleTestReminder(this, delay)
                        result.success(true)
                    }
                    "getStatus" -> {
                        result.success(DdlReminderScheduler.getSelfCheckStatus(this))
                    }
                    "requestNotificationPermission" -> {
                        requestNotificationPermission(result)
                    }
                    "openNotificationSettings" -> {
                        openNotificationSettings()
                        result.success(true)
                    }
                    "openExactAlarmSettings" -> {
                        openExactAlarmSettings()
                        result.success(true)
                    }
                    "openBatterySettings" -> {
                        openBatterySettings()
                        result.success(true)
                    }
                    "openAppDetailsSettings" -> {
                        openAppDetailsSettings()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun extractSharePayload(intent: Intent?): Map<String, String>? {
        if (intent == null || intent.action != Intent.ACTION_SEND) return null
        val type = intent.type ?: return null

        if (type.startsWith("text/")) {
            val text = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim().orEmpty()
            val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)?.trim().orEmpty()
            val combined = when {
                subject.isNotEmpty() && text.isNotEmpty() && !text.contains(subject) -> "$subject\n$text"
                text.isNotEmpty() -> text
                else -> subject
            }
            if (combined.isEmpty()) return null
            return mapOf("type" to "text", "text" to combined)
        }

        if (type.startsWith("image/")) {
            @Suppress("DEPRECATION")
            val uri: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            if (uri == null) return null
            val copied = copySharedImageToCache(uri, type) ?: return null
            return mapOf("type" to "image", "path" to copied.absolutePath)
        }

        return null
    }

    private fun copySharedImageToCache(uri: Uri, mimeType: String): File? {
        return try {
            val dir = File(cacheDir, "shared_intake")
            if (!dir.exists()) dir.mkdirs()
            val ext = when {
                mimeType.contains("png") -> ".png"
                mimeType.contains("webp") -> ".webp"
                else -> ".jpg"
            }
            val dest = File(dir, "share_${System.currentTimeMillis()}$ext")
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(dest).use { output ->
                    input.copyTo(output)
                }
            } ?: return null
            dest
        } catch (_: Exception) {
            null
        }
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        val granted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.POST_NOTIFICATIONS
        ) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            result.success(true)
            return
        }
        pendingPermResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            notificationPermRequestCode
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (requestCode == notificationPermRequestCode) {
            val cb = pendingPermResult
            pendingPermResult = null
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            cb?.success(granted)
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private fun openNotificationSettings() {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            }
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:$packageName")
            }
        }
        try {
            startActivity(intent)
        } catch (_: Exception) {
            openAppDetailsSettings()
        }
    }

    private fun openExactAlarmSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                    data = Uri.parse("package:$packageName")
                }
                startActivity(intent)
                return
            } catch (_: Exception) {
            }
        }
        openAppDetailsSettings()
    }

    private fun openBatterySettings() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                return
            }
        } catch (_: Exception) {
        }
        openAppDetailsSettings()
    }

    private fun openAppDetailsSettings() {
        try {
            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:$packageName")
            }
            startActivity(intent)
        } catch (_: Exception) {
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
