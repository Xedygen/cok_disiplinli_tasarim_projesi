package edu.yildiz.cdtp.cdtp_monitor

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// "cdtp/wifi": keeps the robot's UDP telemetry flowing (L2).
// - MulticastLock: many phones drop broadcast packets without it.
// - requestNetwork + bindProcessToNetwork: the robot's SoftAP has no internet, so Android
//   would otherwise route sockets over mobile data.
class MainActivity : FlutterActivity() {
    private var lock: WifiManager.MulticastLock? = null
    private var callback: ConnectivityManager.NetworkCallback? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cdtp/wifi").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "acquire" -> { acquireWifi(); result.success(null) }
                    "release" -> { releaseWifi(); result.success(null) }
                    // Link silent: drop the old network request and ask again, so a rejoined AP is bound.
                    "rebind" -> { releaseWifi(); acquireWifi(); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("wifi", e.message, null)
            }
        }
    }

    private fun acquireWifi() {
        if (lock == null) {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            lock = wifi.createMulticastLock("cdtp-telemetry").apply {
                setReferenceCounted(false)
                acquire()
            }
        }
        if (callback == null) {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val cb = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) { cm.bindProcessToNetwork(network) }
                override fun onLost(network: Network) { cm.bindProcessToNetwork(null) }
            }
            val req = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .build()
            cm.requestNetwork(req, cb)
            callback = cb
        }
    }

    private fun releaseWifi() {
        callback?.let {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            cm.unregisterNetworkCallback(it)
            cm.bindProcessToNetwork(null)
        }
        callback = null
        lock?.release()
        lock = null
    }

    override fun onDestroy() {
        releaseWifi()
        super.onDestroy()
    }
}
