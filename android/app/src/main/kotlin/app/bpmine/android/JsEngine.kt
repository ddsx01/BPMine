package app.bpmine.android

import android.os.ParcelFileDescriptor
import android.util.Log
import androidx.javascriptengine.IsolateStartupParameters
import androidx.javascriptengine.JavaScriptIsolate
import androidx.javascriptengine.JavaScriptSandbox
import java.io.File
import java.util.concurrent.TimeUnit

object JsEngine {
    private val evalLock = Any()
    private var sandbox: JavaScriptSandbox? = null
    private var isolate: JavaScriptIsolate? = null

    private fun ensureIsolate(): JavaScriptIsolate {
        isolate?.let { return it }
        val app = BPMineApp.instance ?: throw IllegalStateException("BPMineApp not initialized")
        val sb = sandbox ?: JavaScriptSandbox.createConnectedInstanceAsync(app)
            .get(15, TimeUnit.SECONDS)
            .also { sandbox = it }
        val params = IsolateStartupParameters()
        if (sb.isFeatureSupported(JavaScriptSandbox.JS_FEATURE_EVALUATE_WITHOUT_TRANSACTION_LIMIT)) {
            params.maxEvaluationReturnSizeBytes = 20 * 1024 * 1024
        }
        val iso = sb.createIsolate(params)
        isolate = iso
        Log.i("BPMine", "JavaScriptSandbox isolate created")
        return iso
    }

    fun eval(codeUtf8: ByteArray): ByteArray {
        synchronized(evalLock) {
            try {
                val iso = ensureIsolate()
                val sb = sandbox
                val res = if (codeUtf8.size > 128 * 1024 &&
                    sb != null &&
                    sb.isFeatureSupported(JavaScriptSandbox.JS_FEATURE_EVALUATE_FROM_FD)
                ) {
                    val app = BPMineApp.instance!!
                    val tmp = File.createTempFile("bpmine_js_", ".js", app.cacheDir)
                    try {
                        tmp.writeBytes(codeUtf8)
                        ParcelFileDescriptor.open(tmp, ParcelFileDescriptor.MODE_READ_ONLY).use { pfd ->
                            iso.evaluateJavaScriptAsync(pfd).get(60, TimeUnit.SECONDS)
                        }
                    } finally {
                        tmp.delete()
                    }
                } else {
                    iso.evaluateJavaScriptAsync(String(codeUtf8, Charsets.UTF_8))
                        .get(60, TimeUnit.SECONDS)
                }
                return ("OK:" + res).toByteArray(Charsets.UTF_8)
            } catch (t: Throwable) {
                Log.e("BPMine", "JsEngine.eval error", t)
                return ("ERR:" + (t.message ?: t.toString())).toByteArray(Charsets.UTF_8)
            }
        }
    }
}
