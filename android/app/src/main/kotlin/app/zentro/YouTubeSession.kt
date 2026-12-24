package app.zentro

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Dialog
import android.graphics.Color
import android.net.Uri
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.webkit.CookieManager
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.TextView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The person's YouTube session, in a WebView. They sign in on Google's own
 * page, and the cookies stay in the WebView: Dart only gets the answers of
 * youtube.com. See lib/data/youtube_account/youtube_session.dart.
 */
class YouTubeSession(private val activity: Activity, messenger: BinaryMessenger) {
    private var page: WebView? = null
    private var ready = false
    private val waiting = mutableListOf<Pair<String, MethodChannel.Result>>()
    private var dialog: Dialog? = null

    init {
        MethodChannel(messenger, "app.zentro/youtube").setMethodCallHandler(::handle)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "signIn" -> signIn(call.argument<String>("title") ?: "", result)
                "evaluate" -> evaluate(call.argument<String>("script") ?: "", result)
                "rest" -> {
                    close()
                    result.success(null)
                }
                "signOut" -> {
                    close()
                    WebStorage.getInstance().deleteAllData()
                    CookieManager.getInstance().removeAllCookies {
                        CookieManager.getInstance().flush()
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            // A device without a WebView, or one that is being updated.
            result.error("no_browser", error.message, null)
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun newView() = WebView(activity).apply {
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.allowFileAccess = false
        settings.allowContentAccess = false
        CookieManager.getInstance().setAcceptCookie(true)
    }

    private fun signIn(title: String, result: MethodChannel.Result) {
        if (dialog != null) {
            result.success(false)
            return
        }
        close()
        val view = newView()
        val density = activity.resources.displayMetrics.density
        // The address is shown, so that people can see whose page it is.
        val address = TextView(activity).apply {
            setTextColor(Color.WHITE)
            textSize = 14f
            isSingleLine = true
            text = title
        }
        val closeButton = ImageButton(activity).apply {
            setImageResource(android.R.drawable.ic_menu_close_clear_cancel)
            setBackgroundColor(Color.TRANSPARENT)
            contentDescription = activity.getString(android.R.string.cancel)
        }
        val bar = LinearLayout(activity).apply {
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(Color.rgb(11, 14, 20))
            setPadding((16 * density).toInt(), 0, 0, 0)
            addView(address, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
            addView(closeButton, LinearLayout.LayoutParams((48 * density).toInt(), (48 * density).toInt()))
        }
        val root = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.rgb(11, 14, 20))
            addView(bar, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
            addView(view, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
            setOnApplyWindowInsetsListener { v: View, insets: WindowInsets ->
                if (android.os.Build.VERSION.SDK_INT >= 30) {
                    val i = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.ime())
                    v.setPadding(i.left, i.top, i.right, i.bottom)
                }
                insets
            }
        }
        var signedIn = false
        var returns = 0
        val window = Dialog(activity, android.R.style.Theme_Black_NoTitleBar)
        view.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(v: WebView, request: WebResourceRequest) =
                // Nothing here needs another app or an unencrypted page.
                request.url.scheme != "https"

            override fun onPageStarted(v: WebView, url: String, favicon: android.graphics.Bitmap?) {
                address.text = Uri.parse(url).host ?: title
                // After the password Google may stop at its security checkup, where the
                // way to YouTube is a link at the very bottom. Not forever, should it insist.
                if (Uri.parse(url).host == "myaccount.google.com" && returns < 3) {
                    returns++
                    v.post { v.loadUrl(SIGN_IN) }
                    return
                }
                if (!signedIn && arrived(url)) {
                    signedIn = true
                    CookieManager.getInstance().flush()
                    window.dismiss()
                }
            }
        }
        closeButton.setOnClickListener { window.dismiss() }
        window.setContentView(root)
        window.window?.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        window.setOnKeyListener { _, code, event ->
            if (code == android.view.KeyEvent.KEYCODE_BACK && event.action == android.view.KeyEvent.ACTION_UP && view.canGoBack()) {
                view.goBack()
                true
            } else {
                false
            }
        }
        window.setOnDismissListener {
            dialog = null
            view.destroy()
            result.success(signedIn)
        }
        dialog = window
        window.show()
        view.loadUrl(SIGN_IN)
    }

    /** Back on YouTube, and Google has left its sign-in there. */
    private fun arrived(url: String): Boolean {
        val uri = Uri.parse(url)
        val host = uri.host ?: return false
        if (host != "youtube.com" && !host.endsWith(".youtube.com") || host == "accounts.youtube.com") return false
        if (uri.path?.startsWith("/signin") == true) return false
        val cookies = CookieManager.getInstance().getCookie("https://www.youtube.com") ?: return false
        return cookies.contains("SAPISID=")
    }

    private fun evaluate(script: String, result: MethodChannel.Result) {
        if (page == null) {
            ready = false
            page = newView().apply {
                webViewClient = object : WebViewClient() {
                    override fun onPageFinished(v: WebView, url: String) = started(null)

                    override fun onReceivedError(v: WebView, request: WebResourceRequest, error: WebResourceError) {
                        if (request.isForMainFrame) started(error.description.toString())
                    }
                }
                loadUrl(QUIET_PAGE)
            }
        }
        if (ready) page!!.evaluateJavascript(script) { result.success(it) } else waiting.add(script to result)
    }

    private fun started(failure: String?) {
        if (ready) return
        val jobs = waiting.toList()
        waiting.clear()
        if (failure == null) ready = true
        for ((script, result) in jobs) {
            if (failure != null) result.error("unreachable", failure, null)
            else page!!.evaluateJavascript(script) { result.success(it) }
        }
        if (failure != null) {
            val failed = page
            page = null
            // Not from inside its own callback.
            failed?.post { failed.destroy() }
        }
    }

    private fun close() {
        page?.destroy()
        page = null
        ready = false
        waiting.forEach { it.second.error("unreachable", "closed", null) }
        waiting.clear()
    }

    fun dispose() {
        dialog?.dismiss()
        close()
    }

    private companion object {
        const val SIGN_IN = "https://accounts.google.com/ServiceLogin?service=youtube&passive=true" +
            "&continue=https%3A%2F%2Fwww.youtube.com%2Fsignin%3Faction_handle_signin%3Dtrue%26app%3Ddesktop%26next%3D%252F"

        /** A page of youtube.com with nothing on it, so no script of theirs runs. */
        const val QUIET_PAGE = "https://www.youtube.com/robots.txt"
    }
}
