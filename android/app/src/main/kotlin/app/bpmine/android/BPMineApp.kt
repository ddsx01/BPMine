package app.bpmine.android

import android.app.Activity
import android.app.Application
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.WindowInsetsController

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

        registerActivityLifecycleCallbacks(object : ActivityLifecycleCallbacks {
            override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {
                configureDarkSystemBars(activity)
            }

            override fun onActivityResumed(activity: Activity) {
                configureDarkSystemBars(activity)
            }

            override fun onActivityStarted(activity: Activity) {}
            override fun onActivityPaused(activity: Activity) {}
            override fun onActivityStopped(activity: Activity) {}
            override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) {}
            override fun onActivityDestroyed(activity: Activity) {}
        })
    }

    private fun configureDarkSystemBars(activity: Activity) {
        val window = activity.window ?: return
        window.decorView.setBackgroundColor(0xFF000000.toInt())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            if (activity !is LoginActivity) {
                window.setDecorFitsSystemWindows(false)
            }
            window.insetsController?.setSystemBarsAppearance(
                0,
                WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS or
                    WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS,
            )
        }
    }
}
