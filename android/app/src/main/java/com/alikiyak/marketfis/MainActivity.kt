package com.alikiyak.marketfis

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.webkit.JavascriptInterface
import android.webkit.PermissionRequest
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Toast

// Market Fişlerim (Android) — Design: Ali Kıyak
// İnternetsiz çalışır; fişler telefonda saklanır.
class MainActivity : Activity() {
    private lateinit var web: WebView
    private var bekleyenIzin: PermissionRequest? = null
    private var dosyaCevap: ValueCallback<Array<Uri>>? = null

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        web = WebView(this)
        with(web.settings) {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = true
            mediaPlaybackRequiresUserGesture = false
        }
        web.webViewClient = WebViewClient()
        web.webChromeClient = object : WebChromeClient() {
            override fun onPermissionRequest(request: PermissionRequest) {
                runOnUiThread {
                    if (!request.resources.contains(PermissionRequest.RESOURCE_VIDEO_CAPTURE)) { request.deny(); return@runOnUiThread }
                    if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
                        request.grant(arrayOf(PermissionRequest.RESOURCE_VIDEO_CAPTURE))
                    } else {
                        bekleyenIzin = request
                        requestPermissions(arrayOf(Manifest.permission.CAMERA), 11)
                    }
                }
            }

            override fun onShowFileChooser(w: WebView, cb: ValueCallback<Array<Uri>>, p: FileChooserParams): Boolean {
                dosyaCevap?.onReceiveValue(null)
                dosyaCevap = cb
                val i = Intent(Intent.ACTION_GET_CONTENT).apply { addCategory(Intent.CATEGORY_OPENABLE); type = "image/*" }
                return try { startActivityForResult(Intent.createChooser(i, "Fiş fotoğrafı seç"), 12); true }
                catch (_: Exception) { dosyaCevap = null; false }
            }
        }
        web.addJavascriptInterface(Kopru(), "FisAndroid")
        setContentView(web)
        web.loadUrl("file:///android_asset/index.html")
    }

    inner class Kopru {
        @JavascriptInterface fun copy(metin: String) {
            runOnUiThread {
                getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("Fiş yedeği", metin))
                Toast.makeText(this@MainActivity, "Yedek kopyalandı", Toast.LENGTH_SHORT).show()
            }
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 11) {
            val r = bekleyenIzin; bekleyenIzin = null
            if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) r?.grant(arrayOf(PermissionRequest.RESOURCE_VIDEO_CAPTURE))
            else { r?.deny(); Toast.makeText(this, "Karekod okumak için kamera izni gerekli", Toast.LENGTH_LONG).show() }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 12) {
            val u = data?.data
            dosyaCevap?.onReceiveValue(if (resultCode == RESULT_OK && u != null) arrayOf(u) else null)
            dosyaCevap = null
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        web.evaluateJavascript("(window.vGeri && window.vGeri()) ? 'e' : 'h'") { r ->
            if (r == null || !r.contains("e")) {
                @Suppress("DEPRECATION")
                super.onBackPressed()
            }
        }
    }

    override fun onResume() { super.onResume(); web.onResume() }
    override fun onPause() { super.onPause(); web.onPause() }
}
