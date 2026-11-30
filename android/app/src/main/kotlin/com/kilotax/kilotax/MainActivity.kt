package com.kiloclaim.kiloclaim

import android.Manifest
import android.bluetooth.BluetoothManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "kiloclaim/hardware_telemetry"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setTargetBluetoothName" -> {
                        val name = call.arguments as? String
                        NativeTelemetryStore.setTargetBluetoothTarget(this, name, null)
                        result.success(true)
                    }
                    "setTargetBluetoothTarget" -> {
                        val args = call.arguments as? Map<*, *>
                        val name = args?.get("name") as? String
                        val uuid = args?.get("uuid") as? String
                        NativeTelemetryStore.setTargetBluetoothTarget(this, name, uuid)
                        result.success(true)
                    }
                    "getCompletedNativeTrips" -> {
                        result.success(NativeTelemetryStore.getCompletedNativeTrips(this))
                    }
                    "acknowledgeNativeTripsIngested" -> {
                        val ids = (call.arguments as? List<*>)?.filterIsInstance<String>() ?: emptyList()
                        NativeTelemetryStore.acknowledgeNativeTripsIngested(this, ids)
                        result.success(true)
                    }
                    "isCarAudioConnected" -> {
                        result.success(hasBondedCarAudioDevice())
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun hasBondedCarAudioDevice(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        return try {
            val manager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            val bonded = manager?.adapter?.bondedDevices ?: return false
            bonded.any { NativeTelemetryStore.isCarAudioDevice(this, it) }
        } catch (_: SecurityException) {
            false
        }
    }
}
