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
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class NativeVideoViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val params = args as? Map<*, *>
        val url = params?.get("url")?.toString() ?: ""
        val loop = params?.get("loop") as? Boolean ?: true
        return NativeVideoPlatformView(context, url, loop)
    }
}

private class NativeVideoPlatformView(
    private val context: Context,
    private val url: String,
    private val loop: Boolean
) : PlatformView, TextureView.SurfaceTextureListener {
    private var mediaPlayer: MediaPlayer? = null
    private var renderSurface: Surface? = null
    private var currentVideoWidth = 0
    private var currentVideoHeight = 0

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

    init {
        textureView.surfaceTextureListener = this
        container.addView(textureView)
    }

    override fun onSurfaceTextureAvailable(surfaceTexture: SurfaceTexture, width: Int, height: Int) {
        startPlayback(surfaceTexture)
    }

    override fun onSurfaceTextureSizeChanged(surfaceTexture: SurfaceTexture, width: Int, height: Int) {
        updateAspectTransform(width, height)
    }

    override fun onSurfaceTextureDestroyed(surfaceTexture: SurfaceTexture): Boolean {
        releasePlayer()
        return true
    }

    override fun onSurfaceTextureUpdated(surfaceTexture: SurfaceTexture) {}

    private fun startPlayback(surfaceTexture: SurfaceTexture) {
        releasePlayer()
        if (url.isEmpty()) return

        val surface = Surface(surfaceTexture)
        renderSurface = surface
        try {
            val player = MediaPlayer().apply {
                setSurface(surface)
                setDataSource(context, Uri.parse(url))
                isLooping = loop
                setOnVideoSizeChangedListener { _, w, h ->
                    currentVideoWidth = w
                    currentVideoHeight = h
                    updateAspectTransform(textureView.width, textureView.height)
                }
                setOnPreparedListener { mp ->
                    mp.isLooping = loop
                    mp.start()
                }
                setOnCompletionListener { mp ->
                    if (loop) {
                        try {
                            mp.seekTo(0)
                            mp.start()
                        } catch (_: Exception) {
                        }
                    }
                }
                setOnErrorListener { _, _, _ -> true }
                prepareAsync()
            }
            mediaPlayer = player
        } catch (_: Exception) {
            releasePlayer()
        }
    }

    private fun updateAspectTransform(viewWidth: Int, viewHeight: Int) {
        if (viewWidth <= 0 || viewHeight <= 0 || currentVideoWidth <= 0 || currentVideoHeight <= 0) return
        val viewRatio = viewWidth.toFloat() / viewHeight.toFloat()
        val videoRatio = currentVideoWidth.toFloat() / currentVideoHeight.toFloat()
        var scaleX = 1f
        var scaleY = 1f
        if (videoRatio > viewRatio) {
            scaleY = viewRatio / videoRatio
        } else {
            scaleX = videoRatio / viewRatio
        }
        val matrix = Matrix()
        matrix.setScale(scaleX, scaleY, viewWidth / 2f, viewHeight / 2f)
        textureView.setTransform(matrix)
    }

    private fun releasePlayer() {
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
        releasePlayer()
    }
}
