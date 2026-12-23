package com.azista.dr_publish

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.util.Log
import android.util.Xml
import android.view.Gravity
import android.view.View
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.ProgressBar
import android.widget.TextView
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.xmlpull.v1.XmlPullParser
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.zip.ZipFile

class NativeDocumentViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val params = args as? Map<*, *>
        val url = params?.get("url")?.toString() ?: ""
        val name = params?.get("name")?.toString() ?: ""
        val durationSeconds = (params?.get("durationSeconds") as? Number)?.toInt() ?: 0
        return NativeDocumentPlatformView(context, url, name, durationSeconds)
    }
}

@SuppressLint("SetJavaScriptEnabled")
private class NativeDocumentPlatformView(
    private val context: Context,
    private val url: String,
    private val name: String,
    private val durationSeconds: Int
) : PlatformView {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()

    @Volatile
    private var disposed = false

    @Volatile
    private var currentLoadedUrl: String? = null

    private val container = FrameLayout(context).apply {
        setBackgroundColor(Color.WHITE)
        isClickable = false
        isFocusable = false
        isFocusableInTouchMode = false
    }

    private val webView = WebView(context).apply {
        layoutParams = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT
        )
        setBackgroundColor(Color.WHITE)
        isClickable = false
        isFocusable = false
        isFocusableInTouchMode = false
        settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            loadWithOverviewMode = true
            useWideViewPort = true
            cacheMode = WebSettings.LOAD_DEFAULT
            builtInZoomControls = false
            displayZoomControls = false
        }
        webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView?, url: String?) {
                if (!disposed) {
                    progressBar.visibility = View.GONE
                    errorText.visibility = View.GONE
                    visibility = View.VISIBLE
                }
            }

            @Deprecated("Deprecated in Java")
            override fun onReceivedError(
                view: WebView?,
                errorCode: Int,
                description: String?,
                failingUrl: String?
            ) {
                if (!disposed && (failingUrl == null || failingUrl == currentLoadedUrl)) {
                    showError("Failed to display document")
                }
            }
        }
        visibility = View.GONE
    }

    private val progressBar = ProgressBar(context).apply {
        layoutParams = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.WRAP_CONTENT,
            FrameLayout.LayoutParams.WRAP_CONTENT,
            Gravity.CENTER
        )
    }

    private val errorText = TextView(context).apply {
        layoutParams = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.WRAP_CONTENT,
            FrameLayout.LayoutParams.WRAP_CONTENT,
            Gravity.CENTER
        ).apply {
            setMargins(48, 48, 48, 48)
        }
        setTextColor(Color.rgb(0x44, 0x44, 0x55))
        textSize = 14f
        gravity = Gravity.CENTER
        visibility = View.GONE
    }

    init {
        container.addView(webView)
        container.addView(progressBar)
        container.addView(errorText)

        if (url.isBlank()) {
            showError("Document URL is empty")
        } else {
            loadDocument()
        }
    }

    private fun extensionOf(input: String): String {
        val path = input.substringBefore('?').substringBefore('#')
        val dot = path.lastIndexOf('.')
        return if (dot in 0 until path.length - 1) {
            path.substring(dot + 1).lowercase()
        } else {
            ""
        }
    }

    private fun loadDocument() {
        executor.execute {
            try {
                val ext = extensionOf(name).ifEmpty { extensionOf(url) }
                val file = getOrDownloadDocument(context, url, ext.ifEmpty { "bin" })
                if (disposed) return@execute
                if (file == null || !file.exists() || file.length() == 0L) {
                    showError("Unable to download document")
                    return@execute
                }

                // Detect DOCX / PPTX (OOXML ZIP) locally for instant offline rendering.
                if (isZipFile(file)) {
                    ZipFile(file).use { zip ->
                        val html = when {
                            zip.getEntry("word/document.xml") != null -> buildDocxHtml(zip)
                            zip.getEntry("ppt/presentation.xml") != null -> buildPptxHtml(zip, durationSeconds)
                            else -> null
                        }
                        if (html != null) {
                            showHtml(html)
                            return@execute
                        }
                    }
                }

                // Fallback for legacy binary Office formats (.doc, .ppt).
                if (ext == "doc" || ext == "ppt") {
                    val embedUrl = "https://view.officeapps.live.com/op/embed.aspx?src=${Uri.encode(url)}"
                    currentLoadedUrl = embedUrl
                    mainHandler.post {
                        if (disposed) return@post
                        webView.loadUrl(embedUrl)
                    }
                    return@execute
                }

                showError("Unsupported document format${if (ext.isNotEmpty()) " (.$ext)" else ""}")
            } catch (e: Exception) {
                Log.e(TAG, "Failed to open document: ${e.message}", e)
                showError("Failed to open document")
            }
        }
    }

    private fun showHtml(html: String) {
        currentLoadedUrl = null
        mainHandler.post {
            if (disposed) return@post
            webView.loadDataWithBaseURL(null, html, "text/html", "UTF-8", null)
        }
    }

    private fun showError(message: String) {
        mainHandler.post {
            if (disposed) return@post
            progressBar.visibility = View.GONE
            webView.visibility = View.GONE
            errorText.text = message
            errorText.visibility = View.VISIBLE
        }
    }

    override fun getView(): View = container

    override fun dispose() {
        disposed = true
        mainHandler.removeCallbacksAndMessages(null)
        executor.shutdown()
        try {
            webView.stopLoading()
            webView.loadUrl("about:blank")
            webView.destroy()
        } catch (_: Exception) {
        }
    }

    companion object {
        private const val TAG = "DrPublishDocView"
        private const val MAX_CACHE_BYTES = 150L * 1024L * 1024L

        private fun sha256Hex(input: String): String {
            val digest = MessageDigest.getInstance("SHA-256").digest(input.toByteArray(Charsets.UTF_8))
            return digest.joinToString("") { "%02x".format(it) }.take(24)
        }

        private fun isZipFile(file: File): Boolean {
            return try {
                FileInputStream(file).use { input ->
                    val header = ByteArray(4)
                    val read = input.read(header)
                    read == 4 &&
                        header[0] == 0x50.toByte() && // P
                        header[1] == 0x4B.toByte() && // K
                        (header[2] == 0x03.toByte() || header[2] == 0x05.toByte() || header[2] == 0x07.toByte())
                }
            } catch (_: Exception) {
                false
            }
        }

        private fun getOrDownloadDocument(context: Context, docUrl: String, ext: String): File? {
            val cacheDir = File(context.cacheDir, "doc_cache").apply { mkdirs() }
            val safeExt = ext.filter { it.isLetterOrDigit() }.ifEmpty { "bin" }
            val key = sha256Hex(docUrl)
            val targetFile = File(cacheDir, "$key.$safeExt")
            if (targetFile.exists() && targetFile.length() > 0L) {
                targetFile.setLastModified(System.currentTimeMillis())
                return targetFile
            }

            val tempFile = File(cacheDir, "$key.tmp")
            var connection: HttpURLConnection? = null
            try {
                connection = (URL(docUrl).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 20_000
                    readTimeout = 30_000
                    instanceFollowRedirects = true
                }
                if (connection.responseCode !in 200..299) {
                    Log.w(TAG, "Document HTTP ${connection.responseCode} for $docUrl")
                    return null
                }
                connection.inputStream.use { input ->
                    FileOutputStream(tempFile).use { output ->
                        val buffer = ByteArray(16 * 1024)
                        while (true) {
                            val read = input.read(buffer)
                            if (read <= 0) break
                            output.write(buffer, 0, read)
                        }
                        output.flush()
                    }
                }
                if (tempFile.length() == 0L) {
                    tempFile.delete()
                    return null
                }
                if (targetFile.exists()) targetFile.delete()
                if (!tempFile.renameTo(targetFile)) {
                    tempFile.copyTo(targetFile, overwrite = true)
                    tempFile.delete()
                }
                trimCacheIfNeeded(cacheDir)
                return targetFile
            } catch (e: Exception) {
                tempFile.delete()
                throw e
            } finally {
                connection?.disconnect()
            }
        }

        private fun trimCacheIfNeeded(cacheDir: File) {
            val files = cacheDir.listFiles()?.filter { it.isFile && !it.name.endsWith(".tmp") } ?: return
            var totalBytes = files.sumOf { it.length() }
            if (totalBytes <= MAX_CACHE_BYTES) return
            for (file in files.sortedBy { it.lastModified() }) {
                if (totalBytes <= MAX_CACHE_BYTES * 3 / 4) break
                val size = file.length()
                if (file.delete()) {
                    totalBytes -= size
                }
            }
        }

        private fun esc(text: String): String {
            val out = StringBuilder(text.length)
            for (ch in text) {
                when (ch) {
                    '&' -> out.append("&amp;")
                    '<' -> out.append("&lt;")
                    '>' -> out.append("&gt;")
                    '"' -> out.append("&quot;")
                    '\'' -> out.append("&#39;")
                    else -> out.append(ch)
                }
            }
            return out.toString()
        }

        private fun parseRelationships(zip: ZipFile, relsPath: String): Map<String, String> {
            val entry = zip.getEntry(relsPath) ?: return emptyMap()
            val map = mutableMapOf<String, String>()
            zip.getInputStream(entry).use { input ->
                val parser = Xml.newPullParser()
                parser.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, false)
                parser.setInput(input, "UTF-8")
                var event = parser.eventType
                while (event != XmlPullParser.END_DOCUMENT) {
                    if (event == XmlPullParser.START_TAG && parser.name.substringAfter(':') == "Relationship") {
                        val id = parser.getAttributeValue(null, "Id")
                        val target = parser.getAttributeValue(null, "Target")
                        if (!id.isNullOrEmpty() && !target.isNullOrEmpty()) {
                            map[id] = target
                        }
                    }
                    event = parser.next()
                }
            }
            return map
        }

        private fun imageDataUri(zip: ZipFile, entryPath: String): String? {
            val normalized = entryPath.removePrefix("/").replace("../", "")
            val entry = zip.getEntry(normalized) ?: return null
            val bytes = zip.getInputStream(entry).use { it.readBytes() }
            if (bytes.size > 5 * 1024 * 1024) return null
            val mime = when {
                normalized.endsWith(".png", true) -> "image/png"
                normalized.endsWith(".gif", true) -> "image/gif"
                normalized.endsWith(".webp", true) -> "image/webp"
                else -> "image/jpeg"
            }
            val b64 = Base64.encodeToString(bytes, Base64.NO_WRAP)
            return "data:$mime;base64,$b64"
        }

        private fun buildDocxHtml(zip: ZipFile): String {
            val rels = parseRelationships(zip, "word/_rels/document.xml.rels")
            val docEntry = zip.getEntry("word/document.xml") ?: return buildMessageHtml("Empty document")
            val body = StringBuilder()

            zip.getInputStream(docEntry).use { input ->
                val parser = Xml.newPullParser()
                parser.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, false)
                parser.setInput(input, "UTF-8")

                var inParagraph = false
                var inRun = false
                var inText = false
                var inTable = false
                var inRow = false
                var inCell = false
                var isBold = false
                var isItalic = false
                var headingTag: String? = null
                val pBuffer = StringBuilder()
                val textBuffer = StringBuilder()

                fun flushRun() {
                    if (textBuffer.isEmpty()) return
                    var chunk = esc(textBuffer.toString())
                    if (isBold) chunk = "<b>$chunk</b>"
                    if (isItalic) chunk = "<i>$chunk</i>"
                    pBuffer.append(chunk)
                    textBuffer.setLength(0)
                }

                var event = parser.eventType
                while (event != XmlPullParser.END_DOCUMENT) {
                    val tag = parser.name?.substringAfter(':') ?: ""
                    when (event) {
                        XmlPullParser.START_TAG -> when (tag) {
                            "tbl" -> {
                                inTable = true
                                body.append("<table>")
                            }
                            "tr" -> if (inTable) {
                                inRow = true
                                body.append("<tr>")
                            }
                            "tc" -> if (inRow) {
                                inCell = true
                                body.append("<td>")
                            }
                            "p" -> {
                                inParagraph = true
                                headingTag = null
                                pBuffer.setLength(0)
                            }
                            "pStyle" -> if (inParagraph) {
                                val style = parser.getAttributeValue(null, "w:val")
                                    ?: parser.getAttributeValue(null, "val")
                                    ?: ""
                                headingTag = when {
                                    style.contains("Title", true) -> "h1"
                                    style.contains("Heading1", true) -> "h1"
                                    style.contains("Heading2", true) -> "h2"
                                    style.contains("Heading3", true) -> "h3"
                                    else -> null
                                }
                            }
                            "r" -> {
                                inRun = true
                                isBold = false
                                isItalic = false
                            }
                            "b" -> if (inRun) isBold = true
                            "i" -> if (inRun) isItalic = true
                            "t" -> if (inRun) inText = true
                            "tab" -> if (inRun) textBuffer.append("\t")
                            "br" -> if (inRun) {
                                flushRun()
                                pBuffer.append("<br/>")
                            }
                            "blip" -> {
                                val rId = parser.getAttributeValue(null, "r:embed")
                                    ?: parser.getAttributeValue(null, "embed")
                                val target = rId?.let { rels[it] }
                                if (target != null) {
                                    val path = if (target.startsWith("word/")) target else "word/$target"
                                    imageDataUri(zip, path)?.let { dataUri ->
                                        flushRun()
                                        pBuffer.append("<img src=\"$dataUri\" />")
                                    }
                                }
                            }
                        }
                        XmlPullParser.TEXT -> if (inText) {
                            textBuffer.append(parser.text ?: "")
                        }
                        XmlPullParser.END_TAG -> when (tag) {
                            "t" -> inText = false
                            "r" -> {
                                flushRun()
                                inRun = false
                                isBold = false
                                isItalic = false
                            }
                            "p" -> {
                                flushRun()
                                val content = pBuffer.toString()
                                val elem = headingTag ?: "p"
                                if (content.isNotBlank()) {
                                    body.append("<$elem>$content</$elem>")
                                } else if (!inCell) {
                                    body.append("<div class=\"spacer\"></div>")
                                }
                                inParagraph = false
                                headingTag = null
                                pBuffer.setLength(0)
                            }
                            "tc" -> if (inCell) {
                                body.append("</td>")
                                inCell = false
                            }
                            "tr" -> if (inRow) {
                                body.append("</tr>")
                                inRow = false
                            }
                            "tbl" -> if (inTable) {
                                body.append("</table>")
                                inTable = false
                            }
                        }
                    }
                    event = parser.next()
                }
            }

            if (body.isEmpty()) {
                body.append("<p class=\"muted\">No readable text found in document.</p>")
            }

            return wrapHtml(
                extraCss = """
                    h1 { font-size: 26px; margin: 0 0 12px; color: #111827; }
                    h2 { font-size: 21px; margin: 16px 0 8px; color: #1f2937; }
                    h3 { font-size: 18px; margin: 14px 0 6px; color: #374151; }
                    p { font-size: 16px; line-height: 1.6; margin: 0 0 10px; color: #1f2937; white-space: pre-wrap; }
                    .spacer { height: 10px; }
                    img { max-width: 100%; height: auto; border-radius: 8px; margin: 10px 0; display: block; }
                    table { width: 100%; border-collapse: collapse; margin: 12px 0; }
                    td { border: 1px solid #d1d5db; padding: 8px 10px; vertical-align: top; font-size: 14px; }
                    .muted { color: #6b7280; text-align: center; margin-top: 40px; }
                """.trimIndent(),
                body = "<div class=\"page\">$body</div>"
            )
        }

        private fun buildPptxHtml(zip: ZipFile, durationSeconds: Int): String {
            val slideEntries = zip.entries().toList()
                .filter { it.name.matches(Regex("ppt/slides/slide\\d+\\.xml")) }
                .sortedBy {
                    Regex("\\d+").find(it.name)?.value?.toIntOrNull() ?: 0
                }
            if (slideEntries.isEmpty()) {
                return buildMessageHtml("No slides found in presentation.")
            }

            val slidesHtml = StringBuilder()
            slideEntries.forEachIndexed { idx, entry ->
                val relsPath = "ppt/slides/_rels/${entry.name.substringAfterLast('/')}.rels"
                val rels = parseRelationships(zip, relsPath)
                val slideTexts = mutableListOf<String>()
                val slideImages = mutableListOf<String>()
                zip.getInputStream(entry).use { input ->
                    val parser = Xml.newPullParser()
                    parser.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, false)
                    parser.setInput(input, "UTF-8")
                    var inText = false
                    var inParagraph = false
                    val pBuf = StringBuilder()
                    var event = parser.eventType
                    while (event != XmlPullParser.END_DOCUMENT) {
                        val tag = parser.name?.substringAfter(':') ?: ""
                        when (event) {
                            XmlPullParser.START_TAG -> when (tag) {
                                "p" -> {
                                    inParagraph = true
                                    pBuf.setLength(0)
                                }
                                "t" -> if (inParagraph) inText = true
                                "blip" -> {
                                    val rId = parser.getAttributeValue(null, "r:embed")
                                        ?: parser.getAttributeValue(null, "embed")
                                    val target = rId?.let { rels[it] }
                                    if (target != null) {
                                        val path = target.replace("../", "ppt/")
                                        imageDataUri(zip, path)?.let { slideImages.add(it) }
                                    }
                                }
                            }
                            XmlPullParser.TEXT -> if (inText) pBuf.append(parser.text ?: "")
                            XmlPullParser.END_TAG -> when (tag) {
                                "t" -> inText = false
                                "p" -> {
                                    val line = pBuf.toString().trim()
                                    if (line.isNotEmpty()) slideTexts.add(line)
                                    inParagraph = false
                                }
                            }
                        }
                        event = parser.next()
                    }
                }

                slidesHtml.append("<div class=\"slide${if (idx == 0) " active" else ""}\">")
                slidesHtml.append("<div class=\"slide-num\">${idx + 1} / ${slideEntries.size}</div>")
                slideTexts.forEachIndexed { lineIdx, line ->
                    val cls = if (lineIdx == 0) "slide-title" else "slide-line"
                    slidesHtml.append("<div class=\"$cls\">${esc(line)}</div>")
                }
                slideImages.forEach { uri ->
                    slidesHtml.append("<img src=\"$uri\" />")
                }
                slidesHtml.append("</div>")
            }

            val intervalMs = if (durationSeconds > 0) {
                maxOf(3_000, (durationSeconds * 1000) / slideEntries.size)
            } else {
                8_000
            }

            val script = if (slideEntries.size > 1) {
                """
                <script>
                  (function() {
                    var slides = document.querySelectorAll('.slide');
                    var idx = 0;
                    setInterval(function() {
                      slides[idx].classList.remove('active');
                      idx = (idx + 1) % slides.length;
                      slides[idx].classList.add('active');
                    }, $intervalMs);
                  })();
                </script>
                """.trimIndent()
            } else {
                ""
            }

            return wrapHtml(
                extraCss = """
                    html, body { height: 100%; background: #0f172a; color: #f8fafc; overflow: hidden; }
                    .slide { display: none; height: 100vh; box-sizing: border-box; padding: 36px; flex-direction: column; justify-content: center; align-items: center; text-align: center; }
                    .slide.active { display: flex; }
                    .slide-num { position: fixed; top: 14px; right: 18px; font-size: 12px; color: #94a3b8; }
                    .slide-title { font-size: 28px; font-weight: 700; margin-bottom: 16px; color: #ffffff; }
                    .slide-line { font-size: 18px; line-height: 1.5; margin-bottom: 10px; color: #e2e8f0; }
                    img { max-width: 92%; max-height: 55vh; object-fit: contain; border-radius: 10px; margin-top: 14px; }
                """.trimIndent(),
                body = "$slidesHtml$script"
            )
        }

        private fun buildMessageHtml(content: String): String = wrapHtml(
            extraCss = "p { font-family: sans-serif; font-size: 16px; line-height: 1.6; color: #6b7280; text-align: center; margin-top: 40px; }",
            body = "<div class=\"page\"><p>${esc(content)}</p></div>"
        )

        private fun wrapHtml(extraCss: String, body: String): String = """
            <!DOCTYPE html>
            <html>
            <head>
              <meta charset="utf-8" />
              <meta name="viewport" content="width=device-width, initial-scale=1.0" />
              <style>
                html, body { margin: 0; padding: 0; font-family: -apple-system, Roboto, sans-serif; background: #ffffff; }
                .page { padding: 20px; box-sizing: border-box; }
                $extraCss
              </style>
            </head>
            <body>$body</body>
            </html>
        """.trimIndent()
    }
}
