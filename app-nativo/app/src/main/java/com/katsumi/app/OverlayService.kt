package com.katsumi.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.os.IBinder
import android.view.Gravity
import android.view.MotionEvent
import android.view.WindowManager
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.webkit.WebViewAssetLoader

class OverlayService : Service() {
    private var web: WebView? = null
    private val wm by lazy { getSystemService(WindowManager::class.java) }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("k", "Katsumi", NotificationManager.IMPORTANCE_LOW))
        startForeground(1, Notification.Builder(this, "k")
            .setContentTitle("Katsumi ativa")
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .build())
        if (web == null) criar()
        return START_NOT_STICKY
    }

    private fun criar() {
        val d = resources.displayMetrics.density
        val lp = WindowManager.LayoutParams(
            (180 * d).toInt(), (320 * d).toInt(),
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT
        ).apply { gravity = Gravity.TOP or Gravity.START; x = 40; y = 300 }

        val loader = WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", WebViewAssetLoader.AssetsPathHandler(this))
            .build()
        val v = WebView(this)
        v.settings.javaScriptEnabled = true
        v.setBackgroundColor(Color.TRANSPARENT)
        v.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest) =
                loader.shouldInterceptRequest(request.url)
        }

        var startX = 0
        var startY = 0
        var touchX = 0f
        var touchY = 0f
        v.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    startX = lp.x; startY = lp.y; touchX = e.rawX; touchY = e.rawY
                }
                MotionEvent.ACTION_MOVE -> {
                    lp.x = startX + (e.rawX - touchX).toInt()
                    lp.y = startY + (e.rawY - touchY).toInt()
                    wm.updateViewLayout(v, lp)
                }
            }
            true
        }
        v.loadUrl("https://appassets.androidplatform.net/assets/index.html")
        wm.addView(v, lp)
        web = v
    }

    override fun onDestroy() {
        web?.let { wm.removeView(it); it.destroy() }
        web = null
        super.onDestroy()
    }
}
