package com.kilotax.kilotax

import android.Manifest
import android.bluetooth.BluetoothDevice
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat

/**
 * Native Android BroadcastReceiver for vehicle Bluetooth connect/disconnect events.
 * Wakes or notifies KiloClaim when a paired car Bluetooth device connects/disconnects,
 * even when the Flutter UI is backgrounded or killed.
 */
class BluetoothTripReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "KiloClaimBTReceiver"
        const val ACTION_BT_TRIP_EVENT = "com.kilotax.kilotax.BT_TRIP_EVENT"
        private const val PREFS_NAME = "FlutterSharedPreferences"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action != BluetoothDevice.ACTION_ACL_CONNECTED &&
            action != BluetoothDevice.ACTION_ACL_DISCONNECTED
        ) {
            return
        }

        val device: BluetoothDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
        }

        val deviceName = resolveDeviceName(context, device)
        val deviceAddress = device?.address ?: ""
        val isConnected = action == BluetoothDevice.ACTION_ACL_CONNECTED

        Log.d(TAG, "Bluetooth ACL event: connected=$isConnected name=$deviceName addr=$deviceAddress")

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putBoolean("flutter.kiloclaim_bt_is_connected", isConnected)
            .putString("flutter.kiloclaim_bt_last_device_name", deviceName)
            .putString("flutter.kiloclaim_bt_last_device_address", deviceAddress)
            .putLong("flutter.kiloclaim_bt_last_event_ms", System.currentTimeMillis())
            .apply()

        val internalIntent = Intent(ACTION_BT_TRIP_EVENT).apply {
            setPackage(context.packageName)
            putExtra("connected", isConnected)
            putExtra("deviceName", deviceName)
            putExtra("deviceAddress", deviceAddress)
        }
        context.sendBroadcast(internalIntent)
    }

    private fun resolveDeviceName(context: Context, device: BluetoothDevice?): String {
        if (device == null) return ""
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val granted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.BLUETOOTH_CONNECT
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) return ""
        }
        return try {
            device.name ?: ""
        } catch (e: SecurityException) {
            Log.w(TAG, "Missing BLUETOOTH_CONNECT permission reading device name", e)
            ""
        }
    }
}
