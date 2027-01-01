package net.delosss.home.navify

import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Base64
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import java.util.concurrent.Executors

/** The Android side of lib/platform/android_platform.dart. */
class PlatformChannel(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "navify/platform")
    private val secrets = Secrets(context)
    private val main = Handler(Looper.getMainLooper())
    private val background = Executors.newSingleThreadExecutor()
    private val connectivity = context.getSystemService(ConnectivityManager::class.java)

    private val processor = context.getSystemService(PowerManager::class.java)
        .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "navify:sound")
        .apply { setReferenceCounted(false) }

    // The mode that replaces it only works while the screen is on.
    @Suppress("DEPRECATION")
    private val wifi = context.getSystemService(WifiManager::class.java)
        .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "navify:sound")
        .apply { setReferenceCounted(false) }

    init {
        channel.setMethodCallHandler(::handle)
        watchNetwork()
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val key = call.argument<String>("key") ?: ""
        when (call.method) {
            "start" -> inBackground(result) { start() }
            "readSecret" -> inBackground(result) { secrets.read(key) }
            "writeSecret" -> inBackground(result) {
                secrets.write(key, call.argument<String>("value")!!)
                null
            }
            "deleteSecret" -> inBackground(result) {
                secrets.delete(key)
                null
            }
            "updateWork" -> {
                updateWork(call.argument<Boolean>("playing") == true, call.argument("downloading"))
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** The key store may take a while, and the window must not freeze. */
    private fun inBackground(result: MethodChannel.Result, work: () -> Any?) {
        background.execute {
            val answer = runCatching(work)
            main.post {
                answer.fold(result::success) { result.error("failed", it.toString(), null) }
            }
        }
    }

    private fun start(): Map<String, Any?> {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        return mapOf(
            "data" to context.filesDir.path,
            "cache" to context.cacheDir.path,
            "version" to info.versionName,
            "authorities" to exportAuthorities(),
            "mobileData" to connectivity.isActiveNetworkMetered,
            "tv" to context.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK),
        )
    }

    /**
     * Neither Dart nor mpv looks at the authorities that the user installed in
     * the settings of the phone. This hands them over.
     */
    private fun exportAuthorities(): String? {
        val file = File(context.cacheDir, "authorities.pem")
        file.delete()
        val store = KeyStore.getInstance("AndroidCAStore").apply { load(null) }
        val pem = store.aliases().asSequence()
            .filter { it.startsWith("user:") }
            .mapNotNull(store::getCertificate)
            .joinToString("") {
                val body = Base64.encodeToString(it.encoded, Base64.DEFAULT)
                "-----BEGIN CERTIFICATE-----\n$body-----END CERTIFICATE-----\n"
            }
        if (pem.isEmpty()) return null
        file.writeText(pem)
        return file.path
    }

    private fun watchNetwork() {
        connectivity.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) = tell("networkChanged", null)

            override fun onCapabilitiesChanged(network: Network, now: NetworkCapabilities) =
                tell("mobileData", !now.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED))
        })
    }

    private fun tell(event: String, value: Any?) {
        main.post { channel.invokeMethod(event, value) }
    }

    /**
     * Keeps the processor and Wi-Fi awake while there is something to do, also
     * between two songs, when no sound does it. The limit is there in case the
     * app never says that it is over; it is renewed with every song.
     */
    private fun updateWork(playing: Boolean, downloading: String?) {
        if (playing || downloading != null) {
            processor.acquire(2 * 60 * 60 * 1000L)
            wifi.acquire()
        } else {
            if (processor.isHeld) processor.release()
            if (wifi.isHeld) wifi.release()
        }
        DownloadService.update(context, downloading)
    }
}
