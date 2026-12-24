package com.azista.dr_publish

import android.content.Context
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.SurfaceTexture
import android.media.MediaPlayer
import android.net.Uri
import android.view.Gravity
import android.view.Surface
import android.view.TextureView
import android.view.View
import android.widget.FrameLayout
import android.widget.ProgressBar
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.util.concurrent.CopyOnWriteArraySet

object NativeVideoPlaybackController {
    private val listeners = CopyOnWriteArraySet<(Boolean) -> Unit>()

    @Volatile
    private var activityResumed = true

    @Volatile
    private var screenOn = true

    val shouldPlay: Boolean
        get() = activityResumed && screenOn

    fun register(listener: (Boolean) -> Unit) {
        listeners.add(listener)
    }

    fun unregister(listener: (Boolean) -> Unit) {
        listeners.remove(listener)
    }

    fun setActivityResumed(resumed: Boolean) {
        activityResumed = resumed
        notifyAllListeners()
    }

    fun setScreenOn(on: Boolean) {
        screenOn = on
        notifyAllListeners()
    }

    private fun notifyAllListeners() {
        val play = shouldPlay
        for (listener in listeners) {
            listener(play)
        }
    }
}

class NativeVideoViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val params = args as? Map<*, *>
        val url = params?.get("url")?.toString() ?: ""
        val loop = params?.get("loop") as? Boolean ?: true
        val fitMode = params?.get("fitMode")?.toString() ?: "contain"
        return NativeVideoPlatformView(context, url, loop, fitMode)
    }
}

