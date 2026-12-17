package com.kiloclaim.kiloclaim

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import java.util.Locale

/**
 * Foreground service that owns Android active-drive GPS recording independently
 * of MainActivity so tracking survives app swipe-kill and stops GPS when parked.
 */
class KiloClaimTelemetryService : Service() {
    companion object {
        const val ACTION_START_DRIVE = "com.kiloclaim.action.START_DRIVE"
        const val ACTION_SCHEDULE_STOP = "com.kiloclaim.action.SCHEDULE_STOP"
        const val EXTRA_BLUETOOTH_MATCHED = "extra_bluetooth_matched"
        const val EXTRA_MATCHED_VEHICLE_ID = "extra_matched_vehicle_id"

        private const val CHANNEL_ID = "kiloclaim_trip_tracking"
        private const val REVIEW_CHANNEL_ID = "kiloclaim_trip_review"
        private const val NOTIFICATION_ID = 4102
        private const val REVIEW_NOTIFICATION_BASE_ID = 5100
        private const val DISCONNECT_GRACE_MS = 180_000L
        private const val STATIONARY_AUTO_STOP_MS = 240_000L
        private const val CHECKPOINT_INTERVAL_MS = 30_000L
        private const val CHECKPOINT_DISTANCE_M = 500.0
        private const val MAX_PLAUSIBLE_SPEED_MS = 55.0
        private const val MAX_ROUTE_WAYPOINTS = 120
        private const val MIN_WAYPOINT_SPACING_M = 30.0f

        @Volatile
        var isRunning: Boolean = false
    }

    private enum class PowerState {
        DEEP_SLEEP,
        ACTIVE_DRIVING,
        DISCONNECT_GRACE
    }

    private val handler = Handler(Looper.getMainLooper())
    private var locationManager: LocationManager? = null
    private var powerState = PowerState.DEEP_SLEEP
    private var vehicleBluetoothMatched = false
    private var matchedVehicleId: String? = null

    private var startLocation: Location? = null
    private var lastLocation: Location? = null
    private var lastWaypointLocation: Location? = null
    private val routeWaypoints = mutableListOf<Pair<Double, Double>>()
    private var stationarySinceMs: Long? = null
    private var accumulatedDistanceMeters = 0.0
    private var tripStartTimeMs = 0L
    private var lastCheckpointTimeMs = 0L
    private var lastCheckpointDistanceMeters = 0.0
    private var consecutiveJumpRejections = 0

    private val disconnectGraceRunnable = Runnable {
        if (powerState == PowerState.DISCONNECT_GRACE) {
            finalizeAndStop()
        }
    }

    private val locationListener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            if (powerState == PowerState.DEEP_SLEEP) return
            if (!location.hasAccuracy() || location.accuracy !in 0f..65f) return
            if (location.latitude !in -90.0..90.0 || location.longitude !in -180.0..180.0) return
            // Monotonic fixes keep delayed callbacks and clock changes out of mileage.
            val stamp = location.elapsedRealtimeNanos
            if (stamp <= 0L || stamp > android.os.SystemClock.elapsedRealtimeNanos()) return
            if (lastLocation == null && location.time < tripStartTimeMs - 30_000L) return
            if (stamp <= (lastLocation?.elapsedRealtimeNanos ?: 0L)) return

            if (startLocation == null) {
                startLocation = location
                lastLocation = location
                lastCheckpointTimeMs = System.currentTimeMillis()
                appendRouteWaypoint(location, force = true)
                return
            }

            val prev = lastLocation ?: return
            val delta = location.distanceTo(prev).toDouble()
            val dtSec = (stamp - prev.elapsedRealtimeNanos) / 1_000_000_000.0
            val impliedSpeed = delta / dtSec

