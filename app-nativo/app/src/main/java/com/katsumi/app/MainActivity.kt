package com.katsumi.app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.Button
import android.widget.LinearLayout
import android.widget.Toast

class MainActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        if (Build.VERSION.SDK_INT >= 33) {
            requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 1)
        }
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(48, 96, 48, 48)
        }
        box.addView(Button(this).apply {
            text = "Mostrar Katsumi"
            setOnClickListener { mostrar() }
        })
        box.addView(Button(this).apply {
            text = "Fechar Katsumi"
            setOnClickListener { stopService(Intent(context, OverlayService::class.java)) }
        })
        setContentView(box)
    }

    private fun mostrar() {
        if (!Settings.canDrawOverlays(this)) {
            Toast.makeText(this, "Permita sobrepor outros apps e volte", Toast.LENGTH_LONG).show()
            startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
            return
        }
        startForegroundService(Intent(this, OverlayService::class.java))
    }
}
