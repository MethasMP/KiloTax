package com.kiloclaim.kiloclaim

import android.Manifest
import android.bluetooth.BluetoothManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Address
import android.location.Geocoder
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "kiloclaim/hardware_telemetry"
        private const val IMAGE_OPTIMIZER_CHANNEL = "kiloclaim/image_optimizer"
        private const val REQ_POST_NOTIFICATIONS = 9101
        private const val REQ_BACKGROUND_LOCATION = 9102
    }

    private val geocodeExecutor = Executors.newSingleThreadExecutor()
    private val imageExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingNotificationResult: MethodChannel.Result? = null
    private var pendingBackgroundLocationResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NativeTelemetryStore.recoverOrphanedCheckpointIfNeeded(this)
        KiloClaimPassiveLocationReceiver.arm(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, IMAGE_OPTIMIZER_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "compressToWebp") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val args = call.arguments as? Map<*, *>
                val sourcePath = args?.get("sourcePath") as? String
                val targetPath = args?.get("targetPath") as? String
                val maxDimension = (args?.get("maxDimension") as? Number)?.toInt() ?: 1800
                val quality = (args?.get("quality") as? Number)?.toInt() ?: 78
                if (sourcePath.isNullOrBlank() || targetPath.isNullOrBlank()) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                imageExecutor.execute {
                    val outputPath = try {
                        NativeImageOptimizer.compressToWebp(
                            sourcePath = sourcePath,
                            targetPath = targetPath,
                            maxDimension = maxDimension,
                            quality = quality
                        )
                    } catch (_: Exception) {
                        null
                    }
                    mainHandler.post { result.success(outputPath) }
                }
            }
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
                    "setVehicleBluetoothTargets" -> {
                        val rawList = (call.arguments as? List<*>)?.filterIsInstance<Map<*, *>>() ?: emptyList()
                        NativeTelemetryStore.setVehicleBluetoothTargets(this, rawList)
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
                    "isBatteryOptimizationExempt" -> {
                        result.success(isIgnoringBatteryOptimizations())
                    }
                    "areNotificationsEnabled" -> {
                        result.success(areNotificationsAllowed())
                    }
                    "requestNotificationPermission" -> {
                        requestNotificationPermission(result)
                    }
                    "requestBackgroundLocation" -> {
                        requestBackgroundLocationPermission(result)
                    }
                    "requestBatteryOptimizationExemption" -> {
                        result.success(requestIgnoreBatteryOptimizations())
                    }
                    "armPassiveDriveDetection" -> {
                        KiloClaimPassiveLocationReceiver.arm(this)
                        result.success(true)
                    }
                    "getWatchdogTelemetry" -> {
                        val isLowPowerModeActive =
                            (getSystemService(Context.POWER_SERVICE) as? PowerManager)?.isPowerSaveMode
                                ?: false
                        val isPreciseLocationEnabled = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.ACCESS_FINE_LOCATION
                        ) == PackageManager.PERMISSION_GRANTED
                        result.success(
                            mapOf(
                                "isLowPowerModeActive" to isLowPowerModeActive,
                                "isPreciseLocationEnabled" to isPreciseLocationEnabled,
                                "isMotionAuthorized" to true
                            )
                        )
                    }
                    "reverseGeocode" -> {
                        val args = call.arguments as? Map<*, *>
                        val lat = (args?.get("lat") as? Number)?.toDouble()
                        val lng = (args?.get("lng") as? Number)?.toDouble()
                        if (lat == null || lng == null) {
                            result.success(null)
                        } else {
                            reverseGeocodeNative(lat, lng, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun isIgnoringBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return try {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            pm?.isIgnoringBatteryOptimizations(packageName) ?: true
        } catch (_: Exception) {
            true
        }
    }

    private fun formatAddress(addr: Address): String? {
        val street = listOfNotNull(addr.subThoroughfare, addr.thoroughfare)
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .joinToString(" ")
        val suburb = addr.locality ?: addr.subLocality ?: addr.subAdminArea ?: ""
        val state = addr.adminArea ?: ""
        val tail = listOf(suburb, state).filter { it.isNotEmpty() }.joinToString(" ")
        val parts = listOf(street, tail).filter { it.isNotEmpty() }
        return if (parts.isNotEmpty()) parts.joinToString(", ") else addr.featureName
    }

    private fun reverseGeocodeNative(lat: Double, lng: Double, result: MethodChannel.Result) {
        if (!Geocoder.isPresent()) {
            result.success(null)
            return
        }
        val geocoder = Geocoder(this, Locale("en", "AU"))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            try {
                geocoder.getFromLocation(lat, lng, 1, object : Geocoder.GeocodeListener {
                    override fun onGeocode(addresses: MutableList<Address>) {
                        val formatted = addresses.firstOrNull()?.let { formatAddress(it) }
                        mainHandler.post { result.success(formatted) }
                    }

                    override fun onError(errorMessage: String?) {
                        mainHandler.post { result.success(null) }
                    }
                })
            } catch (_: Exception) {
                result.success(null)
            }
        } else {
            geocodeExecutor.execute {
                val formatted = try {
                    @Suppress("DEPRECATION")
                    geocoder.getFromLocation(lat, lng, 1)?.firstOrNull()?.let { formatAddress(it) }
                } catch (_: Exception) {
                    null
                }
                mainHandler.post { result.success(formatted) }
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

    private fun areNotificationsAllowed(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) return false
        }
        return NotificationManagerCompat.from(this).areNotificationsEnabled()
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(NotificationManagerCompat.from(this).areNotificationsEnabled())
            return
        }
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        pendingNotificationResult?.success(false)
        pendingNotificationResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQ_POST_NOTIFICATIONS
        )
    }

    private fun requestBackgroundLocationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.success(true)
            return
        }
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_BACKGROUND_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        val hasForeground = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED || ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        if (!hasForeground) {
            result.success(false)
            return
        }
        pendingBackgroundLocationResult?.success(false)
        pendingBackgroundLocationResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION),
            REQ_BACKGROUND_LOCATION
        )
    }

    @Suppress("BatteryLife")
    private fun requestIgnoreBatteryOptimizations(): Boolean {
        if (isIgnoringBatteryOptimizations()) return true
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return try {
            val intent = Intent(
                Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                Uri.parse("package:$packageName")
            )
            startActivity(intent)
            true
        } catch (_: Exception) {
            try {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        when (requestCode) {
            REQ_POST_NOTIFICATIONS -> {
                val granted = grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
                pendingNotificationResult?.success(granted)
                pendingNotificationResult = null
            }
            REQ_BACKGROUND_LOCATION -> {
                val granted = grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
                if (granted) {
                    KiloClaimPassiveLocationReceiver.arm(this)
                }
                pendingBackgroundLocationResult?.success(granted)
                pendingBackgroundLocationResult = null
            }
        }
    }
}
