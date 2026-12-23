package io.github.erickrad.remoteit

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.OpenableColumns
import android.util.Log
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.Settings
import android.view.KeyEvent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

// A FragmentActivity because the biometric prompt needs one.
class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val PICK_FILES = 7
    }

    private var channel: MethodChannel? = null
    private var captureVolume = false
    private var shared: String? = null
    private var sharedFiles: List<Uri> = emptyList()
    private var picking: MethodChannel.Result? = null
    private var bluetooth: BluetoothInput? = null

    private val wifiLock by lazy {
        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val mode = if (Build.VERSION.SDK_INT >= 29) WifiManager.WIFI_MODE_FULL_LOW_LATENCY
        else @Suppress("DEPRECATION") WifiManager.WIFI_MODE_FULL_HIGH_PERF
        wifi.createWifiLock(mode, "remoteit:control").apply { setReferenceCounted(false) }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        readShared(intent)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "remoteit/device")
        channel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "name" -> result.success(
                    Settings.Global.getString(contentResolver, "device_name") ?: Build.MODEL
                )
                "controlling" -> {
                    val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.arguments == true) {
                        window.addFlags(flag)
                        wifiLock.acquire()
                    } else {
                        window.clearFlags(flag)
                        wifiLock.release()
                    }
                    result.success(null)
                }
                "captureVolume" -> {
                    captureVolume = call.arguments == true
                    result.success(null)
                }
                "takeShared" -> {
                    result.success(shared)
                    shared = null
                }
                "takeSharedFiles" -> {
                    val uris = sharedFiles
                    sharedFiles = emptyList()
                    copyOut(uris, result)
                }
                "pickFiles" -> {
                    picking?.success(emptyList<Any>())
                    picking = result
                    @Suppress("DEPRECATION")
                    startActivityForResult(
                        Intent(Intent.ACTION_OPEN_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE)
                            .setType("*/*")
                            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true),
                        PICK_FILES
                    )
                }
                else -> if (call.method.startsWith("bluetooth.")) onBluetooth(call, result)
                else result.notImplemented()
            }
        }
    }

    private fun onBluetooth(call: MethodCall, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 28) return result.error("unsupported", null, null)
        val input = bluetooth ?: BluetoothInput(this) { state, name, address ->
            channel?.invokeMethod(
                "bluetooth", mapOf("state" to state, "name" to name, "address" to address)
            )
        }.also { bluetooth = it }
        when (call.method) {
            "bluetooth.start" -> {
                input.start()
                result.success(null)
            }
            "bluetooth.stop" -> {
                input.stop()
                result.success(null)
            }
            "bluetooth.visible" -> {
                input.makeVisible()
                result.success(null)
            }
            "bluetooth.computers" -> result.success(input.computers())
            "bluetooth.connect" -> {
                input.connect(call.arguments as String)
                result.success(null)
            }
            "bluetooth.wheels" -> result.success(input.fineWheels())
            "bluetooth.send" -> result.success(
                input.send(call.argument<Int>("id")!!, call.argument<ByteArray>("data")!!)
            )
            else -> result.notImplemented()
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (Build.VERSION.SDK_INT >= 28 && requestCode == BluetoothInput.PERMISSION_REQUEST) {
            bluetooth?.onPermission(
                grantResults.isNotEmpty() &&
                    grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            )
        }
    }

    @Deprecated("The Activity Result API needs a ComponentActivity setup")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_FILES) return
        val result = picking ?: return
        picking = null
        val uris = data?.clipData?.let { c -> List(c.itemCount) { c.getItemAt(it).uri } }
            ?: listOfNotNull(data?.data)
        copyOut(if (resultCode == RESULT_OK) uris else emptyList(), result)
    }

    /// Copies into the cache, off the main thread: the grant to read a shared
    /// file can end with the activity, and Dart reads plain files.
    private fun copyOut(uris: List<Uri>, result: MethodChannel.Result) {
        Thread {
            val files = uris.map { uri ->
                var name = uri.lastPathSegment?.substringAfterLast('/') ?: "file"
                try {
                    contentResolver.query(
                        uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null
                    )?.use { c -> if (c.moveToFirst()) c.getString(0)?.let { name = it } }
                    val dir = File(cacheDir, "outbox/${System.nanoTime()}").apply { mkdirs() }
                    val target = File(dir, "file")
                    contentResolver.openInputStream(uri)!!.use { input ->
                        target.outputStream().use { input.copyTo(it) }
                    }
                    mapOf("path" to target.path, "name" to name)
                } catch (e: Exception) {
                    Log.w("RemoteIT", "Cannot read $uri", e)
                    mapOf("name" to name) // no path: Dart says it could not be read
                }
            }
            runOnUiThread { result.success(files) }
        }.start()
    }

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= 28) bluetooth?.stop()
        if (wifiLock.isHeld) wifiLock.release()
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (readShared(intent)) channel?.invokeMethod("shared", null)
    }

    private fun readShared(intent: Intent?): Boolean {
        // After Android restores the task the old intent comes back: ignore it.
        val restored = (intent?.flags ?: 0) and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (intent == null || restored) return false
        @Suppress("DEPRECATION")
        when (intent.action) {
            Intent.ACTION_SEND -> {
                val file = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
                if (file != null) sharedFiles = listOf(file)
                else shared = intent.getStringExtra(Intent.EXTRA_TEXT) ?: return false
            }
            Intent.ACTION_SEND_MULTIPLE ->
                sharedFiles = intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                    ?: return false
            else -> return false
        }
        return true
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val up = when (event.keyCode) {
            KeyEvent.KEYCODE_VOLUME_UP -> true
            KeyEvent.KEYCODE_VOLUME_DOWN -> false
            else -> return super.dispatchKeyEvent(event)
        }
        if (!captureVolume) return super.dispatchKeyEvent(event)
        // Down and up both, so with the air mouse a button can be held for a drag.
        val down = when (event.action) {
            KeyEvent.ACTION_DOWN -> true
            KeyEvent.ACTION_UP -> false
            else -> return true
        }
        channel?.invokeMethod(
            "volumeKey", mapOf("up" to up, "down" to down, "repeat" to (event.repeatCount > 0))
        )
        return true
    }
}
