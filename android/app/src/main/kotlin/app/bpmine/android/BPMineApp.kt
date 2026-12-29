package app.bpmine.android

import android.app.Application
import android.util.Log

class BPMineApp : Application() {
    companion object {
        @Volatile
        var instance: BPMineApp? = null
    }

    override fun onCreate() {
        super.onCreate()
        instance = this
        try {
            System.loadLibrary("gio")
            GoBridge.nativeInit(filesDir.absolutePath, cacheDir.absolutePath)
            Log.i("BPMine", "BPMineApp initialized: libgio loaded and nativeInit called")
        } catch (e: UnsatisfiedLinkError) {
            Log.e("BPMine", "Failed to load libgio in BPMineApp.onCreate", e)
        }
    }
}
