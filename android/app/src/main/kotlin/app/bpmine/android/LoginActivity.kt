package app.bpmine.android

import android.annotation.SuppressLint
import android.app.Activity
import android.os.Bundle
import android.webkit.CookieManager
import android.webkit.WebView
import android.webkit.WebViewClient

class LoginActivity : Activity() {
    private var completed = false

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val cm = CookieManager.getInstance()
        cm.setAcceptCookie(true)

        val webView = WebView(this)
        cm.setAcceptThirdPartyCookies(webView, true)
        webView.settings.javaScriptEnabled = true
        webView.settings.domStorageEnabled = true

        webView.webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView?, url: String?) {
                if (completed || url == null) return
                if (url.startsWith("https://music.youtube.com")) {
                    val cookies = CookieManager.getInstance().getCookie("https://music.youtube.com") ?: ""
                    if (cookies.contains("SAPISID=") || cookies.contains("__Secure-3PAPISID=")) {
                        completed = true
                        GoBridge.nativeOnSignInResult(cookies)
                        finish()
                    }
                }
            }
        }

        setContentView(webView)
        webView.loadUrl("https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F")
    }

    override fun onDestroy() {
        if (!completed) {
            GoBridge.nativeOnSignInResult("")
        }
        super.onDestroy()
    }
}