            if (delta > 3.0 && impliedSpeed <= MAX_PLAUSIBLE_SPEED_MS) {
                accumulatedDistanceMeters += delta
                lastLocation = location
                appendRouteWaypoint(location, force = false)
                stationarySinceMs = null
                consecutiveJumpRejections = 0
                val now = System.currentTimeMillis()
                if (now - lastCheckpointTimeMs >= CHECKPOINT_INTERVAL_MS ||
                    accumulatedDistanceMeters - lastCheckpointDistanceMeters >= CHECKPOINT_DISTANCE_M
                ) {
                    persistInflightCheckpoint(now)
                }
                if (powerState == PowerState.DISCONNECT_GRACE && location.speed >= 4.0f) {
                    handler.removeCallbacks(disconnectGraceRunnable)
                    powerState = PowerState.ACTIVE_DRIVING
                }
            } else if (delta > 3.0 && impliedSpeed > MAX_PLAUSIBLE_SPEED_MS) {
                consecutiveJumpRejections++
                if (consecutiveJumpRejections >= 2) {
                    lastLocation = location
                    consecutiveJumpRejections = 0
                }
            } else if (!vehicleBluetoothMatched &&
                location.hasSpeed() &&
                location.speed >= 0f &&
                location.speed < 0.8f
            ) {
                val now = System.currentTimeMillis()
                val since = stationarySinceMs ?: now.also { stationarySinceMs = it }
                if (now - since >= STATIONARY_AUTO_STOP_MS) {
                    finalizeAndStop()
                }
            }
        }

        @Deprecated("Deprecated in Java")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        override fun onProviderEnabled(provider: String) {}
        override fun onProviderDisabled(provider: String) {}
    }

    override fun onCreate() {
        super.onCreate()
        NativeTelemetryStore.recoverOrphanedCheckpointIfNeeded(this)
        locationManager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        ensureNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START_DRIVE -> {
                val btMatched = intent.getBooleanExtra(EXTRA_BLUETOOTH_MATCHED, false)
                val vid = intent.getStringExtra(EXTRA_MATCHED_VEHICLE_ID)
                handler.removeCallbacks(disconnectGraceRunnable)
                if (powerState == PowerState.DEEP_SLEEP) {
                    startForegroundRecording(btMatched, vid)
                } else {
                    vehicleBluetoothMatched = vehicleBluetoothMatched || btMatched
                    if (!vid.isNullOrBlank()) {
                        matchedVehicleId = vid
                    }
                    powerState = PowerState.ACTIVE_DRIVING
                }
            }
            ACTION_SCHEDULE_STOP -> {
                if (powerState == PowerState.ACTIVE_DRIVING) {
                    powerState = PowerState.DISCONNECT_GRACE
                    handler.removeCallbacks(disconnectGraceRunnable)
                    handler.postDelayed(disconnectGraceRunnable, DISCONNECT_GRACE_MS)
                }
            }
        }
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        isRunning = false
        handler.removeCallbacks(disconnectGraceRunnable)
        stopGpsUpdates()
        finalizeCompletedTripIfActive()
        super.onDestroy()
    }

    private fun startForegroundRecording(btMatched: Boolean, vehicleId: String?) {
        val hasFine = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val hasCoarse = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        if (!hasFine && !hasCoarse) {
            stopSelf()
            return
        }

        val notification = buildTrackingNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val hasBgLoc = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.ACCESS_BACKGROUND_LOCATION
            ) == PackageManager.PERMISSION_GRANTED
            val serviceType = if (btMatched && hasBgLoc) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION or
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
            } else if (btMatched) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
            } else {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
            }
            startForeground(NOTIFICATION_ID, notification, serviceType)
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }

        isRunning = true
        powerState = PowerState.ACTIVE_DRIVING
        vehicleBluetoothMatched = btMatched
        matchedVehicleId = vehicleId
        startLocation = null
        lastLocation = null
        lastWaypointLocation = null
        routeWaypoints.clear()
        stationarySinceMs = null
        consecutiveJumpRejections = 0
        accumulatedDistanceMeters = 0.0
        tripStartTimeMs = System.currentTimeMillis()
        lastCheckpointTimeMs = 0L
        lastCheckpointDistanceMeters = 0.0

        try {
            locationManager?.requestLocationUpdates(
                LocationManager.GPS_PROVIDER,
                3000L,
                10f,
                locationListener,
                Looper.getMainLooper()
            )
        } catch (_: SecurityException) {
            finalizeAndStop()
        } catch (_: IllegalArgumentException) {
            finalizeAndStop()
        }
    }

    private fun persistInflightCheckpoint(nowMs: Long) {
        val distanceKm = accumulatedDistanceMeters / 1000.0
        if (distanceKm < 0.05) return
        val encodedPolyline = NativeTelemetryStore.encodePolyline(routeWaypoints)
        NativeTelemetryStore.saveInflightCheckpoint(
            context = this,
            distanceKm = distanceKm,
            startedAtMs = tripStartTimeMs,
            lastUpdateMs = nowMs,
            startLat = startLocation?.latitude ?: 0.0,
            startLng = startLocation?.longitude ?: 0.0,
            lastLat = lastLocation?.latitude ?: 0.0,
            lastLng = lastLocation?.longitude ?: 0.0,
            vehicleBluetoothMatched = vehicleBluetoothMatched,
            routePolyline = encodedPolyline,
            matchedVehicleId = matchedVehicleId
        )
        lastCheckpointTimeMs = nowMs
        lastCheckpointDistanceMeters = accumulatedDistanceMeters
    }

    private fun finalizeCompletedTripIfActive() {
        val wasActive = powerState != PowerState.DEEP_SLEEP
        powerState = PowerState.DEEP_SLEEP
        isRunning = false
        consecutiveJumpRejections = 0

        if (wasActive) {
            val distanceKm = accumulatedDistanceMeters / 1000.0
            if (distanceKm >= 0.1) {
                lastLocation?.let { appendRouteWaypoint(it, force = true) }
                val encodedPolyline = NativeTelemetryStore.encodePolyline(routeWaypoints)
                val tripId = NativeTelemetryStore.appendCompletedTrip(
                    context = this,
                    distanceKm = distanceKm,
                    startedAtMs = tripStartTimeMs,
                    completedAtMs = System.currentTimeMillis(),
                    startLat = startLocation?.latitude ?: 0.0,
                    startLng = startLocation?.longitude ?: 0.0,
                    endLat = lastLocation?.latitude ?: 0.0,
                    endLng = lastLocation?.longitude ?: 0.0,
                    vehicleBluetoothMatched = vehicleBluetoothMatched,
                    routePolyline = encodedPolyline,
                    matchedVehicleId = matchedVehicleId
                )
                postTripReviewNotification(tripId, distanceKm)
            }
        }
        NativeTelemetryStore.clearInflightCheckpoint(this)
        matchedVehicleId = null
        routeWaypoints.clear()
        lastWaypointLocation = null
    }

    private fun finalizeAndStop() {
        handler.removeCallbacks(disconnectGraceRunnable)
        stopGpsUpdates()
        finalizeCompletedTripIfActive()
        KiloClaimPassiveLocationReceiver.arm(this)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    private fun appendRouteWaypoint(location: Location, force: Boolean) {
        if (!force) {
            val prev = lastWaypointLocation
            if (prev != null && location.distanceTo(prev) < MIN_WAYPOINT_SPACING_M) {
                return
            }
        }
        if (routeWaypoints.size >= MAX_ROUTE_WAYPOINTS) {
            val reduced = routeWaypoints.filterIndexed { idx, _ -> idx == 0 || idx % 2 == 0 }
            routeWaypoints.clear()
            routeWaypoints.addAll(reduced)
        }
        routeWaypoints.add(Pair(location.latitude, location.longitude))
        lastWaypointLocation = location
    }

    private fun stopGpsUpdates() {
        try {
            locationManager?.removeUpdates(locationListener)
        } catch (_: SecurityException) {
        }
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            val trackingChannel = NotificationChannel(
                CHANNEL_ID,
                "KiloClaim Trip Tracking",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Active while your vehicle is driving to log ATO-compliant mileage."
                setShowBadge(false)
            }
            val reviewChannel = NotificationChannel(
                REVIEW_CHANNEL_ID,
                "KiloClaim Trip Review",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Quick Work/Personal classification for auto-logged trips."
            }
            manager?.createNotificationChannel(trackingChannel)
            manager?.createNotificationChannel(reviewChannel)
        }
    }

    private fun postTripReviewNotification(tripId: String, distanceKm: Double) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        val notificationId = REVIEW_NOTIFICATION_BASE_ID + (tripId.hashCode() and 0x7FFF)
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0

        val workIntent = Intent(this, KiloClaimTripActionReceiver::class.java).apply {
            action = KiloClaimTripActionReceiver.ACTION_MARK_WORK
            putExtra(KiloClaimTripActionReceiver.EXTRA_TRIP_ID, tripId)
            putExtra(KiloClaimTripActionReceiver.EXTRA_NOTIFICATION_ID, notificationId)
        }
        val personalIntent = Intent(this, KiloClaimTripActionReceiver::class.java).apply {
            action = KiloClaimTripActionReceiver.ACTION_MARK_PERSONAL
            putExtra(KiloClaimTripActionReceiver.EXTRA_TRIP_ID, tripId)
            putExtra(KiloClaimTripActionReceiver.EXTRA_NOTIFICATION_ID, notificationId)
        }

        val workPendingIntent = PendingIntent.getBroadcast(
            this,
            notificationId * 2,
            workIntent,
            piFlags
        )
        val personalPendingIntent = PendingIntent.getBroadcast(
            this,
            notificationId * 2 + 1,
            personalIntent,
            piFlags
        )

        val notification = NotificationCompat.Builder(this, REVIEW_CHANNEL_ID)
            .setContentTitle("KiloClaim Auto-Log Complete")
            .setContentText(String.format(Locale.US, "Recorded %.1f km trip. Tap to classify.", distanceKm))
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setAutoCancel(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .addAction(0, "Mark as Work", workPendingIntent)
            .addAction(0, "Mark as Personal", personalPendingIntent)
            .build()

        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        manager?.notify(notificationId, notification)
    }

    private fun buildTrackingNotification(): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("KiloClaim Auto-Tracking")
            .setContentText("Recording drive in background (GPS sleeps when parked)")
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }
}
