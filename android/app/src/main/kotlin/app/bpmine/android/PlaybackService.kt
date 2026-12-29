package app.bpmine.android

import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService

class PlaybackService : MediaSessionService() {
    companion object {
        @Volatile
        var instance: PlaybackService? = null
    }

    private var mediaSession: MediaSession? = null
    private var exoPlayer: ExoPlayer? = null
    private var lastTitle: String = ""
    private var lastArtist: String = ""

    private val tickerHandler = Handler(Looper.getMainLooper())
    private val ticker = object : Runnable {
        override fun run() {
            val player = exoPlayer ?: return
            if (player.isPlaying) {
                GoBridge.nativeOnPlaybackState(
                    2,
                    player.currentPosition,
                    player.duration.coerceAtLeast(0L),
                    player.playbackState == Player.STATE_BUFFERING,
                )
                tickerHandler.postDelayed(this, 500L)
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        instance = this
        Log.i("BPMine", "PlaybackService created")
        val attrs = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
            .build()
        val httpFactory = DefaultHttpDataSource.Factory()
            .setConnectTimeoutMs(15_000)
            .setReadTimeoutMs(90_000)
            .setAllowCrossProtocolRedirects(true)
        val mediaSourceFactory = DefaultMediaSourceFactory(httpFactory)
        val player = ExoPlayer.Builder(this)
            .setMediaSourceFactory(mediaSourceFactory)
            .setAudioAttributes(attrs, true)
            .setHandleAudioBecomingNoisy(true)
            .build()
        player.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                Log.i("BPMine", "PlaybackService state=$playbackState isPlaying=${player.isPlaying} pos=${player.currentPosition} dur=${player.duration}")
                if (playbackState == Player.STATE_ENDED) {
                    tickerHandler.removeCallbacks(ticker)
                    GoBridge.nativeOnTrackEnded()
                    return
                }
                val status = if (player.isPlaying) 2 else 3
                GoBridge.nativeOnPlaybackState(
                    status,
                    player.currentPosition,
                    player.duration.coerceAtLeast(0L),
                    playbackState == Player.STATE_BUFFERING,
                )
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                Log.i("BPMine", "PlaybackService isPlaying=$isPlaying pos=${player.currentPosition} dur=${player.duration}")
                tickerHandler.removeCallbacks(ticker)
                if (isPlaying) {
                    tickerHandler.postDelayed(ticker, 500L)
                }
                val status = if (isPlaying) 2 else 3
                GoBridge.nativeOnPlaybackState(
                    status,
                    player.currentPosition,
                    player.duration.coerceAtLeast(0L),
                    player.playbackState == Player.STATE_BUFFERING,
                )
            }

            override fun onPlayerError(error: PlaybackException) {
                Log.e("BPMine", "PlaybackService error: ${error.errorCodeName} ${error.message}", error)
                tickerHandler.removeCallbacks(ticker)
                GoBridge.nativeOnPlaybackError(error.message ?: "playback error")
            }
        })
        exoPlayer = player
        mediaSession = MediaSession.Builder(this, player).build()

        GoBridge.consumePendingLoad()?.let { (uri, startMs) ->
            Log.i("BPMine", "PlaybackService loading pending stream uri=$uri startMs=$startMs")
            loadStream(uri, startMs)
        }
    }

    fun loadStream(uri: String, startMs: Long) {
        exoPlayer?.run {
            val itemBuilder = MediaItem.Builder().setUri(uri)
            if (lastTitle.isNotEmpty() || lastArtist.isNotEmpty()) {
                itemBuilder.setMediaMetadata(
                    MediaMetadata.Builder()
                        .setTitle(lastTitle)
                        .setArtist(lastArtist)
                        .build()
                )
            }
            setMediaItem(itemBuilder.build())
            prepare()
            if (startMs > 0) seekTo(startMs)
            playWhenReady = true
        }
    }

    fun play() { exoPlayer?.play() }
    fun pause() { exoPlayer?.pause() }
    fun stop() {
        tickerHandler.removeCallbacks(ticker)
        exoPlayer?.stop()
    }
    fun seek(posMs: Long) { exoPlayer?.seekTo(posMs) }
    fun setVolume(volume: Float) { exoPlayer?.volume = volume.coerceIn(0f, 1f) }

    fun updateMetadata(title: String, artist: String, artUrl: String, playing: Boolean) {
        lastTitle = title
        lastArtist = artist
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? {
        return mediaSession
    }

    override fun onDestroy() {
        Log.i("BPMine", "PlaybackService destroyed")
        tickerHandler.removeCallbacks(ticker)
        instance = null
        mediaSession?.run {
            player.release()
            release()
            mediaSession = null
        }
        exoPlayer = null
        super.onDestroy()
    }
}
