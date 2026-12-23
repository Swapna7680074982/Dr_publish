package com.azista.dr_publish

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.util.Log
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.ProgressBar
import android.widget.TextView
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

class NativePdfViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val params = args as? Map<*, *>
        val url = params?.get("url")?.toString() ?: ""
        val durationSeconds = (params?.get("durationSeconds") as? Number)?.toInt() ?: 0
        val loop = params?.get("loop") as? Boolean ?: true
        val fitMode = params?.get("fitMode")?.toString() ?: "contain"
        return NativePdfPlatformView(context, url, durationSeconds, loop, fitMode)
    }
}

private class NativePdfPlatformView(
    private val context: Context,
    private val url: String,
    private val durationSeconds: Int,
    private val loop: Boolean,
    private val fitMode: String
) : PlatformView {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()

    @Volatile
    private var disposed = false

    private var fileDescriptor: ParcelFileDescriptor? = null
    private var pdfRenderer: PdfRenderer? = null
    private var currentBitmap: Bitmap? = null
    private var currentPageIndex = 0
    private var pageAdvanceRunnable: Runnable? = null

    private val container = FrameLayout(context).apply {
        setBackgroundColor(Color.BLACK)
        isClickable = false
        isFocusable = false
        isFocusableInTouchMode = false
    }

    private val imageView = ImageView(context).apply {
        layoutParams = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT,
            Gravity.CENTER
        )
        scaleType = when (fitMode) {
            "cover" -> ImageView.ScaleType.CENTER_CROP
            "fill" -> ImageView.ScaleType.FIT_XY
            else -> ImageView.ScaleType.FIT_CENTER
        }
        visibility = View.GONE
        isClickable = false
        isFocusable = false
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
        setTextColor(Color.parseColor("#B0AEC4"))
        textSize = 14f
        gravity = Gravity.CENTER
        visibility = View.GONE
    }

    init {
        container.addView(imageView)
        container.addView(progressBar)
        container.addView(errorText)

        if (url.isBlank()) {
            showError("PDF URL is empty")
        } else {
            loadPdf()
        }
    }

    private fun loadPdf() {
        executor.execute {
            try {
                val pdfFile = getOrDownloadPdf(context, url)
                if (disposed) return@execute
                if (pdfFile == null || !pdfFile.exists() || pdfFile.length() == 0L) {
                    showError("Unable to download PDF")
                    return@execute
                }
                if (!hasPdfHeader(pdfFile)) {
                    showError("File is not a valid PDF document")
                    return@execute
                }

                val fd = ParcelFileDescriptor.open(pdfFile, ParcelFileDescriptor.MODE_READ_ONLY)
                val renderer = PdfRenderer(fd)
                if (renderer.pageCount <= 0) {
                    renderer.close()
                    fd.close()
                    showError("PDF has no pages")
                    return@execute
                }

                synchronized(this) {
                    if (disposed) {
                        renderer.close()
                        fd.close()
                        return@execute
                    }
                    fileDescriptor = fd
                    pdfRenderer = renderer
                }

                currentPageIndex = 0
                renderPage(0)
                scheduleNextPage(renderer.pageCount)
            } catch (e: Exception) {
                Log.e(TAG, "Failed to open PDF: ${e.message}", e)
                showError("Failed to open PDF document")
            }
        }
    }

    private fun renderPage(index: Int) {
        val bitmap: Bitmap = synchronized(this) {
            if (disposed) return
            val renderer = pdfRenderer ?: return
            if (index < 0 || index >= renderer.pageCount) return

            val page = renderer.openPage(index)
            try {
                val displayMetrics = context.resources.displayMetrics
                val targetMaxSide = max(
                    displayMetrics.widthPixels,
                    displayMetrics.heightPixels
                ).coerceIn(720, 1920)
                val pageMaxSide = max(page.width, page.height).coerceAtLeast(1)
                val scale = targetMaxSide.toFloat() / pageMaxSide.toFloat()
                val renderWidth = (page.width * scale).roundToInt().coerceAtLeast(1)
                val renderHeight = (page.height * scale).roundToInt().coerceAtLeast(1)

                val bmp = Bitmap.createBitmap(renderWidth, renderHeight, Bitmap.Config.ARGB_8888)
                bmp.eraseColor(Color.WHITE)
                page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                bmp
            } finally {
                page.close()
            }
        }

        mainHandler.post {
            if (disposed) {
                bitmap.recycle()
                return@post
            }
            val previous = currentBitmap
            currentBitmap = bitmap
            imageView.setImageBitmap(bitmap)
            imageView.visibility = View.VISIBLE
            progressBar.visibility = View.GONE
            errorText.visibility = View.GONE
            if (previous != null && previous !== bitmap && !previous.isRecycled) {
                previous.recycle()
            }
        }
    }

    private fun scheduleNextPage(pageCount: Int) {
        if (pageCount <= 1 || disposed) return
        val intervalMs = if (durationSeconds > 0) {
            max(3_000L, (durationSeconds * 1000L) / pageCount)
        } else {
            8_000L
        }

        val runnable = object : Runnable {
            override fun run() {
                if (disposed) return
                val nextIndex = currentPageIndex + 1
                if (nextIndex >= pageCount) {
                    if (!loop) return
                    currentPageIndex = 0
                } else {
                    currentPageIndex = nextIndex
                }
                executor.execute {
                    try {
                        renderPage(currentPageIndex)
                    } catch (e: Exception) {
                        Log.w(TAG, "Failed to render PDF page $currentPageIndex: ${e.message}")
                    }
                }
                mainHandler.postDelayed(this, intervalMs)
            }
        }
        pageAdvanceRunnable = runnable
        mainHandler.postDelayed(runnable, intervalMs)
    }

    private fun showError(message: String) {
        mainHandler.post {
            if (disposed) return@post
            progressBar.visibility = View.GONE
            imageView.visibility = View.GONE
            errorText.text = message
            errorText.visibility = View.VISIBLE
        }
    }

    override fun getView(): View = container

    override fun dispose() {
        disposed = true
        pageAdvanceRunnable?.let { mainHandler.removeCallbacks(it) }
        pageAdvanceRunnable = null
        mainHandler.removeCallbacksAndMessages(null)
        executor.execute {
            synchronized(this) {
                try {
                    pdfRenderer?.close()
                } catch (_: Exception) {
                }
                pdfRenderer = null
                try {
                    fileDescriptor?.close()
                } catch (_: Exception) {
                }
                fileDescriptor = null
            }
        }
        executor.shutdown()
        val previous = currentBitmap
        currentBitmap = null
        if (previous != null && !previous.isRecycled) {
            previous.recycle()
        }
    }

    companion object {
        private const val TAG = "DrPublishPdfView"
        private const val MAX_CACHE_BYTES = 150L * 1024L * 1024L

        private fun sha256Hex(input: String): String {
            val digest = MessageDigest.getInstance("SHA-256").digest(input.toByteArray(Charsets.UTF_8))
            return digest.joinToString("") { "%02x".format(it) }.take(24)
        }

        private fun hasPdfHeader(file: File): Boolean {
            return try {
                file.inputStream().use { input ->
                    val buf = ByteArray(1024)
                    val read = input.read(buf)
                    if (read < 4) return false
                    val text = String(buf, 0, read, Charsets.ISO_8859_1)
                    text.contains("%PDF-")
                }
            } catch (_: Exception) {
                false
            }
        }

        private fun getOrDownloadPdf(context: Context, pdfUrl: String): File? {
            val cacheDir = File(context.cacheDir, "pdf_cache").apply { mkdirs() }
            val targetFile = File(cacheDir, "${sha256Hex(pdfUrl)}.pdf")
            if (targetFile.exists() && targetFile.length() > 0L) {
                targetFile.setLastModified(System.currentTimeMillis())
                return targetFile
            }

            val tempFile = File(cacheDir, "${sha256Hex(pdfUrl)}.tmp")
            var connection: HttpURLConnection? = null
            try {
                connection = (URL(pdfUrl).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 20_000
                    readTimeout = 30_000
                    instanceFollowRedirects = true
                }
                if (connection.responseCode !in 200..299) {
                    Log.w(TAG, "PDF HTTP ${connection.responseCode} for $pdfUrl")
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
            val files = cacheDir.listFiles()?.filter { it.isFile && it.name.endsWith(".pdf") } ?: return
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
    }
}
