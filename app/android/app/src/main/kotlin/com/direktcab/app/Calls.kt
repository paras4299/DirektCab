package com.direktcab.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.media.ToneGenerator
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/** The notification that rings when the app is closed or behind another app. */
object CallRing {
    const val ID = "direktcab.call"
    const val ANSWER = "direktcab.answer"
    private const val CHANNEL = "calls"
    const val TALKING = "talking"

    fun channels(c: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val sound = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
        val calls = NotificationChannel(CHANNEL, "Incoming calls", NotificationManager.IMPORTANCE_HIGH).apply {
            setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE), sound)
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 900, 700, 900, 700)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        val m = c.getSystemService(NotificationManager::class.java)
        m.createNotificationChannel(calls)
        m.createNotificationChannel(NotificationChannel(TALKING, "Call in progress", NotificationManager.IMPORTANCE_LOW))
    }

    private fun open(c: Context, id: String, answer: Boolean): PendingIntent {
        val i = Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP).putExtra(ID, id).putExtra(ANSWER, answer)
        return PendingIntent.getActivity(c, (id + answer).hashCode(), i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    /** With [url] and [secret], Decline also works when the app is not running. */
    fun show(c: Context, id: String, name: String, url: String?, secret: String?) {
        channels(c)
        val no = Intent(c, CallReceiver::class.java).setAction(CallReceiver.DECLINE).putExtra(ID, id).putExtra("url", url).putExtra("secret", secret)
        val decline = if (secret == null) open(c, id, false) else PendingIntent.getBroadcast(c, id.hashCode(), no, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val answer = open(c, id, true)
        @Suppress("DEPRECATION")
        val b = (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(c, CHANNEL) else Notification.Builder(c).setPriority(Notification.PRIORITY_MAX).setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)))
            .setSmallIcon(R.drawable.ic_stat_car).setContentTitle(name).setContentText("DirektCab call").setCategory(Notification.CATEGORY_CALL).setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true).setAutoCancel(false).setContentIntent(open(c, id, false)).setFullScreenIntent(open(c, id, false), true).setColor(0xFFFFB800.toInt())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) b.setTimeoutAfter(45_000)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            b.setStyle(Notification.CallStyle.forIncomingCall(Person.Builder().setName(name).setImportant(true).build(), decline, answer))
        } else {
            val icon = Icon.createWithResource(c, R.drawable.ic_stat_car)
            b.addAction(Notification.Action.Builder(icon, "Decline", decline).build()).addAction(Notification.Action.Builder(icon, "Answer", answer).build())
        }
        val n = b.build().apply { flags = flags or Notification.FLAG_INSISTENT }
        try { c.getSystemService(NotificationManager::class.java).notify(id, 1, n) } catch (_: SecurityException) { }
    }

    fun clear(c: Context, id: String) = c.getSystemService(NotificationManager::class.java).cancel(id, 1)
}

/** Gets the call message from Firebase before the app is running, and the Decline button. */
class CallReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action == DECLINE) {
            val id = i.getStringExtra(CallRing.ID) ?: return
            CallRing.clear(c, id)
            val url = i.getStringExtra("url") ?: return
            val secret = i.getStringExtra("secret") ?: return
            val wait = goAsync()
            thread {
                try {
                    val h = URL("$url/api/call.decline").openConnection() as HttpURLConnection
                    h.requestMethod = "POST"; h.doOutput = true; h.connectTimeout = 7000; h.readTimeout = 7000
                    h.setRequestProperty("Content-Type", "application/json")
                    h.outputStream.use { it.write("{\"id\":\"$id\",\"secret\":\"$secret\"}".toByteArray()) }
                    h.responseCode; h.disconnect()
                } catch (_: Exception) { } finally { wait.finish() }
            }
            return
        }
        val id = i.getStringExtra("id") ?: return
        when (i.getStringExtra("call")) {
            "ring" -> if (!MainActivity.visible) CallRing.show(c, id, i.getStringExtra("name") ?: "DirektCab", i.getStringExtra("url"), i.getStringExtra("secret"))
            "end" -> CallRing.clear(c, id)
        }
    }

    companion object { const val DECLINE = "com.direktcab.app.DECLINE" }
}

/** Android lets an app use the microphone in the background only with a visible notification. */
class CallService : Service() {
    override fun onBind(i: Intent?): IBinder? = null
    override fun onStartCommand(i: Intent?, flags: Int, startId: Int): Int {
        CallRing.channels(this)
        val back = PendingIntent.getActivity(this, 2, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE)
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(this, CallRing.TALKING) else Notification.Builder(this)
        val n = b.setSmallIcon(R.drawable.ic_stat_car).setContentTitle("On a call with ${i?.getStringExtra("name") ?: "DirektCab"}").setContentText("Tap to return").setOngoing(true).setUsesChronometer(true).setContentIntent(back).setCategory(Notification.CATEGORY_CALL).build()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) startForeground(3, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE) else startForeground(3, n)
        } catch (_: Exception) { stopSelf() }
        return START_NOT_STICKY
    }
    override fun onTaskRemoved(i: Intent?) = stopSelf()
}

/** Ringing on the screen, the tone in the ear, and turning the screen off at the ear. */
class CallSounds(private val c: Context) {
    private var ring: Ringtone? = null
    private var tone: ToneGenerator? = null
    private var ear: PowerManager.WakeLock? = null
    @Suppress("DEPRECATION") private val shaker get() = c.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator

    fun play(kind: String?) {
        ring?.stop(); ring = null
        tone?.release(); tone = null
        shaker.cancel()
        when (kind) {
            "ring" -> {
                ring = RingtoneManager.getRingtone(c, RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE))?.apply {
                    audioAttributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE).build()
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) isLooping = true
                    play()
                }
                val mode = (c.getSystemService(Context.AUDIO_SERVICE) as AudioManager).ringerMode
                if (mode != AudioManager.RINGER_MODE_SILENT) {
                    val p = longArrayOf(0, 900, 700)
                    @Suppress("DEPRECATION")
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) shaker.vibrate(VibrationEffect.createWaveform(p, 0)) else shaker.vibrate(p, 0)
                }
            }
            "back", "busy" -> try {
                tone = ToneGenerator(AudioManager.STREAM_VOICE_CALL, 70).apply { startTone(if (kind == "back") ToneGenerator.TONE_SUP_RINGTONE else ToneGenerator.TONE_SUP_BUSY) }
            } catch (_: RuntimeException) { }
        }
    }

    fun ear(on: Boolean) {
        if (!on) { ear?.let { if (it.isHeld) it.release() }; ear = null; return }
        val p = c.getSystemService(Context.POWER_SERVICE) as PowerManager
        if (ear != null || !p.isWakeLockLevelSupported(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK)) return
        ear = p.newWakeLock(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK, "direktcab:ear").apply { acquire(3 * 3600 * 1000L) }
    }
}
