package com.azista.dr_publish

import android.content.Context
import android.graphics.Color
import android.net.Uri
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.VideoView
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
    context: Context,
    private val url: String,
    private val loop: Boolean
) : PlatformView {
    private var wasHidden = false

    private val container = object : FrameLayout(context) {
        override fun onWindowVisibilityChanged(visibility: Int) {
            super.onWindowVisibilityChanged(visibility)
            if (visibility != View.VISIBLE) {
                wasHidden = true
                if (videoView.isPlaying) {
                    videoView.pause()
                }
            } else if (wasHidden) {
                wasHidden = false
                if (url.isNotEmpty() && !videoView.isPlaying) {
                    post {
                        if (!videoView.isPlaying) {
                            videoView.setVideoURI(Uri.parse(url))
                        }
                    }
                }
            }
        }
    }.apply {
        setBackgroundColor(Color.BLACK)
        isClickable = false
        isFocusable = false
        isFocusableInTouchMode = false
    }

    private val videoView = VideoView(context).apply {
        layoutParams = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT,
            Gravity.CENTER
        )
        isClickable = false
        isFocusable = false
        isFocusableInTouchMode = false
        setOnTouchListener { _, _ -> false }
    }

    init {
        container.addView(videoView)
        if (url.isNotEmpty()) {
            videoView.setVideoURI(Uri.parse(url))
            videoView.setOnPreparedListener { mp ->
                mp.isLooping = loop
                videoView.start()
            }
            videoView.setOnCompletionListener { mp ->
                if (loop) {
                    try {
                        mp.seekTo(0)
                    } catch (_: Exception) {
                    }
                    videoView.start()
                }
            }
            videoView.setOnErrorListener { _, _, _ -> true }
        }
    }

    override fun getView(): View = container

    override fun dispose() {
        videoView.stopPlayback()
    }
}
