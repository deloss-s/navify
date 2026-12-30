package net.delosss.home.navify

import android.app.Application
import io.flutter.embedding.engine.FlutterEngine

class NavifyApplication : Application() {
    /**
     * Belongs to the app and not to its window, so that the music goes on
     * after the window is closed or swiped away.
     */
    val engine: FlutterEngine by lazy {
        FlutterEngine(this).also { PlatformChannel(this, it.dartExecutor.binaryMessenger) }
    }
}
