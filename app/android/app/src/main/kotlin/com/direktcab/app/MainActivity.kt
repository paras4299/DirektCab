package com.direktcab.app

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var asked: MethodChannel.Result? = null
    private var waiting: Map<String, Any>? = null
    private val sounds by lazy { CallSounds(applicationContext) }

    override fun onCreate(savedInstanceState: Bundle?) {
        waiting = if (savedInstanceState == null) callOf(intent) else null
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val rides = NotificationChannel("rides", "Rides and messages", NotificationManager.IMPORTANCE_HIGH)
            getSystemService(NotificationManager::class.java).createNotificationChannel(rides)
        }
        CallRing.channels(this)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "direktcab/call").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "pending" -> { result.success(waiting); waiting = null }
                    "permit" -> permit(result)
                    "tone" -> { sounds.play(call.arguments as String?); result.success(true) }
                    "away" -> { CallRing.show(this@MainActivity, call.argument<String>("id")!!, call.argument<String>("name")!!, null, null); result.success(true) }
                    "clear" -> { CallRing.clear(this@MainActivity, call.arguments as String); lockScreen(false); result.success(true) }
                    "talking" -> { talking(call.arguments as String?); result.success(true) }
                    "ear" -> { sounds.ear(call.arguments == true); result.success(true) }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val c = callOf(intent) ?: return
        channel?.invokeMethod("open", c) ?: run { waiting = c }
    }

    override fun onResume() { super.onResume(); visible = true }
    override fun onPause() { visible = false; super.onPause() }
    override fun onDestroy() { if (isFinishing) { sounds.play(null); sounds.ear(false); talking(null) }; super.onDestroy() }

    private fun callOf(i: Intent?): Map<String, Any>? {
        val id = i?.getStringExtra(CallRing.ID) ?: return null
        val answer = i.getBooleanExtra(CallRing.ANSWER, false)
        i.removeExtra(CallRing.ID)
        CallRing.clear(this, id)
        lockScreen(true)
        return mapOf("id" to id, "answer" to answer)
    }

    /** Only while a call is ringing or running may the app show above the lock screen. */
    private fun lockScreen(on: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(on); setTurnScreenOn(on)
        } else {
            @Suppress("DEPRECATION") val f = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (on) window.addFlags(f) else window.clearFlags(f)
        }
    }

    private fun talking(name: String?) {
        val i = Intent(this, CallService::class.java)
        if (name == null) { stopService(i); lockScreen(false); return }
        // Android refuses this when the app is not on the screen. The call itself goes on.
        try { if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i.putExtra("name", name)) else startService(i.putExtra("name", name)) } catch (_: Exception) { }
    }

    private fun permit(result: MethodChannel.Result) {
        val want = mutableListOf(Manifest.permission.RECORD_AUDIO)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) want.add(Manifest.permission.BLUETOOTH_CONNECT) // car kits and headsets
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || has(Manifest.permission.RECORD_AUDIO)) return result.success(true)
        asked?.success(false)
        asked = result
        requestPermissions(want.toTypedArray(), ASK)
    }

    private fun has(p: String) = Build.VERSION.SDK_INT < Build.VERSION_CODES.M || checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == ASK) { asked?.success(has(Manifest.permission.RECORD_AUDIO)); asked = null }
    }

    companion object {
        private const val ASK = 7301
        @Volatile var visible = false
    }
}
