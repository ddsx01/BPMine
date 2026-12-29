package app.bpmine.android

import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.util.Log

object GoBridge {
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var pendingLoad: Pair<String, Long>? = null

    fun consumePendingLoad(): Pair<String, Long>? {
        val load = pendingLoad
        pendingLoad = null
        return load
    }

    @JvmStatic
    external fun nativeInit(filesDir: String, cacheDir: String)

    @JvmStatic
    external fun nativeOnPlaybackState(status: Int, posMs: Long, durMs: Long, buffering: Boolean)

    @JvmStatic
    external fun nativeOnTrackEnded()

    @JvmStatic
    external fun nativeOnPlaybackError(msg: String)

    @JvmStatic
    external fun nativeOnMediaAction(action: Int)

    @JvmStatic
    external fun nativeSubmitLocalSongs(jsonBatch: String)

    @JvmStatic
    external fun nativeOnSignInResult(cookies: String)

    @JvmStatic
    fun onLoadStream(uri: String, startMs: Long) {
        Log.i("BPMine", "onLoadStream uri=$uri startMs=$startMs")
        mainHandler.post {
            val svc = PlaybackService.instance
            if (svc != null) {
                svc.loadStream(uri, startMs)
            } else {
                pendingLoad = uri to startMs
                val app = BPMineApp.instance
                if (app != null) {
                    Log.i("BPMine", "Starting PlaybackService for pending stream")
                    app.startService(Intent(app, PlaybackService::class.java))
                } else {
                    Log.e("BPMine", "Cannot start PlaybackService: BPMineApp.instance is null")
                }
            }
        }
    }

    @JvmStatic
    fun onPlay() {
        Log.i("BPMine", "onPlay")
        mainHandler.post { PlaybackService.instance?.play() }
    }

    @JvmStatic
    fun onPause() {
        Log.i("BPMine", "onPause")
        mainHandler.post { PlaybackService.instance?.pause() }
    }

    @JvmStatic
    fun onStop() {
        Log.i("BPMine", "onStop")
        mainHandler.post { PlaybackService.instance?.stop() }
    }

    @JvmStatic
    fun onSeek(posMs: Long) {
        Log.i("BPMine", "onSeek posMs=$posMs")
        mainHandler.post { PlaybackService.instance?.seek(posMs) }
    }

    @JvmStatic
    fun onSetVolume(volume: Double) {
        mainHandler.post { PlaybackService.instance?.setVolume(volume.toFloat()) }
    }

    @JvmStatic
    fun onMetadata(title: String, artist: String, artUrl: String, playing: Boolean) {
        mainHandler.post { PlaybackService.instance?.updateMetadata(title, artist, artUrl, playing) }
    }

    @JvmStatic
    fun onLaunchSignIn() {
        Log.i("BPMine", "onLaunchSignIn")
        mainHandler.post {
            val app = BPMineApp.instance ?: return@post
            val intent = Intent(app, LoginActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            app.startActivity(intent)
        }
    }

    @JvmStatic
    fun onEvalJS(codeUtf8: ByteArray): ByteArray {
        return JsEngine.eval(codeUtf8)
    }
}
