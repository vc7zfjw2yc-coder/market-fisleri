package com.alikiyak.marketfis

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.util.Base64
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import org.json.JSONObject
import android.net.Uri
import android.os.Bundle
import android.webkit.JavascriptInterface
import android.webkit.PermissionRequest
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Toast

// Market Fişlerim (Android) — Yönetici: Ali Kıyak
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
        @JavascriptInterface fun ocr(b64: String) {
            try {
                val bytes = Base64.decode(b64, Base64.DEFAULT)
                val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                if (bmp == null) { js("ocrHata", "fotoğraf açılamadı"); return }
                TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                    .process(InputImage.fromBitmap(bmp, 0))
                    .addOnSuccessListener { js("ocrSonuc", satirla(it)) }
                    .addOnFailureListener { js("ocrHata", it.message ?: "bilinmeyen hata") }
            } catch (e: Exception) { js("ocrHata", e.message ?: "bilinmeyen hata") }
        }
        @JavascriptInterface fun copy(metin: String) {
            runOnUiThread {
                getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("Fiş yedeği", metin))
                Toast.makeText(this@MainActivity, "Yedek kopyalandı", Toast.LENGTH_SHORT).show()
            }
        }
    }

    private fun js(fn: String, metin: String) {
        runOnUiThread { web.evaluateJavascript("window.$fn && window.$fn(${JSONObject.quote(metin)})", null) }
    }

    // Fişte aynı hizadaki yazıları (ürün adı ve fiyatı) tek satırda birleştirir
    private fun satirla(t: Text): String {
        data class S(val yazi: String, val y: Float, val h: Float, val x: Int)
        val hepsi = t.textBlocks.flatMap { b -> b.lines.mapNotNull { l ->
            l.boundingBox?.let { S(l.text, it.exactCenterY(), it.height().toFloat(), it.left) } } }.sortedBy { it.y }
        val gruplar = mutableListOf<MutableList<S>>()
        for (s in hepsi) {
            val g = gruplar.lastOrNull()
            if (g != null) {
                val gy = g.map { it.y }.average().toFloat(); val gh = g.maxOf { it.h }
                if (Math.abs(s.y - gy) < 0.5f * maxOf(s.h, gh)) { g.add(s); continue }
            }
            gruplar.add(mutableListOf(s))
        }
        return gruplar.joinToString("\n") { g -> g.sortedBy { it.x }.joinToString("  ") { it.yazi } }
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
