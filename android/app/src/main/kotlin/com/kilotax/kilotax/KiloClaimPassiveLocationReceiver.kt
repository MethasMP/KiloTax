package com.kiloclaim.kiloclaim

import android.Manifest
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import android.os.Build
import androidx.core.content.ContextCompat

/**
 * Passive background location wake-up receiver for Android vehicles without Bluetooth.
 * Uses PASSIVE_PROVIDER (zero extra GPS radio wakeups when idle) and promotes to
 * KiloClaimTelemetryService when sustained vehicle speed (>= 20 km/h) is observed.
 */
class KiloClaimPassiveLocationReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_PASSIVE_LOCATION = "com.kiloclaim.action.PASSIVE_LOCATION"
        private const val REQUEST_CODE = 4109
        private const val VEHICLE_SPEED_THRESHOLD_MS = 5.5f // ~19.8 km/h
        private const val MAX_ACCEPTABLE_ACCURACY_M = 65f

        fun arm(context: Context) {
            val hasFine = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.ACCESS_FINE_LOCATION
            ) == PackageManager.PERMISSION_GRANTED
            val hasBg = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.ACCESS_BACKGROUND_LOCATION
                ) == PackageManager.PERMISSION_GRANTED
            if (!hasFine || !hasBg) return

            val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return
            val pi = buildPendingIntent(context)
            try {
                lm.requestLocationUpdates(
                    LocationManager.PASSIVE_PROVIDER,
                    30_000L,
                    150f,
                    pi
                )
            } catch (_: SecurityException) {
            } catch (_: IllegalArgumentException) {
            }
        }

        private fun buildPendingIntent(context: Context): PendingIntent {
            val intent = Intent(context, KiloClaimPassiveLocationReceiver::class.java).apply {
                action = ACTION_PASSIVE_LOCATION
            }
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            return PendingIntent.getBroadcast(context, REQUEST_CODE, intent, flags)
        }
    }

    override fun onReceive(context: Context?, intent: Intent?) {
        val ctx = context ?: return
        if (intent?.action != ACTION_PASSIVE_LOCATION) return
        if (KiloClaimTelemetryService.isRunning) return

        val location: Location? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(LocationManager.KEY_LOCATION_CHANGED, Location::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(LocationManager.KEY_LOCATION_CHANGED)
        }
        location ?: return

        if (location.hasAccuracy() && location.accuracy > MAX_ACCEPTABLE_ACCURACY_M) return
        if (!location.hasSpeed() || location.speed < VEHICLE_SPEED_THRESHOLD_MS) return

        val serviceIntent = Intent(ctx, KiloClaimTelemetryService::class.java).apply {
            action = KiloClaimTelemetryService.ACTION_START_DRIVE
            putExtra(KiloClaimTelemetryService.EXTRA_BLUETOOTH_MATCHED, false)
        }
        try {
            ContextCompat.startForegroundService(ctx, serviceIntent)
        } catch (_: IllegalStateException) {
            // Android 12+ background foreground-service restriction guard.
        }
    }
}
