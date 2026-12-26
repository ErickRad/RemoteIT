package io.github.erickrad.remoteit

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothClass
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHidDevice
import android.bluetooth.BluetoothHidDeviceAppQosSettings
import android.bluetooth.BluetoothHidDeviceAppSdpSettings
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import androidx.annotation.RequiresApi

/**
 * Makes the phone a Bluetooth mouse and keyboard. The computer needs no program:
 * it pairs with the phone like with any other mouse.
 *
 * [tell] gets the state, and the name and address of the computer if there is one.
 */
@RequiresApi(28)
@SuppressLint("MissingPermission") // every entry point checks `allowed` first
class BluetoothInput(
    private val activity: Activity,
    private val tell: (state: String, name: String?, address: String?) -> Unit,
) {
    companion object {
        const val PERMISSION_REQUEST = 4780

        val permissions: Array<String> =
            if (Build.VERSION.SDK_INT >= 31) arrayOf(
                Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_ADVERTISE
            ) else arrayOf()

        private fun bytes(hex: String) =
            hex.filterNot { it.isWhitespace() }.chunked(2).map { it.toInt(16).toByte() }.toByteArray()

        /**
         * 1: mouse with 5 buttons, 16-bit movement and both wheels in 1/120 of a notch, if the
         * computer turns that on through the feature report. 2: keyboard. 3: media keys.
         */
        private val DESCRIPTOR = bytes(
            """
            05 01 09 02 A1 01 85 01 09 01 A1 00
              05 09 19 01 29 05 15 00 25 01 95 05 75 01 81 02 95 01 75 03 81 03
              05 01 09 30 09 31 16 01 80 26 FF 7F 75 10 95 02 81 06
              A1 02
                09 48 15 00 25 01 35 01 45 78 75 02 95 01 B1 02
                35 00 45 00 09 38 16 01 80 26 FF 7F 75 10 95 01 81 06
              C0
              A1 02
                05 01 09 48 15 00 25 01 35 01 45 78 75 02 95 01 B1 02
                35 00 45 00 05 0C 0A 38 02 16 01 80 26 FF 7F 75 10 95 01 81 06
              C0
              75 04 95 01 B1 03
            C0 C0
            05 01 09 06 A1 01 85 02
              05 07 19 E0 29 E7 15 00 25 01 75 01 95 08 81 02
              95 01 75 08 81 03
              95 06 75 08 15 00 26 E7 00 19 00 29 E7 81 00
            C0
            05 0C 09 01 A1 01 85 03
              15 00 26 FF 03 19 00 2A FF 03 75 10 95 01 81 00
            C0
            """
        )
    }

    private val adapter: BluetoothAdapter? =
        (activity.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager?)?.adapter
    private var hid: BluetoothHidDevice? = null
    private var registered = false
    private var computer: BluetoothDevice? = null
    private var wanted: String? = null
    private var started = false
    private var wheelMode = 0

    private val allowed
        get() = permissions.all {
            activity.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
        }

    private fun report(state: String, device: BluetoothDevice? = computer) =
        activity.runOnUiThread { tell(state, device?.let { it.alias ?: it.name }, device?.address) }

    private val callback = object : BluetoothHidDevice.Callback() {
        override fun onAppStatusChanged(device: BluetoothDevice?, isRegistered: Boolean) {
            registered = isRegistered
            if (!isRegistered) {
                computer = null
                if (started) report("off")
                return
            }
            report("ready")
            wanted?.let { connect(it) }
        }

        override fun onConnectionStateChanged(device: BluetoothDevice, state: Int) {
            when (state) {
                BluetoothProfile.STATE_CONNECTED -> {
                    computer = device
                    report("connected")
                }
                BluetoothProfile.STATE_CONNECTING -> report("connecting", device)
                BluetoothProfile.STATE_DISCONNECTED -> if (computer == null || computer == device) {
                    computer = null
                    wheelMode = 0
                    report("ready", device)
                }
            }
        }

        override fun onGetReport(device: BluetoothDevice, type: Byte, id: Byte, size: Int) {
            val data = when (id.toInt()) {
                1 -> if (type == BluetoothHidDevice.REPORT_TYPE_FEATURE)
                    byteArrayOf(wheelMode.toByte()) else ByteArray(9)
                2 -> ByteArray(8)
                3 -> ByteArray(2)
                else -> {
                    hid?.reportError(device, BluetoothHidDevice.ERROR_RSP_INVALID_RPT_ID)
                    return
                }
            }
            hid?.replyReport(device, type, id, data)
        }

        override fun onSetReport(device: BluetoothDevice, type: Byte, id: Byte, data: ByteArray) {
            if (type == BluetoothHidDevice.REPORT_TYPE_FEATURE && id.toInt() == 1 && data.isNotEmpty()) {
                wheelMode = data.last().toInt() and 0x0f
            }
            hid?.reportError(device, BluetoothHidDevice.ERROR_RSP_SUCCESS)
        }
    }

    /** Pairing ends after the system's dialog has closed, so the list has to hear of it. */
    private val onPaired = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (registered && computer == null) report("ready")
        }
    }

    fun start() {
        val adapter = adapter ?: return tell("unsupported", null, null)
        if (!started) activity.registerReceiver(
            onPaired, IntentFilter(BluetoothDevice.ACTION_BOND_STATE_CHANGED)
        )
        started = true
        if (!allowed) return activity.requestPermissions(permissions, PERMISSION_REQUEST)
        if (!adapter.isEnabled) return tell("off", null, null)
        if (registered) return report(if (computer != null) "connected" else "ready")
        val asked = adapter.getProfileProxy(activity, object : BluetoothProfile.ServiceListener {
            override fun onServiceConnected(profile: Int, proxy: BluetoothProfile) {
                if (!started) return adapter.closeProfileProxy(profile, proxy)
                hid = proxy as BluetoothHidDevice
                val ok = hid!!.registerApp(
                    BluetoothHidDeviceAppSdpSettings(
                        "RemoteIT", "Phone as mouse and keyboard", "RemoteIT",
                        BluetoothHidDevice.SUBCLASS1_COMBO, DESCRIPTOR
                    ),
                    null,
                    BluetoothHidDeviceAppQosSettings(
                        BluetoothHidDeviceAppQosSettings.SERVICE_BEST_EFFORT, 800, 9, 0, 11250,
                        BluetoothHidDeviceAppQosSettings.MAX
                    ),
                    activity.mainExecutor, callback
                )
                if (ok) MouseService.start(activity) else report("unsupported")
            }

            override fun onServiceDisconnected(profile: Int) {
                hid = null
                registered = false
                computer = null
                if (started) report("off")
            }
        }, BluetoothProfile.HID_DEVICE)
        if (!asked) tell("unsupported", null, null)
    }

    fun onPermission(granted: Boolean) = if (granted) start() else tell("denied", null, null)

    /** Lets computers find the phone for 3 minutes. Also turns Bluetooth on. */
    fun makeVisible() {
        if (!allowed) return
        activity.startActivity(
            Intent(BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE)
                .putExtra(BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION, 180)
        )
    }

    /** Paired devices that say they are computers or TVs. */
    fun computers(): List<Map<String, String?>> =
        if (!allowed) emptyList() else adapter?.bondedDevices.orEmpty()
            .filter {
                it.bluetoothClass?.majorDeviceClass == BluetoothClass.Device.Major.COMPUTER ||
                    it.bluetoothClass?.deviceClass ==
                    BluetoothClass.Device.AUDIO_VIDEO_VIDEO_DISPLAY_AND_LOUDSPEAKER
            }
            .map { mapOf("name" to (it.alias ?: it.name), "address" to it.address) }

    fun connect(address: String) {
        wanted = address
        val hid = hid ?: return
        if (!allowed || !registered || computer?.address == address) return
        computer?.let { hid.disconnect(it) }
        hid.connect(adapter!!.getRemoteDevice(address))
    }

    /** False when the report could not be queued. */
    fun send(id: Int, data: ByteArray): Boolean {
        val device = computer ?: return false
        return hid?.sendReport(device, id, data) ?: false
    }

    /** Whether the computer takes the wheels in 1/120 of a notch: vertical, horizontal. */
    fun fineWheels() = listOf(wheelMode and 3 != 0, wheelMode shr 2 and 3 != 0)

    fun stop() {
        if (started) activity.unregisterReceiver(onPaired)
        MouseService.stop(activity)
        started = false
        wanted = null
        val hid = hid ?: return
        if (allowed) {
            computer?.let { hid.disconnect(it) }
            if (registered) hid.unregisterApp()
            adapter?.closeProfileProxy(BluetoothProfile.HID_DEVICE, hid)
        }
        this.hid = null
        registered = false
        computer = null
    }
}
