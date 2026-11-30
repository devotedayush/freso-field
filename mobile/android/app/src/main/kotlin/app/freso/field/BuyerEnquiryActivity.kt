package app.freso.field

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import android.net.http.SslError
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.webkit.SslErrorHandler
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import java.io.ByteArrayInputStream

class BuyerEnquiryActivity : Activity() {
    companion object {
        private const val HOST = "devotedayush.github.io"
        private const val PATH = "/freso-field/mobile-enquiry.html"

        fun intentFor(activity: Activity, crop: String, kg: Double, pickup: Boolean, lang: String): Intent {
            require(crop in setOf("Tomato", "Potato", "Onion") && kg.isFinite() && kg > 0 && kg <= 9007199254740991.0)
            require(lang in setOf("en", "hi"))
            return Intent(activity, BuyerEnquiryActivity::class.java)
                .putExtra("crop", crop).putExtra("kg", kg).putExtra("pickup", pickup).putExtra("lang", lang)
        }

        private fun isEnquiryPage(uri: Uri) =
            uri.scheme == "https" && uri.encodedAuthority == HOST && uri.encodedPath == PATH && uri.encodedQuery == null
    }

    private lateinit var page: WebView
    private lateinit var body: FrameLayout
    private lateinit var notice: LinearLayout
    private lateinit var message: TextView
    private lateinit var retry: Button
    private val hindi get() = intent.getStringExtra("lang") == "hi"
    private fun label(en: String, hi: String) = if (hindi) hi else en

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val crop = intent.getStringExtra("crop") ?: return finish()
        val kg = intent.getDoubleExtra("kg", 0.0)
        val pickup = if (intent.getBooleanExtra("pickup", false)) 1 else 0
        val lang = if (hindi) "hi" else "en"
        val fields = Uri.Builder().appendQueryParameter("crop", crop)
            .appendQueryParameter("kg", kg.toString()).appendQueryParameter("pickup", pickup.toString())
            .appendQueryParameter("lang", lang).build().encodedQuery
        val url = Uri.Builder().scheme("https").authority(HOST).path(PATH)
            .encodedFragment(fields).build().toString()

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.WHITE)
            systemUiVisibility = View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR or View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
            setOnApplyWindowInsetsListener { view, insets ->
                view.setPadding(insets.systemWindowInsetLeft, insets.systemWindowInsetTop,
                    insets.systemWindowInsetRight, insets.systemWindowInsetBottom)
                insets.consumeSystemWindowInsets()
            }
        }
        val back = Button(this).apply {
            text = label("‹  Back to assistant", "‹  सहायक पर वापस जाएँ")
            isAllCaps = false
            setOnClickListener { finish() }
        }
        root.addView(back, LinearLayout.LayoutParams(-2, -2))
        body = FrameLayout(this)
        root.addView(body, LinearLayout.LayoutParams(-1, 0, 1f))
        setContentView(root)

        page = WebView(this)
        page.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(true)
        }
        page.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                if (request.isForMainFrame) !isEnquiryPage(request.url) else request.url.scheme != "https"

            // Android skips shouldOverrideUrlLoading for some main-frame requests (for example POST).
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                if (request.isForMainFrame && !isEnquiryPage(request.url)) {
                    return WebResourceResponse("text/plain", "UTF-8", 403, "Forbidden", emptyMap(),
                        ByteArrayInputStream(ByteArray(0)))
                }
                return super.shouldInterceptRequest(view, request)
            }

            override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) {
                if (!isEnquiryPage(Uri.parse(url))) {
                    view.stopLoading()
                    showFailure()
                }
            }

            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) showFailure()
            }

            override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
                if (request.isForMainFrame) showFailure()
            }

            override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
                handler.cancel()
                showFailure()
            }
        }
        body.addView(page)
        notice = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(32, 16, 32, 16)
        }
        message = TextView(this).apply { gravity = Gravity.CENTER }
        retry = Button(this).apply {
            text = label("Try again", "फिर कोशिश करें")
            isAllCaps = false
            setOnClickListener {
                notice.visibility = View.GONE
                page.visibility = View.VISIBLE
                page.loadUrl(url)
            }
        }
        notice.addView(message)
        notice.addView(retry)
        body.addView(notice)
        notice.visibility = View.GONE
        if (savedInstanceState == null) {
            page.loadUrl(url)
        } else {
            showFailure(label("The enquiry was interrupted. You can request a new draft.",
                "पूछताछ रुक गई थी। आप नया ड्राफ्ट बना सकते हैं।"))
        }
    }

    private fun showFailure(explanation: String = label(
        "Couldn’t load the buyer enquiry. Check your connection and try again.",
        "खरीदार से पूछताछ लोड नहीं हो सकी। इंटरनेट जाँचें और फिर कोशिश करें।"
    )) {
        page.visibility = View.GONE
        message.text = explanation
        notice.visibility = View.VISIBLE
    }

    override fun onDestroy() {
        if (::page.isInitialized) {
            body.removeView(page)
            page.stopLoading()
            page.destroy()
        }
        super.onDestroy()
    }
}
