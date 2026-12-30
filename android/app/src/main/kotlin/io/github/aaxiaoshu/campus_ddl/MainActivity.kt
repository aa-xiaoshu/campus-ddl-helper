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

    private val allowedImageExtensions = setOf(
        "jpg",
        "jpeg",
        "png",
        "webp",
        "gif",
        "bmp",
        "heic",
        "heif",
    )

    private val documentExtensions = setOf("pdf", "docx", "doc")
    private val maxSharedDocumentBytes = 50L * 1024 * 1024
    private val maxSharedImages = 9

    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingPermResult: MethodChannel.Result? = null
    private var shareChannel: MethodChannel? = null
    private var pendingInitialShare: Map<String, Any>? = null
    private var shareFileSeq = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null && !isLaunchedFromHistory(intent)) {
            extractSharePayload(intent)?.let { pendingInitialShare = it }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (isLaunchedFromHistory(intent)) return
        val payload = extractSharePayload(intent) ?: return
        val channel = shareChannel
        if (channel != null) {
            channel.invokeMethod("onShareReceived", payload)
        } else {
            pendingInitialShare = payload
        }
    }

    private fun isLaunchedFromHistory(intent: Intent?): Boolean {
        val flags = intent?.flags ?: return false
        return (flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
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
                        val documentsOnly = call.argument<Boolean>("documentsOnly") ?: false
                        pendingPickResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            if (documentsOnly) {
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf(
                                        "application/pdf",
                                        "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                                        "application/msword",
                                    ),
                                )
                            }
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
                    "extractDocxXml" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_PATH", "文件路径为空", null)
                            return@setMethodCallHandler
                        }
                        runInBackground(result) {
                            DocumentExtractor.readDocxDocumentXml(File(path))
                        }
                    }
                    "renderPdfPages" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_PATH", "文件路径为空", null)
                            return@setMethodCallHandler
                        }
                        val maxPages = call.argument<Int>("maxPages") ?: 3
                        val targetWidth = call.argument<Int>("targetWidth") ?: 1600
                        runInBackground(result) {
                            DocumentExtractor.renderPdfPages(
                                File(path),
                                File(cacheDir, "pdf_pages"),
                                maxPages,
                                targetWidth,
                            )
                        }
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

    private fun extractSharePayload(intent: Intent?): Map<String, Any>? {
        if (intent == null) return null
        return when (intent.action) {
            Intent.ACTION_PROCESS_TEXT -> extractProcessTextPayload(intent)
            Intent.ACTION_SEND -> extractSingleSendPayload(intent)
            Intent.ACTION_SEND_MULTIPLE -> extractMultipleSendPayload(intent)
            Intent.ACTION_VIEW -> extractViewPayload(intent)
            else -> null
        }
    }

    private fun extractProcessTextPayload(intent: Intent): Map<String, String>? {
        val selected = intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)
            ?.toString()
            ?.trim()
            .orEmpty()
        val readOnlyFallback = if (selected.isEmpty()) {
            try {
                @Suppress("DEPRECATION")
                (intent.extras?.get(Intent.EXTRA_PROCESS_TEXT_READONLY) as? CharSequence)
                    ?.toString()
                    ?.trim()
                    .orEmpty()
            } catch (_: Exception) {
                ""
            }
        } else {
            ""
        }
        val extraTextFallback = if (selected.isEmpty() && readOnlyFallback.isEmpty()) {
            intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        } else {
            ""
        }
        val clipFallback = if (selected.isEmpty() && readOnlyFallback.isEmpty() && extraTextFallback.isEmpty()) {
            extractTextFromClipData(intent)
        } else {
            ""
        }
        val text = when {
            selected.isNotEmpty() -> selected
            readOnlyFallback.isNotEmpty() -> readOnlyFallback
            extraTextFallback.isNotEmpty() -> extraTextFallback
            else -> clipFallback
        }
        if (text.isEmpty()) return null
        return mapOf(
            "type" to "text",
            "text" to text,
            "source" to "process_text",
        )
    }

    private fun extractSingleSendPayload(intent: Intent): Map<String, String>? {
        val intentType = intent.type?.lowercase().orEmpty()

        val streamUri = getParcelableUriExtra(intent, Intent.EXTRA_STREAM)
            ?: extractUrisFromClipData(intent).firstOrNull()
        if (streamUri != null) {
            buildDocumentPayload(streamUri, intentType, "send")?.let { return it }
        }
        if (streamUri != null && (intentType.startsWith("image/") || isLikelyImageUri(streamUri, intentType))) {
            val copied = copySharedImageToInbox(streamUri, intentType)
            if (copied != null) {
                return mapOf(
                    "type" to "image",
                    "path" to copied.absolutePath,
                    "source" to "send",
                )
            }
        }

        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        val subject = intent.getCharSequenceExtra(Intent.EXTRA_SUBJECT)?.toString()?.trim().orEmpty()
        val clipText = if (text.isEmpty()) extractTextFromClipData(intent) else ""
        val body = text.ifEmpty { clipText }
        val combined = when {
            subject.isNotEmpty() && body.isNotEmpty() && !body.contains(subject) -> "$subject\n$body"
            body.isNotEmpty() -> body
            else -> subject
        }
        if (combined.isNotEmpty()) {
            return mapOf(
                "type" to "text",
                "text" to combined,
                "source" to "send",
            )
        }

        return null
    }

    private fun extractMultipleSendPayload(intent: Intent): Map<String, Any>? {
        val intentType = intent.type?.lowercase().orEmpty()
        val uris = linkedSetOf<Uri>()
        getParcelableUriListExtra(intent, Intent.EXTRA_STREAM)?.forEach { uri ->
            uris.add(uri)
        }
        extractUrisFromClipData(intent).forEach { uris.add(it) }

        val copiedPaths = mutableListOf<String>()
        for (uri in uris) {
            if (copiedPaths.isEmpty()) {
                buildDocumentPayload(uri, intentType, "send_multiple")?.let { return it }
            }
            if (copiedPaths.size < maxSharedImages &&
                (intentType.startsWith("image/") || isLikelyImageUri(uri, intentType))
            ) {
                val copied = copySharedImageToInbox(uri, intentType)
                if (copied != null) {
                    copiedPaths.add(copied.absolutePath)
                }
            }
        }
        if (copiedPaths.size == 1) {
            return mapOf(
                "type" to "image",
                "path" to copiedPaths.first(),
                "source" to "send_multiple",
            )
        }
        if (copiedPaths.size > 1) {
            return mapOf(
                "type" to "images",
                "paths" to copiedPaths,
                "source" to "send_multiple",
            )
        }

        val textParts = intent.getCharSequenceArrayListExtra(Intent.EXTRA_TEXT)
            ?.mapNotNull { it?.toString()?.trim()?.takeIf(String::isNotEmpty) }
            .orEmpty()
        if (textParts.isNotEmpty()) {
            return mapOf(
                "type" to "text",
                "text" to textParts.joinToString("\n"),
                "source" to "send_multiple",
            )
        }
        return null
    }

    private fun extractViewPayload(intent: Intent): Map<String, String>? {
        val intentType = intent.type?.lowercase()?.trim().orEmpty()
        val uri = intent.data ?: extractUrisFromClipData(intent).firstOrNull() ?: return null
        val scheme = uri.scheme?.lowercase().orEmpty()
        if (scheme != "content" && scheme != "file") return null

        buildDocumentPayload(uri, intentType, "view")?.let { return it }

        if (intentType.startsWith("image/") || isLikelyImageUri(uri, intentType)) {
            val copied = copySharedImageToInbox(uri, intentType) ?: return null
            return mapOf(
                "type" to "image",
                "path" to copied.absolutePath,
                "source" to "view",
            )
        }
        return null
    }

    @Suppress("DEPRECATION")
    private fun getParcelableUriExtra(intent: Intent, key: String): Uri? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(key, Uri::class.java)
            } else {
                intent.getParcelableExtra<Uri>(key)
            }
        } catch (_: Exception) {
            null
        }
    }

    @Suppress("DEPRECATION")
    private fun getParcelableUriListExtra(intent: Intent, key: String): List<Uri>? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableArrayListExtra(key, Uri::class.java)
            } else {
                intent.getParcelableArrayListExtra<Uri>(key)
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun extractUrisFromClipData(intent: Intent): List<Uri> {
        val clip = intent.clipData ?: return emptyList()
        val result = mutableListOf<Uri>()
        for (i in 0 until clip.itemCount) {
            clip.getItemAt(i)?.uri?.let { result.add(it) }
        }
        return result
    }

    private fun extractTextFromClipData(intent: Intent): String {
        val clip = intent.clipData ?: return ""
        val parts = mutableListOf<String>()
        for (i in 0 until clip.itemCount) {
            val item = clip.getItemAt(i) ?: continue
            val text = item.text?.toString()?.trim().orEmpty()
            if (text.isNotEmpty()) parts.add(text)
        }
        return parts.joinToString("\n")
    }

    private fun isGenericMime(mime: String?): Boolean {
        val normalized = mime?.lowercase()?.trim().orEmpty()
        return normalized.isEmpty() ||
            normalized == "*/*" ||
            normalized == "application/octet-stream"
    }

    private fun peekHeaderBytes(uri: Uri, maxBytes: Int = 12): ByteArray? {
        return try {
            openUriInputStream(uri)?.use { input ->
                val buf = ByteArray(maxBytes)
                var offset = 0
                while (offset < maxBytes) {
                    val n = input.read(buf, offset, maxBytes - offset)
                    if (n <= 0) break
                    offset += n
                }
                if (offset > 0) buf.copyOf(offset) else null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun peekImageMimeFromHeader(uri: Uri): String? {
        val header = peekHeaderBytes(uri) ?: return null
        if (header.size >= 8 &&
            header[0] == 0x89.toByte() &&
            header[1] == 0x50.toByte() &&
            header[2] == 0x4E.toByte() &&
            header[3] == 0x47.toByte() &&
            header[4] == 0x0D.toByte() &&
            header[5] == 0x0A.toByte() &&
            header[6] == 0x1A.toByte() &&
            header[7] == 0x0A.toByte()
        ) {
            return "image/png"
        }
        if (header.size >= 3 &&
            header[0] == 0xFF.toByte() &&
            header[1] == 0xD8.toByte() &&
            header[2] == 0xFF.toByte()
        ) {
            return "image/jpeg"
        }
        if (header.size >= 4 &&
            header[0] == 0x47.toByte() &&
            header[1] == 0x49.toByte() &&
            header[2] == 0x46.toByte() &&
            header[3] == 0x38.toByte()
        ) {
            return "image/gif"
        }
        if (header.size >= 12 &&
            header[0] == 0x52.toByte() &&
            header[1] == 0x49.toByte() &&
            header[2] == 0x46.toByte() &&
            header[3] == 0x46.toByte() &&
            header[8] == 0x57.toByte() &&
            header[9] == 0x45.toByte() &&
            header[10] == 0x42.toByte() &&
            header[11] == 0x50.toByte()
        ) {
            return "image/webp"
        }
        if (header.size >= 2 &&
            header[0] == 0x42.toByte() &&
            header[1] == 0x4D.toByte()
        ) {
            return "image/bmp"
        }
        return null
    }

    private fun resolveImageMimeType(uri: Uri, fallbackMimeType: String?): String {
        val resolverType = try {
            contentResolver.getType(uri)?.lowercase()?.trim()
        } catch (_: Exception) {
            null
        }
        if (!resolverType.isNullOrEmpty() && resolverType != "image/*" && !isGenericMime(resolverType)) {
            return resolverType
        }
        val fallback = fallbackMimeType?.lowercase()?.trim().orEmpty()
        if (fallback.isNotEmpty() && fallback != "image/*" && !isGenericMime(fallback)) {
            return fallback
        }
        if (resolverType == "image/*" || fallback == "image/*") {
            return "image/*"
        }
        return resolverType ?: fallback
    }

    private fun isLikelyImageUri(uri: Uri, intentType: String?): Boolean {
        val mime = resolveImageMimeType(uri, intentType)
        if (mime.startsWith("image/")) return true
        val ext = extractSafeImageExtensionFromName(resolveDisplayName(uri))
            ?: extractSafeImageExtensionFromName(uri.lastPathSegment.orEmpty())
        if (ext != null) return true
        if (isGenericMime(mime)) {
            return peekImageMimeFromHeader(uri) != null
        }
        return false
    }

    private fun resolveImageExtension(uri: Uri, mimeType: String): String {
        val lower = mimeType.lowercase().trim()
        val effectiveMime = if (isGenericMime(lower) || lower == "image/*") {
            peekImageMimeFromHeader(uri) ?: lower
        } else {
            lower
        }
        return when {
            effectiveMime.contains("png") -> ".png"
            effectiveMime.contains("webp") -> ".webp"
            effectiveMime.contains("gif") -> ".gif"
            effectiveMime.contains("heic") -> ".heic"
            effectiveMime.contains("heif") -> ".heif"
            effectiveMime.contains("bmp") -> ".bmp"
            effectiveMime.contains("jpeg") || effectiveMime.contains("jpg") -> ".jpg"
            else -> {
                val fromMime = MimeTypeMap.getSingleton()
                    .getExtensionFromMimeType(effectiveMime)
                    ?.lowercase()
                    ?.let { if (it == "jpeg") "jpg" else it }
                if (!fromMime.isNullOrBlank() && fromMime in allowedImageExtensions) {
                    ".$fromMime"
                } else {
                    extractSafeImageExtensionFromName(resolveDisplayName(uri))
                        ?: extractSafeImageExtensionFromName(uri.lastPathSegment.orEmpty())
                        ?: ".jpg"
                }
            }
        }
    }

    private fun extractSafeImageExtensionFromName(name: String): String? {
        val ext = name.substringAfterLast('.', "").lowercase()
        if (ext.isEmpty()) return null
        return when (ext) {
            "jpeg" -> ".jpg"
            in allowedImageExtensions -> ".$ext"
            else -> null
        }
    }

    private fun copySharedImageToInbox(uri: Uri, fallbackMimeType: String?): File? {
        return try {
            val dir = File(cacheDir, "shared_inbox")
            if (!dir.exists()) dir.mkdirs()
            pruneSharedInbox(dir)

            val resolvedMime = resolveImageMimeType(uri, fallbackMimeType)
            val ext = resolveImageExtension(uri, resolvedMime)
            val dest = File(dir, "share_${System.currentTimeMillis()}_${++shareFileSeq}$ext")

            val inputStream = try {
                contentResolver.openInputStream(uri)
            } catch (_: Exception) {
                if (uri.scheme.equals("file", ignoreCase = true) && !uri.path.isNullOrBlank()) {
                    File(uri.path!!).takeIf { it.exists() && it.canRead() }?.inputStream()
                } else {
                    null
                }
            } ?: return null

            var copiedBytes = 0L
            inputStream.use { input ->
                FileOutputStream(dest).use { output ->
                    copiedBytes = input.copyTo(output)
                }
            }
            if (copiedBytes <= 0L) {
                dest.delete()
                return null
            }
            dest
        } catch (_: Exception) {
            null
        }
    }

    private fun runInBackground(result: MethodChannel.Result, block: () -> Any?) {
        Thread {
            try {
                val value = block()
                runOnUiThread { result.success(value) }
            } catch (e: DocumentExtractException) {
                runOnUiThread { result.error(e.code, e.message, null) }
            } catch (e: Throwable) {
                runOnUiThread { result.error("EXTRACT_FAILED", e.message ?: "解析文件失败", null) }
            }
        }.start()
    }

    /** 识别 PDF / Word 文档（优先系统 MIME，其次文件名后缀，最后在通用流下探测文件头魔数），非文档返回 null */
    private fun resolveDocumentType(uri: Uri, intentType: String?): String? {
        fun fromMime(m: String): String? = when {
            m.contains("pdf") -> "pdf"
            m.contains("wordprocessingml") -> "docx"
            m.contains("msword") -> "doc"
            else -> null
        }
        val resolverMime = try {
            contentResolver.getType(uri)?.lowercase()?.trim().orEmpty()
        } catch (_: Exception) {
            ""
        }
        if (resolverMime.startsWith("image/")) return null
        fromMime(resolverMime)?.let { return it }
        val fallback = intentType?.lowercase()?.trim().orEmpty()
        if (fallback.startsWith("image/")) return null
        fromMime(fallback)?.let { return it }

        val displayName = resolveDisplayName(uri).trim()
        val nameExt = displayName.substringAfterLast('.', "").lowercase()
        if (nameExt in documentExtensions) return nameExt
        val segExt = uri.lastPathSegment.orEmpty().substringAfterLast('.', "").lowercase()
        if (segExt in documentExtensions) return segExt

        if (isGenericMime(resolverMime) && isGenericMime(fallback)) {
            val explicitExt = nameExt.ifEmpty { segExt }
            val hasKnownOtherExt = explicitExt.isNotEmpty() &&
                explicitExt !in setOf("bin", "tmp", "dat", "file", "unknown") &&
                explicitExt.length <= 5 &&
                explicitExt.all { it.isLetterOrDigit() }
            val header = peekHeaderBytes(uri)
            if (header != null) {
                if (header.size >= 4 &&
                    header[0] == 0x25.toByte() &&
                    header[1] == 0x50.toByte() &&
                    header[2] == 0x44.toByte() &&
                    header[3] == 0x46.toByte()
                ) {
                    return "pdf"
                }
                if (!hasKnownOtherExt &&
                    header.size >= 4 &&
                    header[0] == 0x50.toByte() &&
                    header[1] == 0x4B.toByte() &&
                    header[2] == 0x03.toByte() &&
                    header[3] == 0x04.toByte()
                ) {
                    return "docx"
                }
                if (!hasKnownOtherExt &&
                    header.size >= 8 &&
                    header[0] == 0xD0.toByte() &&
                    header[1] == 0xCF.toByte() &&
                    header[2] == 0x11.toByte() &&
                    header[3] == 0xE0.toByte() &&
                    header[4] == 0xA1.toByte() &&
                    header[5] == 0xB1.toByte() &&
                    header[6] == 0x1A.toByte() &&
                    header[7] == 0xE1.toByte()
                ) {
                    return "doc"
                }
            }
        }
        return null
    }

    private fun openUriInputStream(uri: Uri): java.io.InputStream? {
        return try {
            contentResolver.openInputStream(uri)
        } catch (_: Exception) {
            if (uri.scheme.equals("file", ignoreCase = true) && !uri.path.isNullOrBlank()) {
                File(uri.path!!).takeIf { it.exists() && it.canRead() }?.inputStream()
            } else {
                null
            }
        }
    }

    /** 将微信 / QQ 传来的 PDF、Word 复制到私有 attachments/，后续直接挂为待办附件 */
    private fun buildDocumentPayload(uri: Uri, intentType: String?, source: String): Map<String, String>? {
        val docType = resolveDocumentType(uri, intentType) ?: return null
        var dest: File? = null
        return try {
            var displayName = resolveDisplayName(uri).trim()
            if (!displayName.lowercase().endsWith(".$docType")) {
                displayName = "${displayName.substringBeforeLast('.', displayName)}.$docType"
            }
            val safeName = displayName.replace(Regex("""[\\/:*?"<>|]"""), "_").takeLast(120)
            val dir = File(filesDir, "attachments")
            if (!dir.exists()) dir.mkdirs()
            val target = File(dir, "${System.currentTimeMillis()}_$safeName")
            dest = target
            val input = openUriInputStream(uri) ?: return null
            var total = 0L
            input.use { inp ->
                FileOutputStream(target).use { out ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        val n = inp.read(buf)
                        if (n < 0) break
                        total += n
                        if (total > maxSharedDocumentBytes) {
                            throw IllegalStateException("文件超过 50MB")
                        }
                        out.write(buf, 0, n)
                    }
                }
            }
            if (total <= 0L) {
                target.delete()
                return null
            }
            mapOf(
                "type" to "document",
                "path" to target.absolutePath,
                "name" to displayName,
                "docType" to docType,
                "source" to source,
            )
        } catch (_: Exception) {
            dest?.let { runCatching { it.delete() } }
            null
        }
    }

    private fun pruneSharedInbox(dir: File) {
        try {
            val files = dir.listFiles()?.filter { it.isFile } ?: return
            if (files.size <= 30) return
            files.sortedBy { it.lastModified() }
                .take(files.size - 30)
                .forEach { it.delete() }
        } catch (_: Exception) {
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
