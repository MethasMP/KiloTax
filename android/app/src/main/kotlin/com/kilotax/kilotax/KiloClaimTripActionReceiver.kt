package com.kiloclaim.kiloclaim

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Handles lock-screen notification action buttons ("Mark as Work" / "Mark as Personal")
 * so users can classify auto-logged trips without opening the app.
 */
class KiloClaimTripActionReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_MARK_WORK = "com.kiloclaim.action.MARK_WORK"
        const val ACTION_MARK_PERSONAL = "com.kiloclaim.action.MARK_PERSONAL"
        const val EXTRA_TRIP_ID = "extra_trip_id"
        const val EXTRA_NOTIFICATION_ID = "extra_notification_id"
    }

    override fun onReceive(context: Context?, intent: Intent?) {
        val ctx = context ?: return
        val action = intent?.action ?: return

        val classification = when (action) {
            ACTION_MARK_WORK -> "business"
            ACTION_MARK_PERSONAL -> "personal"
            else -> return
        }

        val tripId = intent.getStringExtra(EXTRA_TRIP_ID)
        if (!tripId.isNullOrBlank()) {
            NativeTelemetryStore.classifyNativeTrip(ctx, tripId, classification)
        }

        val notificationId = intent.getIntExtra(EXTRA_NOTIFICATION_ID, -1)
        if (notificationId != -1) {
            val manager = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            manager?.cancel(notificationId)
        }
    }
}
