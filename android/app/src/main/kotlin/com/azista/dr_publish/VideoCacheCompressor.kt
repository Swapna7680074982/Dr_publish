package com.azista.dr_publish

import android.content.Context
import android.graphics.SurfaceTexture
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.opengl.Matrix
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.Surface
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Downloads, caches, and automatically compresses high-resolution videos (> 1280px
 * or > 4 Mbps) to H.264 720p on-device using MediaCodec + EGL + MediaMuxer so low-end
 * signage boxes can play them smoothly.
 */
object VideoCacheCompressor {
    private const val TAG = "DrPublishVideoOpt"
    private const val MAX_DIMENSION = 1280
    private const val HIGH_BITRATE_THRESHOLD = 4_000_000
    private const val TARGET_BITRATE = 2_500_000
    private const val TARGET_FRAME_RATE = 30
    private const val I_FRAME_INTERVAL = 2
    private const val MAX_CACHE_BYTES = 1024L * 1024L * 1024L

    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private val imageExecutor = Executors.newSingleThreadExecutor()
    private val inFlightCallbacks = ConcurrentHashMap<String, MutableList<(File?, Boolean) -> Unit>>()
    private val inFlightImages = ConcurrentHashMap<String, Boolean>()

    private fun sha256Hex(input: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(input.toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { "%02x".format(it) }.take(24)
    }

    /** Persistent directory (filesDir) so Android does not evict offline signage videos. */
    private fun cacheDir(context: Context): File =
        File(context.applicationContext.filesDir, "video_cache").apply { mkdirs() }

    private fun legacyCacheDir(context: Context): File =
        File(context.applicationContext.cacheDir, "video_cache")

    private fun imageCacheDir(context: Context): File =
        File(context.applicationContext.filesDir, "image_cache").apply { mkdirs() }

    private fun imageExtension(url: String): String {
        val clean = url.substringBefore('?').substringBefore('#').lowercase()
        return when {
            clean.endsWith(".png") -> ".png"
            clean.endsWith(".webp") -> ".webp"
            clean.endsWith(".gif") -> ".gif"
            clean.endsWith(".jpeg") -> ".jpeg"
            else -> ".jpg"
        }
    }

    private fun findImageFile(dir: File, key: String): File? {
        val exts = arrayOf(".jpg", ".jpeg", ".png", ".webp", ".gif")
        for (ext in exts) {
            val f = File(dir, "$key$ext")
            if (f.exists() && f.length() > 0L) return f
        }
        return null
    }

    /**
     * Returns an immediately usable local file if already cached (preferring the
     * compressed 720p file over the raw original). Also migrates legacy cacheDir files.
     */
    fun getCachedFile(context: Context, url: String): File? {
        if (url.isBlank()) return null
        val key = sha256Hex(url)
        val dir = cacheDir(context)
        val compressed = File(dir, "${key}_720p.mp4")
        if (compressed.exists() && compressed.length() > 0L) {
            compressed.setLastModified(System.currentTimeMillis())
            return compressed
        }
        val raw = File(dir, "${key}.mp4")
        if (raw.exists() && raw.length() > 0L) {
            raw.setLastModified(System.currentTimeMillis())
            return raw
        }
        // Check legacy cacheDir and promote into persistent filesDir if present.
        val legacyDir = legacyCacheDir(context)
        if (legacyDir.exists()) {
            val legacyCompressed = File(legacyDir, "${key}_720p.mp4")
            if (legacyCompressed.exists() && legacyCompressed.length() > 0L) {
                if (legacyCompressed.renameTo(compressed) || runCatching {
                        legacyCompressed.copyTo(compressed, overwrite = true)
                        legacyCompressed.delete()
                        true
                    }.getOrDefault(false)
                ) {
                    return compressed
                }
            }
            val legacyRaw = File(legacyDir, "${key}.mp4")
            if (legacyRaw.exists() && legacyRaw.length() > 0L) {
                if (legacyRaw.renameTo(raw) || runCatching {
                        legacyRaw.copyTo(raw, overwrite = true)
                        legacyRaw.delete()
                        true
                    }.getOrDefault(false)
                ) {
                    return raw
                }
            }
        }
        return null
    }

    /**
     * True if a local video file is already downloaded AND either compressed to 720p
     * or verified as not needing compression.
     */
    fun isVideoReady(context: Context, url: String): Boolean {
        if (url.isBlank()) return false
        val key = sha256Hex(url)
        val dir = cacheDir(context)
        val compressed = File(dir, "${key}_720p.mp4")
        if (compressed.exists() && compressed.length() > 0L) return true
        val raw = File(dir, "${key}.mp4")
        val readyMarker = File(dir, "${key}.ready")
        return raw.exists() && raw.length() > 0L && readyMarker.exists()
    }

    /** Returns a map of url -> localPath for all already-cached videos and images. */
    fun getCachedMediaPaths(
        context: Context,
        videoUrls: List<String>,
        imageUrls: List<String>
    ): Map<String, String> {
        val result = mutableMapOf<String, String>()
        for (url in videoUrls) {
            if (url.isBlank()) continue
            getCachedFile(context, url)?.let { result[url] = it.absolutePath }
        }
        val imgDir = imageCacheDir(context)
        for (url in imageUrls) {
            if (url.isBlank()) continue
            val key = sha256Hex(url)
            findImageFile(imgDir, key)?.let { result[url] = it.absolutePath }
        }
        return result
    }

    /**
     * Replaces stale cached media not in [videoUrls]/[imageUrls] and starts background
     * downloads for any missing videos/images. Calls [onUpdated] on the main thread when
     * any new file becomes cached.
     */
    fun syncPlaylistMedia(
        context: Context,
        videoUrls: List<String>,
        imageUrls: List<String>,
        onUpdated: () -> Unit
    ): Map<String, String> {
        val appContext = context.applicationContext
        val cleanVideos = videoUrls.map { it.trim() }.filter { it.isNotEmpty() }.distinct()
        val cleanImages = imageUrls.map { it.trim() }.filter { it.isNotEmpty() }.distinct()

        val activeVideoKeys = cleanVideos.map { sha256Hex(it) }.toSet()
        val activeImageKeys = cleanImages.map { sha256Hex(it) }.toSet()

        // Remove stale videos no longer in the new playlist.
        val vDir = cacheDir(appContext)
        vDir.listFiles()?.forEach { file ->
            if (!file.isFile) return@forEach
            val name = file.name
            val key = name.substringBefore('_').substringBefore('.')
            if (key !in activeVideoKeys && !inFlightCallbacks.containsKey(key)) {
                file.delete()
            }
        }
        // Clean legacy cacheDir too so stale videos don't linger.
        val legacyDir = legacyCacheDir(appContext)
        if (legacyDir.exists()) {
            legacyDir.listFiles()?.forEach { file ->
                if (!file.isFile) return@forEach
                val key = file.name.substringBefore('_').substringBefore('.')
                if (key !in activeVideoKeys) {
                    file.delete()
                }
            }
        }

        // Remove stale images no longer in the new playlist.
        val iDir = imageCacheDir(appContext)
        iDir.listFiles()?.forEach { file ->
            if (!file.isFile) return@forEach
            val key = file.name.substringBefore('.')
            if (key !in activeImageKeys && !inFlightImages.containsKey(key)) {
                file.delete()
            }
        }

        // Pre-download & cache all videos missing or not yet verified.
        for (url in cleanVideos) {
            if (!isVideoReady(appContext, url)) {
                prepareOptimizedVideo(appContext, url) { file, _ ->
                    if (file != null && file.exists()) {
                        onUpdated()
                    }
                }
            }
        }

        // Pre-download & cache all images missing locally.
        for (url in cleanImages) {
            val key = sha256Hex(url)
            if (findImageFile(iDir, key) == null && inFlightImages.putIfAbsent(key, true) == null) {
                imageExecutor.execute {
                    try {
                        val target = File(iDir, "$key${imageExtension(url)}")
                        downloadToFile(url, target)
                        if (target.exists() && target.length() > 0L) {
                            mainHandler.post { onUpdated() }
                        }
                    } catch (e: Exception) {
                        Log.w(TAG, "Image cache failed for $url: ${e.message}")
                    } finally {
                        inFlightImages.remove(key)
                    }
                }
            }
        }

        return getCachedMediaPaths(appContext, cleanVideos, cleanImages)
    }

    /** Deletes all locally cached videos and images (called on logout). */
    fun clearAllMedia(context: Context) {
        val appContext = context.applicationContext
        cacheDir(appContext).listFiles()?.forEach { if (it.isFile) it.delete() }
        imageCacheDir(appContext).listFiles()?.forEach { if (it.isFile) it.delete() }
        val legacyDir = legacyCacheDir(appContext)
        if (legacyDir.exists()) {
            legacyDir.listFiles()?.forEach { if (it.isFile) it.delete() }
        }
    }

    /**
     * Downloads the video if needed and compresses it when resolution > 1280px or
     * bitrate > 4 Mbps. Invokes [onReady] on the main thread with `(file, wasCompressed)`.
     */
    fun prepareOptimizedVideo(
        context: Context,
        url: String,
        onReady: (File?, Boolean) -> Unit
    ) {
        if (url.isBlank()) {
            onReady(null, false)
            return
        }
        val appContext = context.applicationContext
        val key = sha256Hex(url)
        val dir = cacheDir(appContext)
        val compressedFile = File(dir, "${key}_720p.mp4")
        if (compressedFile.exists() && compressedFile.length() > 0L) {
            compressedFile.setLastModified(System.currentTimeMillis())
            onReady(compressedFile, true)
            return
        }

        val list = inFlightCallbacks.getOrPut(key) { mutableListOf() }
        val shouldStart: Boolean
        synchronized(list) {
            shouldStart = list.isEmpty()
            list.add(onReady)
        }
        if (!shouldStart) return

        executor.execute {
            var resultFile: File? = null
            var wasCompressed = false
            try {
                val rawFile = File(dir, "${key}.mp4")
                if (!rawFile.exists() || rawFile.length() == 0L) {
                    downloadToFile(url, rawFile)
                }
                if (!rawFile.exists() || rawFile.length() == 0L) {
                    resultFile = null
                } else {
                    val info = probeVideo(rawFile)
                    val needsCompression = info != null &&
                        (max(info.width, info.height) > MAX_DIMENSION || info.bitrate > HIGH_BITRATE_THRESHOLD)

                    if (!needsCompression) {
                        resultFile = rawFile
                        wasCompressed = false
                        runCatching { File(dir, "${key}.ready").writeText("ok") }
                    } else {
                        Log.i(
                            TAG,
                            "Compressing high-res video ${info.width}x${info.height} @ ${info.bitrate}bps"
                        )
                        val tempOut = File(dir, "${key}_720p.tmp")
                        val success = try {
                            transcodeTo720p(rawFile, tempOut, info)
                        } catch (e: Exception) {
                            Log.w(TAG, "Compression failed, falling back to original: ${e.message}")
                            tempOut.delete()
                            false
                        }
                        if (success && isValidVideo(tempOut)) {
                            if (compressedFile.exists()) compressedFile.delete()
                            if (!tempOut.renameTo(compressedFile)) {
                                tempOut.copyTo(compressedFile, overwrite = true)
                                tempOut.delete()
                            }
                            rawFile.delete()
                            resultFile = compressedFile
                            wasCompressed = true
                            Log.i(
                                TAG,
                                "Compression complete: ${compressedFile.length() / 1024} KB"
                            )
                        } else {
                            tempOut.delete()
                            resultFile = rawFile
                            wasCompressed = false
                        }
                    }
                }
                trimCacheIfNeeded(dir)
            } catch (e: Exception) {
                Log.w(TAG, "Video prepare failed for $url: ${e.message}")
                val rawFallback = File(dir, "${key}.mp4")
                if (rawFallback.exists() && rawFallback.length() > 0L) {
                    resultFile = rawFallback
                }
            } finally {
                val callbacks = synchronized(list) {
                    val copy = list.toList()
                    list.clear()
                    inFlightCallbacks.remove(key)
                    copy
                }
                mainHandler.post {
                    for (cb in callbacks) {
                        cb(resultFile, wasCompressed)
                    }
                }
            }
        }
    }

    private data class VideoProbe(
        val width: Int,
        val height: Int,
        val rotation: Int,
        val bitrate: Int
    )

    private fun probeVideo(file: File): VideoProbe? {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(file.absolutePath)
            val width = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                ?.toIntOrNull() ?: 0
            val height = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                ?.toIntOrNull() ?: 0
            val rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                ?.toIntOrNull() ?: 0
            val bitrate = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE)
                ?.toIntOrNull() ?: 0
            if (width <= 0 || height <= 0) null else VideoProbe(width, height, rotation, bitrate)
        } catch (_: Exception) {
            null
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun isValidVideo(file: File): Boolean {
        if (!file.exists() || file.length() < 1024L) return false
        return probeVideo(file) != null
    }

    private fun downloadToFile(videoUrl: String, targetFile: File) {
        val tempFile = File(targetFile.parentFile, "${targetFile.name}.tmp")
        var connection: HttpURLConnection? = null
        try {
            connection = (URL(videoUrl).openConnection() as HttpURLConnection).apply {
                connectTimeout = 20_000
                readTimeout = 45_000
                instanceFollowRedirects = true
            }
            if (connection.responseCode !in 200..299) {
                throw IllegalStateException("HTTP ${connection.responseCode}")
            }
            connection.inputStream.use { input ->
                FileOutputStream(tempFile).use { output ->
                    val buffer = ByteArray(32 * 1024)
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
                return
            }
            if (targetFile.exists()) targetFile.delete()
            if (!tempFile.renameTo(targetFile)) {
                tempFile.copyTo(targetFile, overwrite = true)
                tempFile.delete()
            }
        } catch (e: Exception) {
            tempFile.delete()
            throw e
        } finally {
            connection?.disconnect()
        }
    }

    private fun evenDown(value: Int): Int = (value / 2) * 2

    private fun transcodeTo720p(inputFile: File, outputFile: File, probe: VideoProbe): Boolean {
        val srcWidth = probe.width
        val srcHeight = probe.height

        val scale = min(1f, MAX_DIMENSION.toFloat() / max(srcWidth, srcHeight).toFloat())
        val dstWidth = evenDown((srcWidth * scale).roundToInt()).coerceAtLeast(16)
        val dstHeight = evenDown((srcHeight * scale).roundToInt()).coerceAtLeast(16)

        val videoExtractor = MediaExtractor()
        val audioExtractor = MediaExtractor()
        var decoder: MediaCodec? = null
        var encoder: MediaCodec? = null
        var muxer: MediaMuxer? = null
        var inputSurface: CodecInputSurface? = null
        var outputSurface: CodecOutputSurface? = null

        try {
            videoExtractor.setDataSource(inputFile.absolutePath)
            val videoTrackIndex = selectTrack(videoExtractor, "video/")
            if (videoTrackIndex < 0) return false
            videoExtractor.selectTrack(videoTrackIndex)
            val inputVideoFormat = videoExtractor.getTrackFormat(videoTrackIndex)
            val videoMime = inputVideoFormat.getString(MediaFormat.KEY_MIME) ?: return false

            audioExtractor.setDataSource(inputFile.absolutePath)
            val audioTrackIndex = selectTrack(audioExtractor, "audio/")
            val inputAudioFormat = if (audioTrackIndex >= 0) {
                val fmt = audioExtractor.getTrackFormat(audioTrackIndex)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime == MediaFormat.MIMETYPE_AUDIO_AAC) {
                    audioExtractor.selectTrack(audioTrackIndex)
                    fmt
                } else {
                    null
                }
            } else {
                null
            }

            val outputBitrate = if (probe.bitrate in 1 until TARGET_BITRATE) {
                probe.bitrate
            } else {
                TARGET_BITRATE
            }
            val outputFormat = MediaFormat.createVideoFormat(
                MediaFormat.MIMETYPE_VIDEO_AVC,
                dstWidth,
                dstHeight
            ).apply {
                setInteger(
                    MediaFormat.KEY_COLOR_FORMAT,
                    MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface
                )
                setInteger(MediaFormat.KEY_BIT_RATE, outputBitrate)
                setInteger(MediaFormat.KEY_FRAME_RATE, TARGET_FRAME_RATE)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, I_FRAME_INTERVAL)
            }

            encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
            encoder.configure(outputFormat, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            inputSurface = CodecInputSurface(encoder.createInputSurface())
            encoder.start()
            inputSurface.makeCurrent()

            outputSurface = CodecOutputSurface()
            decoder = MediaCodec.createDecoderByType(videoMime)
            decoder.configure(inputVideoFormat, outputSurface.surface, null, 0)
            decoder.start()

            muxer = MediaMuxer(outputFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            if (probe.rotation != 0) {
                try {
                    muxer.setOrientationHint(probe.rotation)
                } catch (_: Exception) {
                }
            }
            var muxerVideoTrack = -1
            var muxerAudioTrack = -1
            var muxerStarted = false

            val bufferInfo = MediaCodec.BufferInfo()
            var inputDone = false
            var decoderDone = false
            var encoderDone = false
            val timeoutUs = 10_000L

            while (!encoderDone) {
                if (!inputDone) {
                    val inIndex = decoder.dequeueInputBuffer(timeoutUs)
                    if (inIndex >= 0) {
                        val inBuffer = decoder.getInputBuffer(inIndex)
                        if (inBuffer != null) {
                            val sampleSize = videoExtractor.readSampleData(inBuffer, 0)
                            if (sampleSize < 0) {
                                decoder.queueInputBuffer(
                                    inIndex,
                                    0,
                                    0,
                                    0L,
                                    MediaCodec.BUFFER_FLAG_END_OF_STREAM
                                )
                                inputDone = true
                            } else {
                                decoder.queueInputBuffer(
                                    inIndex,
                                    0,
                                    sampleSize,
                                    videoExtractor.sampleTime,
                                    0
                                )
                                videoExtractor.advance()
                            }
                        }
                    }
                }

                // Drain encoder output
                while (true) {
                    val encStatus = encoder.dequeueOutputBuffer(bufferInfo, 0L)
                    if (encStatus == MediaCodec.INFO_TRY_AGAIN_LATER) {
                        break
                    } else if (encStatus == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        if (muxerStarted) break
                        muxerVideoTrack = muxer.addTrack(encoder.outputFormat)
                        if (inputAudioFormat != null) {
                            muxerAudioTrack = muxer.addTrack(inputAudioFormat)
                        }
                        muxer.start()
                        muxerStarted = true
                    } else if (encStatus >= 0) {
                        val encodedData = encoder.getOutputBuffer(encStatus)
                        if (encodedData != null && bufferInfo.size > 0 &&
                            (bufferInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0 &&
                            muxerStarted
                        ) {
                            encodedData.position(bufferInfo.offset)
                            encodedData.limit(bufferInfo.offset + bufferInfo.size)
                            muxer.writeSampleData(muxerVideoTrack, encodedData, bufferInfo)
                        }
                        encoder.releaseOutputBuffer(encStatus, false)
                        if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            encoderDone = true
                            break
                        }
                    }
                }

                if (!decoderDone) {
                    val decStatus = decoder.dequeueOutputBuffer(bufferInfo, timeoutUs)
                    if (decStatus >= 0) {
                        val doRender = bufferInfo.size > 0
                        decoder.releaseOutputBuffer(decStatus, doRender)
                        if (doRender) {
                            outputSurface.awaitNewImage()
                            outputSurface.drawImage()
                            inputSurface.setPresentationTime(bufferInfo.presentationTimeUs * 1000L)
                            inputSurface.swapBuffers()
                        }
                        if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            decoderDone = true
                            encoder.signalEndOfInputStream()
                        }
                    }
                }
            }

            // Copy AAC audio track directly without re-encoding
            if (muxerStarted && muxerAudioTrack >= 0) {
                val maxAudioSize = if (inputAudioFormat != null &&
                    inputAudioFormat.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)
                ) {
                    inputAudioFormat.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE).coerceAtLeast(64 * 1024)
                } else {
                    128 * 1024
                }
                val audioBuf = ByteBuffer.allocateDirect(maxAudioSize)
                val audioInfo = MediaCodec.BufferInfo()
                while (true) {
                    val size = audioExtractor.readSampleData(audioBuf, 0)
                    if (size < 0) break
                    audioInfo.offset = 0
                    audioInfo.size = size
                    audioInfo.presentationTimeUs = audioExtractor.sampleTime
                    audioInfo.flags = audioExtractor.sampleFlags
                    muxer.writeSampleData(muxerAudioTrack, audioBuf, audioInfo)
                    audioExtractor.advance()
                }
            }

            if (muxerStarted) {
                muxer.stop()
            }
            return muxerStarted && outputFile.exists() && outputFile.length() > 0L
        } finally {
            try {
                decoder?.stop()
            } catch (_: Exception) {
            }
            try {
                decoder?.release()
            } catch (_: Exception) {
            }
            try {
                encoder?.stop()
            } catch (_: Exception) {
            }
            try {
                encoder?.release()
            } catch (_: Exception) {
            }
            try {
                outputSurface?.release()
            } catch (_: Exception) {
            }
            try {
                inputSurface?.release()
            } catch (_: Exception) {
            }
            try {
                muxer?.release()
            } catch (_: Exception) {
            }
            try {
                videoExtractor.release()
            } catch (_: Exception) {
            }
            try {
                audioExtractor.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun selectTrack(extractor: MediaExtractor, mimePrefix: String): Int {
        for (i in 0 until extractor.trackCount) {
            val format = extractor.getTrackFormat(i)
            val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
            if (mime.startsWith(mimePrefix)) {
                return i
            }
        }
        return -1
    }

    private fun trimCacheIfNeeded(cacheDir: File) {
        val files = cacheDir.listFiles()?.filter { it.isFile && it.name.endsWith(".mp4") } ?: return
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

    private class CodecInputSurface(private val surface: Surface) {
        private var eglDisplay: EGLDisplay = EGL14.EGL_NO_DISPLAY
        private var eglContext: EGLContext = EGL14.EGL_NO_CONTEXT
        private var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE

        init {
            eglDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            if (eglDisplay == EGL14.EGL_NO_DISPLAY) {
                throw RuntimeException("Unable to get EGL14 display")
            }
            val version = IntArray(2)
            if (!EGL14.eglInitialize(eglDisplay, version, 0, version, 1)) {
                throw RuntimeException("Unable to initialize EGL14")
            }
            val attribList = intArrayOf(
                EGL14.EGL_RED_SIZE, 8,
                EGL14.EGL_GREEN_SIZE, 8,
                EGL14.EGL_BLUE_SIZE, 8,
                EGL14.EGL_ALPHA_SIZE, 8,
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                0x3142, 1, // EGL_RECORDABLE_ANDROID
                EGL14.EGL_NONE
            )
            val configs = arrayOfNulls<EGLConfig>(1)
            val numConfigs = IntArray(1)
            EGL14.eglChooseConfig(eglDisplay, attribList, 0, configs, 0, configs.size, numConfigs, 0)
            val contextAttribs = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE)
            eglContext = EGL14.eglCreateContext(
                eglDisplay,
                configs[0],
                EGL14.EGL_NO_CONTEXT,
                contextAttribs,
                0
            )
            val surfaceAttribs = intArrayOf(EGL14.EGL_NONE)
            eglSurface = EGL14.eglCreateWindowSurface(eglDisplay, configs[0], surface, surfaceAttribs, 0)
        }

        fun makeCurrent() {
            EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)
        }

        fun swapBuffers(): Boolean = EGL14.eglSwapBuffers(eglDisplay, eglSurface)

        fun setPresentationTime(nsecs: Long) {
            EGLExt.eglPresentationTimeANDROID(eglDisplay, eglSurface, nsecs)
        }

        fun release() {
            if (eglDisplay != EGL14.EGL_NO_DISPLAY) {
                EGL14.eglMakeCurrent(
                    eglDisplay,
                    EGL14.EGL_NO_SURFACE,
                    EGL14.EGL_NO_SURFACE,
                    EGL14.EGL_NO_CONTEXT
                )
                EGL14.eglDestroySurface(eglDisplay, eglSurface)
                EGL14.eglDestroyContext(eglDisplay, eglContext)
                EGL14.eglReleaseThread()
                EGL14.eglTerminate(eglDisplay)
            }
            surface.release()
            eglDisplay = EGL14.EGL_NO_DISPLAY
            eglContext = EGL14.EGL_NO_CONTEXT
            eglSurface = EGL14.EGL_NO_SURFACE
        }
    }

    private class CodecOutputSurface : SurfaceTexture.OnFrameAvailableListener {
        private val frameSyncObject = Object()
        private var frameAvailable = false
        private val textureRenderer = TextureRenderer()
        val surfaceTexture: SurfaceTexture
        val surface: Surface

        init {
            textureRenderer.surfaceCreated()
            surfaceTexture = SurfaceTexture(textureRenderer.textureId)
            surfaceTexture.setOnFrameAvailableListener(this)
            surface = Surface(surfaceTexture)
        }

        override fun onFrameAvailable(st: SurfaceTexture?) {
            synchronized(frameSyncObject) {
                frameAvailable = true
                frameSyncObject.notifyAll()
            }
        }

        fun awaitNewImage() {
            synchronized(frameSyncObject) {
                val deadline = System.currentTimeMillis() + 2_500L
                while (!frameAvailable) {
                    val remaining = deadline - System.currentTimeMillis()
                    if (remaining <= 0L) {
                        throw RuntimeException("Frame wait timed out")
                    }
                    frameSyncObject.wait(remaining)
                }
                frameAvailable = false
            }
            surfaceTexture.updateTexImage()
        }

        fun drawImage() {
            textureRenderer.drawFrame(surfaceTexture)
        }

        fun release() {
            surface.release()
            surfaceTexture.release()
        }
    }

    private class TextureRenderer {
        private val triangleVerticesData = floatArrayOf(
            -1.0f, -1.0f, 0f, 0f, 0f,
            1.0f, -1.0f, 0f, 1f, 0f,
            -1.0f, 1.0f, 0f, 0f, 1f,
            1.0f, 1.0f, 0f, 1f, 1f
        )
        private val triangleVertices: FloatBuffer = ByteBuffer
            .allocateDirect(triangleVerticesData.size * 4)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()
            .apply {
                put(triangleVerticesData)
                position(0)
            }
        private val mvpMatrix = FloatArray(16)
        private val stMatrix = FloatArray(16)
        private var program = 0
        private var muMVPMatrixHandle = 0
        private var muSTMatrixHandle = 0
        private var maPositionHandle = 0
        private var maTextureHandle = 0
        var textureId = -1
            private set

        fun surfaceCreated() {
            program = createProgram(VERTEX_SHADER, FRAGMENT_SHADER)
            maPositionHandle = GLES20.glGetAttribLocation(program, "aPosition")
            maTextureHandle = GLES20.glGetAttribLocation(program, "aTextureCoord")
            muMVPMatrixHandle = GLES20.glGetUniformLocation(program, "uMVPMatrix")
            muSTMatrixHandle = GLES20.glGetUniformLocation(program, "uSTMatrix")

            val textures = IntArray(1)
            GLES20.glGenTextures(1, textures, 0)
            textureId = textures[0]
            GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureId)
            GLES20.glTexParameterf(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
                GLES20.GL_TEXTURE_MIN_FILTER,
                GLES20.GL_LINEAR.toFloat()
            )
            GLES20.glTexParameterf(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
                GLES20.GL_TEXTURE_MAG_FILTER,
                GLES20.GL_LINEAR.toFloat()
            )
            GLES20.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
                GLES20.GL_TEXTURE_WRAP_S,
                GLES20.GL_CLAMP_TO_EDGE
            )
            GLES20.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
                GLES20.GL_TEXTURE_WRAP_T,
                GLES20.GL_CLAMP_TO_EDGE
            )
            Matrix.setIdentityM(mvpMatrix, 0)
        }

        fun drawFrame(st: SurfaceTexture) {
            st.getTransformMatrix(stMatrix)
            GLES20.glClearColor(0f, 0f, 0f, 1f)
            GLES20.glClear(GLES20.GL_DEPTH_BUFFER_BIT or GLES20.GL_COLOR_BUFFER_BIT)
            GLES20.glUseProgram(program)
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
            GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureId)

            triangleVertices.position(0)
            GLES20.glVertexAttribPointer(maPositionHandle, 3, GLES20.GL_FLOAT, false, 20, triangleVertices)
            GLES20.glEnableVertexAttribArray(maPositionHandle)
            triangleVertices.position(3)
            GLES20.glVertexAttribPointer(maTextureHandle, 2, GLES20.GL_FLOAT, false, 20, triangleVertices)
            GLES20.glEnableVertexAttribArray(maTextureHandle)

            GLES20.glUniformMatrix4fv(muMVPMatrixHandle, 1, false, mvpMatrix, 0)
            GLES20.glUniformMatrix4fv(muSTMatrixHandle, 1, false, stMatrix, 0)
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
            GLES20.glFinish()
        }

        private fun loadShader(shaderType: Int, source: String): Int {
            val shader = GLES20.glCreateShader(shaderType)
            GLES20.glShaderSource(shader, source)
            GLES20.glCompileShader(shader)
            return shader
        }

        private fun createProgram(vertexSource: String, fragmentSource: String): Int {
            val vertexShader = loadShader(GLES20.GL_VERTEX_SHADER, vertexSource)
            val pixelShader = loadShader(GLES20.GL_FRAGMENT_SHADER, fragmentSource)
            val prog = GLES20.glCreateProgram()
            GLES20.glAttachShader(prog, vertexShader)
            GLES20.glAttachShader(prog, pixelShader)
            GLES20.glLinkProgram(prog)
            return prog
        }

        companion object {
            private const val VERTEX_SHADER =
                "uniform mat4 uMVPMatrix;\n" +
                    "uniform mat4 uSTMatrix;\n" +
                    "attribute vec4 aPosition;\n" +
                    "attribute vec4 aTextureCoord;\n" +
                    "varying vec2 vTextureCoord;\n" +
                    "void main() {\n" +
                    "  gl_Position = uMVPMatrix * aPosition;\n" +
                    "  vTextureCoord = (uSTMatrix * aTextureCoord).xy;\n" +
                    "}\n"

            private const val FRAGMENT_SHADER =
                "#extension GL_OES_EGL_image_external : require\n" +
                    "precision mediump float;\n" +
                    "varying vec2 vTextureCoord;\n" +
                    "uniform samplerExternalOES sTexture;\n" +
                    "void main() {\n" +
                    "  gl_FragColor = texture2D(sTexture, vTextureCoord);\n" +
                    "}\n"
        }
    }
}
