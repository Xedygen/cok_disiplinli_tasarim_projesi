package edu.yildiz.cdtp.cdtp_monitor

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// "cdtp/wifi": keeps the robot's UDP telemetry flowing (L2).
// - MulticastLock: many phones drop broadcast packets without it.
// - requestNetwork + bindProcessToNetwork: the robot's SoftAP has no internet, so Android
//   would otherwise route sockets over mobile data.
// "cdtp/camera": what the marker tracker needs from the phone (R-D-5).
// - intrinsics: back camera focal length and sensor size, for pixels -> metres.
// - gravity: averaged accelerometer reading = "up", so a vertical marker can be tracked.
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cdtp/camera").setMethodCallHandler { call, result ->
            when (call.method) {
                "intrinsics" -> try {
                    result.success(backCameraIntrinsics())
                } catch (e: Exception) {
                    result.error("camera", e.message, null)
                }
                "gravity" -> readGravity(result)
                else -> result.notImplemented()
            }
        }
    }

    private fun backCameraIntrinsics(): Map<String, Double>? {
        val cm = getSystemService(Context.CAMERA_SERVICE) as CameraManager
        for (id in cm.cameraIdList) {
            val c = cm.getCameraCharacteristics(id)
            if (c.get(CameraCharacteristics.LENS_FACING) != CameraCharacteristics.LENS_FACING_BACK) continue
            val f = c.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)?.firstOrNull() ?: continue
            val s = c.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE) ?: continue
            return mapOf(
                "focalMm" to f.toDouble(),
                "sensorWidthMm" to s.width.toDouble(),
                "sensorHeightMm" to s.height.toDouble(),
            )
        }
        return null
    }

    // Averages ~0.5 s of accelerometer readings; the phone must be still on its stand.
    private fun readGravity(result: MethodChannel.Result) {
        val sm = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val sensor = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        if (sensor == null) {
            result.error("gravity", "no accelerometer", null)
            return
        }
        val sum = DoubleArray(3)
        var n = 0
        var done = false
        lateinit var listener: SensorEventListener
        fun finish() {
            if (done) return
            done = true
            sm.unregisterListener(listener)
            if (n == 0) result.error("gravity", "no accelerometer data", null)
            else result.success(listOf(sum[0] / n, sum[1] / n, sum[2] / n))
        }
        listener = object : SensorEventListener {
            override fun onSensorChanged(e: SensorEvent) {
                if (done) return
                for (i in 0..2) sum[i] += e.values[i].toDouble()
                n++
                if (n >= 25) finish()
            }
            override fun onAccuracyChanged(s: Sensor?, accuracy: Int) {}
        }
        sm.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_GAME)
        Handler(Looper.getMainLooper()).postDelayed({ finish() }, 1500)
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
