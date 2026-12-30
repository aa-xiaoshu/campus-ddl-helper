package io.github.aaxiaoshu.campus_ddl

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.zip.ZipException
import java.util.zip.ZipFile

class DocumentExtractException(val code: String, message: String) : Exception(message)

/**
 * 纯本地、零第三方依赖的文档读取器：
 * - .docx：用系统 ZIP 读取 word/document.xml 原文（正文/表格文字由 Dart 侧解析）；
 * - .pdf：用系统 PdfRenderer 把前几页渲染成白底 JPEG，交给本地离线 OCR。
 * 全程不联网、不上传。
 */
object DocumentExtractor {
    private const val MAX_DOCX_XML_BYTES = 24L * 1024 * 1024
    private const val MAX_RENDER_HEIGHT = 4000f

    fun readDocxDocumentXml(file: File): String {
        if (!file.exists() || !file.canRead()) {
            throw DocumentExtractException("NOT_FOUND", "文件不存在或已被清理")
        }
        try {
            return ZipFile(file).use { zip ->
                val entry = zip.getEntry("word/document.xml")
                    ?: throw DocumentExtractException("DOCX_INVALID", "不是有效的 Word(.docx) 文档")
                zip.getInputStream(entry).use { input ->
                    val out = ByteArrayOutputStream()
                    val buf = ByteArray(16 * 1024)
                    var total = 0L
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        total += n
                        if (total > MAX_DOCX_XML_BYTES) {
                            throw DocumentExtractException("DOCX_TOO_LARGE", "文档正文过大，暂不支持自动解析")
                        }
                        out.write(buf, 0, n)
                    }
                    out.toString("UTF-8")
                }
            }
        } catch (e: DocumentExtractException) {
            throw e
        } catch (_: ZipException) {
            throw DocumentExtractException("DOCX_INVALID", "不是有效的 Word(.docx) 文档（可能是旧版 .doc 改了后缀）")
        }
    }

    fun renderPdfPages(file: File, outDir: File, maxPages: Int, targetWidth: Int): Map<String, Any> {
        if (!file.exists() || !file.canRead()) {
            throw DocumentExtractException("NOT_FOUND", "文件不存在或已被清理")
        }
        if (!outDir.exists()) outDir.mkdirs()
        // 只保留本次渲染结果，避免缓存堆积
        outDir.listFiles()?.forEach { runCatching { it.delete() } }

        val pfd = try {
            ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        } catch (_: Exception) {
            throw DocumentExtractException("PDF_FAILED", "无法打开该 PDF 文件")
        }
        val renderer = try {
            PdfRenderer(pfd)
        } catch (_: SecurityException) {
            runCatching { pfd.close() }
            throw DocumentExtractException("PDF_ENCRYPTED", "该 PDF 已加密或设有密码")
        } catch (_: Exception) {
            runCatching { pfd.close() }
            throw DocumentExtractException("PDF_FAILED", "PDF 文件已损坏或格式不受支持")
        }

        val paths = mutableListOf<String>()
        var total = 0
        try {
            total = renderer.pageCount
            val count = minOf(total, maxPages.coerceIn(1, 6))
            val stamp = System.currentTimeMillis()
            val safeTarget = targetWidth.coerceIn(800, 2400).toFloat()
            for (i in 0 until count) {
                val page = renderer.openPage(i)
                try {
                    val pw = page.width.coerceAtLeast(1).toFloat()
                    val ph = page.height.coerceAtLeast(1).toFloat()
                    val scale = minOf(safeTarget / pw, MAX_RENDER_HEIGHT / ph)
                        .coerceIn(0.5f, 4f)
                    val w = (pw * scale).toInt().coerceAtLeast(1)
                    val h = (ph * scale).toInt().coerceAtLeast(1)
                    val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                    try {
                        // 透明背景会被 OCR 当成黑底，必须先铺白
                        bmp.eraseColor(Color.WHITE)
                        page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        val out = File(outDir, "pdf_${stamp}_p${i + 1}.jpg")
                        FileOutputStream(out).use { stream ->
                            bmp.compress(Bitmap.CompressFormat.JPEG, 90, stream)
                        }
                        paths.add(out.absolutePath)
                    } finally {
                        bmp.recycle()
                    }
                } finally {
                    page.close()
                }
            }
        } finally {
            runCatching { renderer.close() }
            runCatching { pfd.close() }
        }
        return mapOf("pages" to paths, "pageCount" to total)
    }
}