private class NativeVideoPlatformView(
    private val context: Context,
    private val url: String,
    private val loop: Boolean,
    private val fitMode: String
) : PlatformView, TextureView.SurfaceTextureListener {
    private var mediaPlayer: MediaPlayer? = null
    private var renderSurface: Surface? = null
    private var currentVideoWidth = 0
    private var currentVideoHeight = 0
    private var currentSource: String? = null
    private var playbackFailedWhileStreaming = false
    private var isPrepared = false
    private var disposed = false

    private val playbackStateListener: (Boolean) -> Unit = { shouldPlay ->
        val player = mediaPlayer
        if (!disposed && isPrepared && player != null) {
            try {
                if (shouldPlay) {
                    if (!player.isPlaying) {
                        player.start()
                    }
                    updateAspectTransform(textureView.width, textureView.height)
                } else {
                    if (player.isPlaying) {
                        player.pause()
                    }
                }
            } catch (_: Exception) {
            }
        }
    }

    private val container = FrameLayout(context).apply {
        setBackgroundColor(Color.BLACK)
        isClickable = false
        isFocusable = false
        isFocusableInTouchMode = false
    }

    private val textureView = TextureView(context).apply {
        layoutParams = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT,
            Gravity.CENTER
        )
        isClickable = false
        isFocusable = false
        isFocusableInTouchMode = false
    }

    private val loadingSpinner = ProgressBar(context).apply {
        layoutParams = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.WRAP_CONTENT,
            FrameLayout.LayoutParams.WRAP_CONTENT,
            Gravity.CENTER
        )
        visibility = View.VISIBLE
    }

    init {
        textureView.surfaceTextureListener = this
        container.addView(textureView)
        container.addView(loadingSpinner)
        NativeVideoPlaybackController.register(playbackStateListener)
    }

    override fun onSurfaceTextureAvailable(surfaceTexture: SurfaceTexture, width: Int, height: Int) {
        if (disposed || url.isEmpty()) {
            loadingSpinner.visibility = View.GONE
            return
        }

        // Play immediately from local cache (compressed 720p preferred) if available,
        // otherwise start streaming while downloading & compressing high-res video in background.
        val cached = VideoCacheCompressor.getCachedFile(context, url)
        val initialSource = cached?.absolutePath ?: url
        startPlayback(surfaceTexture, initialSource, isLocalFile = cached != null)

        val alreadyCompressed = cached != null && cached.name.endsWith("_720p.mp4")
        if (!alreadyCompressed) {
            VideoCacheCompressor.prepareOptimizedVideo(context, url) { optimizedFile, wasCompressed ->
                if (disposed || optimizedFile == null || !optimizedFile.exists()) return@prepareOptimizedVideo
                val activeTexture = textureView.surfaceTexture ?: return@prepareOptimizedVideo
                val shouldSwap = playbackFailedWhileStreaming ||
                    (wasCompressed && currentSource != optimizedFile.absolutePath)
                if (shouldSwap && playbackFailedWhileStreaming) {
                    playbackFailedWhileStreaming = false
                    startPlayback(activeTexture, optimizedFile.absolutePath, isLocalFile = true)
                }
            }
        }
    }

    override fun onSurfaceTextureSizeChanged(surfaceTexture: SurfaceTexture, width: Int, height: Int) {
        updateAspectTransform(width, height)
    }

    override fun onSurfaceTextureDestroyed(surfaceTexture: SurfaceTexture): Boolean {
        releasePlayer()
        return true
    }

    override fun onSurfaceTextureUpdated(surfaceTexture: SurfaceTexture) {}

    private fun startPlayback(
        surfaceTexture: SurfaceTexture,
        source: String,
        isLocalFile: Boolean
    ) {
        releasePlayer()
        if (disposed || source.isEmpty()) return

        currentSource = source
        isPrepared = false
        val surface = Surface(surfaceTexture)
        renderSurface = surface
        try {
            val player = MediaPlayer().apply {
                setSurface(surface)
                if (isLocalFile) {
                    setDataSource(source)
                } else {
                    setDataSource(context, Uri.parse(source))
                }
                isLooping = loop
                setOnVideoSizeChangedListener { _, w, h ->
                    currentVideoWidth = w
                    currentVideoHeight = h
                    updateAspectTransform(textureView.width, textureView.height)
                }
                setOnPreparedListener { mp ->
                    if (disposed) return@setOnPreparedListener
                    isPrepared = true
                    loadingSpinner.visibility = View.GONE
                    mp.isLooping = loop
                    if (NativeVideoPlaybackController.shouldPlay) {
                        mp.start()
                    }
                }
                setOnCompletionListener { mp ->
                    if (loop && !disposed) {
                        try {
                            mp.seekTo(0)
                            mp.start()
                        } catch (_: Exception) {
                        }
                    }
                }
                setOnErrorListener { _, _, _ ->
                    if (!isLocalFile) {
                        // Wait for background download + 720p compression to finish, then play.
                        playbackFailedWhileStreaming = true
                        loadingSpinner.visibility = View.VISIBLE
                    } else {
                        loadingSpinner.visibility = View.GONE
                    }
                    true
                }
                prepareAsync()
            }
            mediaPlayer = player
        } catch (_: Exception) {
            releasePlayer()
            if (!isLocalFile) {
                playbackFailedWhileStreaming = true
                loadingSpinner.visibility = View.VISIBLE
            }
        }
    }

    private fun updateAspectTransform(viewWidth: Int, viewHeight: Int) {
        if (viewWidth <= 0 || viewHeight <= 0 || currentVideoWidth <= 0 || currentVideoHeight <= 0) return
        val matrix = Matrix()
        if (fitMode == "fill") {
            textureView.setTransform(matrix)
            return
        }
        val viewRatio = viewWidth.toFloat() / viewHeight.toFloat()
        val videoRatio = currentVideoWidth.toFloat() / currentVideoHeight.toFloat()
        var scaleX = 1f
        var scaleY = 1f
        if (fitMode == "cover") {
            if (videoRatio > viewRatio) {
                scaleX = videoRatio / viewRatio
            } else {
                scaleY = viewRatio / videoRatio
            }
        } else {
            if (videoRatio > viewRatio) {
                scaleY = viewRatio / videoRatio
            } else {
                scaleX = videoRatio / viewRatio
            }
        }
        matrix.setScale(scaleX, scaleY, viewWidth / 2f, viewHeight / 2f)
        textureView.setTransform(matrix)
    }

    private fun releasePlayer() {
        isPrepared = false
        try {
            mediaPlayer?.stop()
        } catch (_: Exception) {
        }
        try {
            mediaPlayer?.release()
        } catch (_: Exception) {
        }
        mediaPlayer = null
        try {
            renderSurface?.release()
        } catch (_: Exception) {
        }
        renderSurface = null
    }

    override fun getView(): View = container

    override fun dispose() {
        disposed = true
        NativeVideoPlaybackController.unregister(playbackStateListener)
        releasePlayer()
    }
}
