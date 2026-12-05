package com.fstool.app

import android.content.Intent
import android.os.Build
import android.view.Display
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private var tunnelChannel: TunnelChannel? = null
    private var displayChannel: MethodChannel? = null

    // ---------- 重力感应（雪花随设备倾斜漂浮） ----------
    private var sensorManager: android.hardware.SensorManager? = null
    private var accel: android.hardware.Sensor? = null
    @Volatile private var tiltX = 0f
    @Volatile private var tiltY = 0f
    private val accelListener = object : android.hardware.SensorEventListener {
        override fun onSensorChanged(event: android.hardware.SensorEvent) {
            // 归一化到 -1..1（10 = 约 1g 的水平分量）
            tiltX = (event.values[0] / 10f).coerceIn(-1f, 1f)
            tiltY = (event.values[1] / 10f).coerceIn(-1f, 1f)
        }
        override fun onAccuracyChanged(sensor: android.hardware.Sensor?, accuracy: Int) {}
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        tunnelChannel = TunnelChannel(
            this,
            flutterEngine.dartExecutor.binaryMessenger
        ).also { it.attach() }

        displayChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "fstool/display"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "setRefreshRate" -> {
                        val hz = call.argument<Double>("hz") ?: 60.0
                        applyRefreshRate(hz)
                        result.success(true)
                    }
                    "currentRefreshRate" -> result.success(currentRefreshRate())
                    "installApk" -> {
                        val path = call.argument<String>("path").orEmpty()
                        val ok = runCatching {
                            val file = java.io.File(path)
                            if (!file.exists()) return@runCatching false
                            val uri = androidx.core.content.FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                file
                            )
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            true
                        }.getOrDefault(false)
                        result.success(ok)
                    }
                    "deviceId" -> {
                        // ANDROID_ID：同一设备 + 同一签名永久不变，重装也不变
                        val androidId = android.provider.Settings.Secure.getString(
                            contentResolver,
                            android.provider.Settings.Secure.ANDROID_ID
                        )
                        result.success(androidId ?: "")
                    }
                    else -> result.notImplemented()
                }
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "fstool/motion"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "tilt" -> result.success(doubleArrayOf(tiltX.toDouble(), tiltY.toDouble()))
                else -> result.notImplemented()
            }
        }

        sensorManager = getSystemService(SENSOR_SERVICE) as android.hardware.SensorManager
        accel = sensorManager?.getDefaultSensor(android.hardware.Sensor.TYPE_ACCELEROMETER)
    }

    override fun onResume() {
        super.onResume()
        accel?.let { sensorManager?.registerListener(accelListener, it, 60_000) }
    }

    override fun onPause() {
        sensorManager?.unregisterListener(accelListener)
        super.onPause()
    }

    private fun currentRefreshRate(): Double {
        val w = window ?: return 60.0
        return w.decorView.display?.refreshRate?.toDouble() ?: 60.0
    }

    private fun applyRefreshRate(hz: Double) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val w = window ?: return
        val display: Display = w.decorView.display ?: return

        var best: Display.Mode? = null
        var bestDelta = Double.MAX_VALUE
        for (mode in display.supportedModes) {
            val delta = kotlin.math.abs(mode.refreshRate - hz)
            if (delta < bestDelta) {
                bestDelta = delta
                best = mode
            }
        }

        val target = best ?: return
        val attrs = w.attributes
        attrs.preferredDisplayModeId = target.modeId
        w.attributes = attrs
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        tunnelChannel?.onActivityResult(requestCode, resultCode)
    }
}
