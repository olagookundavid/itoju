package com.itoju.app

import android.os.Build
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterFragmentActivity() {
    // True while App Lock is on: the recent-apps preview must not show health
    // entries to someone who picks up the phone. Screenshots stay allowed, since
    // people share charts with their doctor.
    private var hideInRecents = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "itoju/screen_privacy")
            .setMethodCallHandler { call, result ->
                if (call.method == "hideInRecents") {
                    hideInRecents = call.arguments as? Boolean ?: false
                    if (Build.VERSION.SDK_INT >= 33) {
                        // Android 13+: turn off just the recents preview.
                        setRecentsScreenshotEnabled(!hideInRecents)
                    }
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }

    // Before Android 13 the only way is to mark the window secure at the moment
    // the preview is taken (when the app leaves the screen) and clear it on return.
    override fun onPause() {
        if (hideInRecents && Build.VERSION.SDK_INT < 33) {
            window.setFlags(
                WindowManager.LayoutParams.FLAG_SECURE,
                WindowManager.LayoutParams.FLAG_SECURE
            )
        }
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        if (Build.VERSION.SDK_INT < 33) {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }
}
