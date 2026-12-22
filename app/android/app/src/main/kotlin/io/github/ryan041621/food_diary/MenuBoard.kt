package io.github.ryan041621.food_diary

import android.annotation.SuppressLint
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.ParcelFileDescriptor
import android.os.Process
import android.util.Base64
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebView
import android.webkit.WebViewClient
import kotlin.concurrent.thread

private const val TIMEOUT_MS = 5 * 60_000L // 느린 통신에서 처음 약 33MB를 받는 시간까지
private const val IDLE_MS = 2 * 60_000L

/** 메뉴판 사진을 [MenuBoardService]에 넘기고 읽은 메뉴(JSON)를 돌려준다. */
class MenuBoardReader(private val context: Context) : ServiceConnection {
    private class Job(
        val photo: ByteArray,
        val origin: String,
        val done: (menus: String?, error: String?) -> Unit,
    )

    private val main = Handler(Looper.getMainLooper())
    private val replies = Messenger(Handler(Looper.getMainLooper()) { message ->
        finish(message.data.getString("menus"), message.data.getString("error"))
        true
    })
    private val stop = Runnable { close() }
    private val timeout = Runnable { finish(null, "TIMEOUT") }
    private var service: Messenger? = null
    private var bound = false
    private var job: Job? = null

    fun read(photo: ByteArray, origin: String, done: (String?, String?) -> Unit) {
        if (job != null) return done(null, "BUSY")
        main.removeCallbacks(stop)
        main.postDelayed(timeout, TIMEOUT_MS)
        job = Job(photo, origin, done)
        if (bound) {
            if (service != null) send()
            return
        }
        bound = true
        val intent = Intent(context, MenuBoardService::class.java)
        if (!context.bindService(intent, this, Context.BIND_AUTO_CREATE)) finish(null, "UNAVAILABLE")
    }

    fun close() {
        main.removeCallbacks(stop)
        if (bound) context.unbindService(this)
        bound = false
        service = null
    }

    override fun onServiceConnected(name: ComponentName, binder: IBinder) {
        service = Messenger(binder)
        send()
    }

    // 메모리가 부족해 인식 프로세스가 종료돼도 앱은 계속 쓸 수 있다.
    override fun onServiceDisconnected(name: ComponentName) {
        if (job != null) finish(null, "STOPPED") else close()
    }

    private fun send() {
        val job = job ?: return
        val (source, sink) = ParcelFileDescriptor.createPipe()
        thread {
            runCatching {
                ParcelFileDescriptor.AutoCloseOutputStream(sink).use { it.write(job.photo) }
            }
        }
        val message = Message.obtain()
        message.replyTo = replies
        message.data = Bundle().apply {
            putString("origin", job.origin)
            putParcelable("photo", source)
        }
        runCatching { service!!.send(message) }.onFailure { finish(null, "STOPPED") }
        source.close()
    }

    private fun finish(menus: String?, error: String?) {
        val finished = job ?: return
        job = null
        main.removeCallbacks(timeout)
        // 실패하면 다음에 처음부터 다시 시작한다. 성공하면 다음 사진을 위해 잠시 켜 둔다.
        if (menus == null) close() else main.postDelayed(stop, IDLE_MS)
        finished.done(menus, error)
    }
}

/**
 * 웹과 같은 인식 도구(/menu-ocr.js)를 보이지 않는 WebView에서 돌린다.
 * 도구와 모델만 내려받고 사진은 이 기기 안에서만 읽는다.
 * 메모리를 많이 쓰므로 앱과 다른 프로세스에서 실행한다.
 */
class MenuBoardService : Service() {
    private val main = Handler(Looper.getMainLooper())
    private var web: WebView? = null
    private var loaded = false
    private var client: Messenger? = null
    @Volatile private var photo = ByteArray(0)

    override fun onBind(intent: Intent): IBinder = Messenger(Handler(Looper.getMainLooper()) { message ->
        val data = message.data
        client = message.replyTo
        @Suppress("DEPRECATION")
        val source = data.getParcelable<ParcelFileDescriptor>("photo")!!
        thread {
            val bytes = runCatching {
                ParcelFileDescriptor.AutoCloseInputStream(source).use { it.readBytes() }
            }.getOrDefault(ByteArray(0))
            main.post { start(bytes, data.getString("origin")!!) }
        }
        true
    }).binder

    @SuppressLint("SetJavaScriptEnabled")
    private fun start(bytes: ByteArray, origin: String) {
        photo = bytes
        if (web != null) {
            if (loaded) web?.evaluateJavascript("read()", null)
            return
        }
        // 앱의 지도 WebView와 저장 폴더를 나눈다.
        if (Build.VERSION.SDK_INT >= 28) WebView.setDataDirectorySuffix("menu-board")
        web = WebView(this).apply {
            settings.javaScriptEnabled = true
            webViewClient = object : WebViewClient() {
                override fun onPageFinished(view: WebView, url: String?) {
                    if (loaded) return
                    loaded = true
                    view.evaluateJavascript("read()", null)
                }

                override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                    reply("error", "RENDERER_GONE")
                    return true
                }
            }
            addJavascriptInterface(Bridge(), "Board")
            loadDataWithBaseURL("$origin/", PAGE, "text/html", "utf-8", null)
        }
    }

    private fun reply(key: String, value: String) {
        val message = Message.obtain()
        message.data = Bundle().apply { putString(key, value) }
        runCatching { client?.send(message) }
    }

    override fun onDestroy() {
        super.onDestroy()
        // 모델이 쓰던 메모리를 바로 돌려준다.
        Process.killProcess(Process.myPid())
    }

    private inner class Bridge {
        // 큰 사진을 한 번에 넘기지 않도록 나눈다.
        @JavascriptInterface
        fun parts(): Int = (photo.size + PART - 1) / PART

        @JavascriptInterface
        fun part(index: Int): String {
            val start = index * PART
            return Base64.encodeToString(photo, start, minOf(PART, photo.size - start), Base64.NO_WRAP)
        }

        @JavascriptInterface
        fun menus(json: String) = reply("menus", json)

        @JavascriptInterface
        fun error(code: String) = reply("error", code)
    }

    private companion object {
        const val PART = 384 * 1024
        const val PAGE = """<!doctype html><html lang="ko"><meta charset="utf-8">
<script src="/menu-ocr.js"></script>
<script>
async function read() {
  try {
    if (typeof readMenuBoard !== 'function') throw new Error('OCR_UNSUPPORTED');
    const parts = [];
    for (let i = 0; i < Board.parts(); i++) {
      parts.push(Uint8Array.from(atob(Board.part(i)), c => c.charCodeAt(0)));
    }
    const photo = new Uint8Array(await new Blob(parts).arrayBuffer());
    Board.menus(await readMenuBoard(photo));
  } catch (error) {
    Board.error(String(error && error.message || error).slice(0, 200));
  }
}
</script></html>"""
    }
}
