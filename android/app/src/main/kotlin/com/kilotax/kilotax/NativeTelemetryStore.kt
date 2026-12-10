package com.kiloclaim.kiloclaim

import android.Manifest
import android.bluetooth.BluetoothClass
import android.bluetooth.BluetoothDevice
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.roundToInt

/**
 * Shared persistent store for Android native telemetry across MainActivity,
 * KiloClaimBluetoothReceiver, and KiloClaimTelemetryService.
 */
object NativeTelemetryStore {
    private const val PREFS_NAME = "kiloclaim_native_telemetry_prefs"
    private const val KEY_TARGET_BT_NAME = "kiloclaim_native_target_bt_name"
    private const val KEY_TARGET_BT_UUID = "kiloclaim_native_target_bt_uuid"
    private const val KEY_VEHICLE_BT_TARGETS = "kiloclaim_native_vehicle_bt_targets"
    private const val KEY_COMPLETED_TRIPS = "kiloclaim_native_completed_trips"
    private const val KEY_INFLIGHT_CHECKPOINT = "kiloclaim_native_inflight_checkpoint"

    const val HYSTERESIS_WINDOW_MS = 90_000L
    private const val ORPHAN_CHECKPOINT_AGE_MS = 300_000L
    private const val CONFIDENCE_BLUETOOTH_CAR_AUDIO = 0.92
    private const val CONFIDENCE_MOTION_AUTOMOTIVE_ONLY = 0.55
    private val storeLock = Any()

    fun setTargetBluetoothTarget(context: Context, name: String?, uuid: String?) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().apply {
            if (!name.isNullOrBlank()) {
                putString(KEY_TARGET_BT_NAME, name.lowercase().trim())
            } else {
                remove(KEY_TARGET_BT_NAME)
            }
            if (!uuid.isNullOrBlank()) {
                putString(KEY_TARGET_BT_UUID, uuid.lowercase().trim())
            } else {
                remove(KEY_TARGET_BT_UUID)
            }
            apply()
        }
    }

    fun hasTargetBluetoothConfigured(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val name = prefs.getString(KEY_TARGET_BT_NAME, null)
        val uuid = prefs.getString(KEY_TARGET_BT_UUID, null)
        return !name.isNullOrBlank() || !uuid.isNullOrBlank()
    }

    fun isCarAudioDevice(context: Context, device: BluetoothDevice): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED
            ) {
                false
            } else {
                device.bluetoothClass?.deviceClass == BluetoothClass.Device.AUDIO_VIDEO_CAR_AUDIO
            }
        } catch (_: SecurityException) {
            false
        }
    }

    fun setVehicleBluetoothTargets(context: Context, targets: List<Map<*, *>>) {
        val arr = JSONArray()
        for (item in targets) {
            val vehicleId = (item["vehicleId"] as? String)?.trim() ?: ""
            val name = (item["name"] as? String)?.lowercase()?.trim() ?: ""
            val uuid = (item["uuid"] as? String)?.lowercase()?.trim() ?: ""
            if (vehicleId.isNotEmpty() && (name.isNotEmpty() || uuid.isNotEmpty())) {
                arr.put(
                    JSONObject().apply {
                        put("vehicleId", vehicleId)
                        put("name", name)
                        put("uuid", uuid)
                    }
                )
            }
        }
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putString(KEY_VEHICLE_BT_TARGETS, arr.toString()).apply()
    }

    fun resolveMatchedVehicleId(context: Context, device: BluetoothDevice): String? {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_VEHICLE_BT_TARGETS, null) ?: return null
        val arr = try {
            JSONArray(raw)
        } catch (_: Exception) {
            return null
        }

        val address = device.address?.lowercase()?.trim()
        val deviceName = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED
            ) {
                null
            } else {
                device.name?.lowercase()?.trim()
            }
        } catch (_: SecurityException) {
            null
        }

        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val vehicleId = obj.optString("vehicleId", "")
            val targetName = obj.optString("name", "")
            val targetUuid = obj.optString("uuid", "")
            if (targetUuid.isNotEmpty() && address == targetUuid) {
                return vehicleId.ifEmpty { null }
            }
            if (targetName.isNotEmpty()) {
                if (address == targetName) return vehicleId.ifEmpty { null }
                if (deviceName != null && (deviceName == targetName || deviceName.contains(targetName))) {
                    return vehicleId.ifEmpty { null }
                }
            }
        }
        return null
    }

    fun matchesTargetDevice(context: Context, device: BluetoothDevice): Boolean {
        if (resolveMatchedVehicleId(context, device) != null) return true
        if (isCarAudioDevice(context, device)) return true

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val targetName = prefs.getString(KEY_TARGET_BT_NAME, null)
        val targetUuid = prefs.getString(KEY_TARGET_BT_UUID, null)
        if (targetName.isNullOrBlank() && targetUuid.isNullOrBlank()) return false

        val address = device.address?.lowercase()?.trim()
        if (!targetUuid.isNullOrBlank() && address == targetUuid) {
            return true
        }

        val deviceName = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED
            ) {
                null
            } else {
                device.name?.lowercase()?.trim()
            }
        } catch (_: SecurityException) {
            null
        }

        if (!targetName.isNullOrBlank()) {
            if (address == targetName) return true
            if (deviceName != null && (deviceName == targetName || deviceName.contains(targetName))) {
                return true
            }
        }
        return false
    }

    fun appendCompletedTrip(
        context: Context,
        distanceKm: Double,
        startedAtMs: Long,
        completedAtMs: Long,
        startLat: Double,
        startLng: Double,
        endLat: Double,
        endLng: Double,
        vehicleBluetoothMatched: Boolean,
        routePolyline: String? = null,
        matchedVehicleId: String? = null
    ): String {
        synchronized(storeLock) {
            val tripId = "native_${completedAtMs}_${java.util.UUID.randomUUID().toString().take(8)}"
            val tripJson = JSONObject().apply {
                put("id", tripId)
                put("distanceKm", (distanceKm * 100.0).roundToInt() / 100.0)
                put("startedAt", startedAtMs)
                put("completedAt", completedAtMs)
                put("startLatitude", startLat)
                put("startLongitude", startLng)
                put("endLatitude", endLat)
                put("endLongitude", endLng)
                put("source", if (vehicleBluetoothMatched) "native_bluetooth_auto" else "native_motion_geofence")
                put("vehicleBluetoothMatched", vehicleBluetoothMatched)
                put("isCarAudio", vehicleBluetoothMatched)
                put("detectionSource", if (vehicleBluetoothMatched) "bluetoothCarAudio" else "motionAutomotiveOnly")
                put("confidence", if (vehicleBluetoothMatched) CONFIDENCE_BLUETOOTH_CAR_AUDIO else CONFIDENCE_MOTION_AUTOMOTIVE_ONLY)
                if (!routePolyline.isNullOrBlank()) {
                    put("routePolyline", routePolyline)
                }
                if (!matchedVehicleId.isNullOrBlank()) {
                    put("matchedVehicleId", matchedVehicleId)
                }
            }

            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_COMPLETED_TRIPS, "[]") ?: "[]"
            val arr = try {
                JSONArray(raw)
            } catch (_: Exception) {
                JSONArray()
            }
            arr.put(tripJson)
            prefs.edit().putString(KEY_COMPLETED_TRIPS, arr.toString()).apply()
            return tripId
        }
    }

    fun saveInflightCheckpoint(
        context: Context,
        distanceKm: Double,
        startedAtMs: Long,
        lastUpdateMs: Long,
        startLat: Double,
        startLng: Double,
        lastLat: Double,
        lastLng: Double,
        vehicleBluetoothMatched: Boolean,
        routePolyline: String? = null,
        matchedVehicleId: String? = null
    ) {
        synchronized(storeLock) {
            val checkpointJson = JSONObject().apply {
                put("distanceKm", (distanceKm * 100.0).roundToInt() / 100.0)
                put("startedAt", startedAtMs)
                put("lastUpdateMs", lastUpdateMs)
                put("startLatitude", startLat)
                put("startLongitude", startLng)
                put("endLatitude", lastLat)
                put("endLongitude", lastLng)
                put("vehicleBluetoothMatched", vehicleBluetoothMatched)
                if (!routePolyline.isNullOrBlank()) {
                    put("routePolyline", routePolyline)
                }
                if (!matchedVehicleId.isNullOrBlank()) {
                    put("matchedVehicleId", matchedVehicleId)
                }
            }
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit().putString(KEY_INFLIGHT_CHECKPOINT, checkpointJson.toString()).apply()
        }
    }

    fun clearInflightCheckpoint(context: Context) {
        synchronized(storeLock) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit().remove(KEY_INFLIGHT_CHECKPOINT).apply()
        }
    }

    fun recoverOrphanedCheckpointIfNeeded(context: Context) {
        synchronized(storeLock) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_INFLIGHT_CHECKPOINT, null) ?: return
            val obj = try {
                JSONObject(raw)
            } catch (_: Exception) {
                prefs.edit().remove(KEY_INFLIGHT_CHECKPOINT).apply()
                return
            }

            val lastUpdateMs = obj.optLong("lastUpdateMs", 0L)
            if (lastUpdateMs <= 0L) {
                prefs.edit().remove(KEY_INFLIGHT_CHECKPOINT).apply()
                return
            }

            val ageMs = System.currentTimeMillis() - lastUpdateMs
            if (ageMs <= ORPHAN_CHECKPOINT_AGE_MS) {
                return
            }

            val distanceKm = obj.optDouble("distanceKm", 0.0)
            if (distanceKm >= 0.1) {
                val startedAtMs = obj.optLong("startedAt", lastUpdateMs)
                val polyline = obj.optString("routePolyline", "").ifEmpty { null }
                val matchedVid = obj.optString("matchedVehicleId", "").ifEmpty { null }
                appendCompletedTrip(
                    context = context,
                    distanceKm = distanceKm,
                    startedAtMs = startedAtMs,
                    completedAtMs = lastUpdateMs,
                    startLat = obj.optDouble("startLatitude", 0.0),
                    startLng = obj.optDouble("startLongitude", 0.0),
                    endLat = obj.optDouble("endLatitude", 0.0),
                    endLng = obj.optDouble("endLongitude", 0.0),
                    vehicleBluetoothMatched = obj.optBoolean("vehicleBluetoothMatched", false),
                    routePolyline = polyline,
                    matchedVehicleId = matchedVid
                )
            }
            prefs.edit().remove(KEY_INFLIGHT_CHECKPOINT).apply()
        }
    }

    fun classifyNativeTrip(context: Context, tripId: String, classification: String): Boolean {
        if (tripId.isBlank()) return false
        synchronized(storeLock) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_COMPLETED_TRIPS, null) ?: return false
            val arr = try {
                JSONArray(raw)
            } catch (_: Exception) {
                return false
            }
            var updated = false
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                if (obj.optString("id") == tripId) {
                    obj.put("classification", classification)
                    obj.put("requiresReview", false)
                    updated = true
                    break
                }
            }
            if (updated) {
                prefs.edit().putString(KEY_COMPLETED_TRIPS, arr.toString()).apply()
            }
            return updated
        }
    }

    fun getCompletedNativeTrips(context: Context): List<Map<String, Any>> {
        synchronized(storeLock) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_COMPLETED_TRIPS, null) ?: return emptyList()
            val arr = try {
                JSONArray(raw)
            } catch (_: Exception) {
                return emptyList()
            }
            val list = mutableListOf<Map<String, Any>>()
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val btMatched = obj.optBoolean("vehicleBluetoothMatched", true)
                val detectionSource = obj.optString(
                    "detectionSource",
                    if (btMatched) "bluetoothCarAudio" else "motionAutomotiveOnly"
                )
                val confidence = obj.optDouble(
                    "confidence",
                    if (btMatched) CONFIDENCE_BLUETOOTH_CAR_AUDIO else CONFIDENCE_MOTION_AUTOMOTIVE_ONLY
                )
                val isCarAudio = obj.optBoolean("isCarAudio", btMatched)
                val entry = mutableMapOf<String, Any>(
                    "id" to obj.optString("id"),
                    "distanceKm" to obj.optDouble("distanceKm", 0.0),
                    "startedAt" to obj.optLong("startedAt", 0L),
                    "completedAt" to obj.optLong("completedAt", 0L),
                    "startLatitude" to obj.optDouble("startLatitude", 0.0),
                    "startLongitude" to obj.optDouble("startLongitude", 0.0),
                    "endLatitude" to obj.optDouble("endLatitude", 0.0),
                    "endLongitude" to obj.optDouble("endLongitude", 0.0),
                    "source" to obj.optString("source", "native_bluetooth_auto"),
                    "vehicleBluetoothMatched" to btMatched,
                    "isCarAudio" to isCarAudio,
                    "detectionSource" to detectionSource,
                    "confidence" to confidence
                )
                val polyline = obj.optString("routePolyline", "")
                if (polyline.isNotEmpty()) {
                    entry["routePolyline"] = polyline
                }
                val matchedVid = obj.optString("matchedVehicleId", "")
                if (matchedVid.isNotEmpty()) {
                    entry["matchedVehicleId"] = matchedVid
                }
                val classification = obj.optString("classification", "")
                if (classification.isNotEmpty()) {
                    entry["classification"] = classification
                }
                if (obj.has("requiresReview")) {
                    entry["requiresReview"] = obj.optBoolean("requiresReview", false)
                }
                list.add(entry)
            }
            return list
        }
    }

    fun encodePolyline(points: List<Pair<Double, Double>>): String? {
        if (points.size < 2) return null
        val sb = StringBuilder()
        var prevLat = 0
        var prevLng = 0
        var validCount = 0
        for ((lat, lng) in points) {
            if (!lat.isFinite() || !lng.isFinite() || kotlin.math.abs(lat) > 90.0 || kotlin.math.abs(lng) > 180.0) {
                continue
            }
            val latE5 = (lat * 1e5).roundToInt()
            val lngE5 = (lng * 1e5).roundToInt()
            encodeSignedValue(latE5 - prevLat, sb)
            encodeSignedValue(lngE5 - prevLng, sb)
            prevLat = latE5
            prevLng = lngE5
            validCount++
        }
        return if (validCount >= 2) sb.toString() else null
    }

    private fun encodeSignedValue(value: Int, sb: StringBuilder) {
        var v = if (value < 0) (value shl 1).inv() else (value shl 1)
        while (v >= 0x20) {
            sb.append(((0x20 or (v and 0x1f)) + 63).toChar())
            v = v ushr 5
        }
        sb.append((v + 63).toChar())
    }

    fun acknowledgeNativeTripsIngested(context: Context, tripIds: List<String>) {
        if (tripIds.isEmpty()) return
        synchronized(storeLock) {
            val idSet = tripIds.toSet()
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_COMPLETED_TRIPS, null) ?: return
            val arr = try {
                JSONArray(raw)
            } catch (_: Exception) {
                return
            }
            val remaining = JSONArray()
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                if (!idSet.contains(obj.optString("id"))) {
                    remaining.put(obj)
                }
            }
            prefs.edit().putString(KEY_COMPLETED_TRIPS, remaining.toString()).apply()
        }
    }
}
