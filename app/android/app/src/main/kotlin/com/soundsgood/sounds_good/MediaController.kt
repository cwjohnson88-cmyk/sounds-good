package com.soundsgood.sounds_good

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioAttributes
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.plugin.common.MethodChannel

/**
 * Lock-screen / notification media controls for "My Music". A thin mirror over the
 * real player (the C++ FFI engine, driven from Dart) — it does NOT play audio.
 *
 * This uses a real MediaSession + MediaStyle notification. On Android that is the
 * ONLY way to get the rich lock-screen control bar, and it's also what lets the
 * system route audio to the active media device (Bluetooth earbuds) and respond to
 * headset/BT transport buttons. The system "output switcher" chip is part of that
 * same widget and cannot be hidden — it defaults to the connected earbuds.
 */
object MediaController {
    const val CHANNEL_ID = "sg_playback"
    const val NOTIF_ID = 1001
    // Longest edge we ever decode cover art to. Lock screens and notifications
    // never show more than this, and it keeps one bitmap well under a megabyte.
    private const val ART_MAX_PX = 512

    var session: MediaSession? = null
    var actionChannel: MethodChannel? = null   // bridge back to Dart

    var title = "Sounds Great"
    var artist = ""
    var album = ""
    var durationMs = 0L
    var positionMs = 0L
    var playing = false
    var artPath: String? = null
    private var art: Bitmap? = null
    private var artLoadedPath: String? = null
    private val main = Handler(Looper.getMainLooper())

    // Held ONLY while audio is actually playing, so the CPU keeps feeding the
    // audio thread once the screen goes off. Reference counting is off so
    // acquire/release are idempotent; setPlaying(false) and teardown always
    // release it, so it can't leak and drain the battery.
    private var wakeLock: android.os.PowerManager.WakeLock? = null
    fun setWakeLock(ctx: Context, on: Boolean) {
        try {
            if (on) {
                if (wakeLock == null) {
                    val pm = ctx.applicationContext.getSystemService(Context.POWER_SERVICE)
                        as android.os.PowerManager
                    wakeLock = pm.newWakeLock(
                        android.os.PowerManager.PARTIAL_WAKE_LOCK, "SoundsGood:playback")
                    wakeLock?.setReferenceCounted(false)
                }
                if (wakeLock?.isHeld != true) wakeLock?.acquire(3 * 60 * 60 * 1000L) // 3h safety cap
            } else {
                if (wakeLock?.isHeld == true) wakeLock?.release()
            }
        } catch (t: Throwable) { /* wake lock is best-effort — never crash over it */ }
    }

    fun ensure(ctx: Context) {
        if (session != null) return
        val s = MediaSession(ctx.applicationContext, "SoundsGood")
        s.setCallback(object : MediaSession.Callback() {
            // Block bodies, not expression bodies: dispatch() returns Boolean now
            // and Callback declares these as Unit. The lock-screen controls route
            // through here, so an inferred return type would silently break them.
            override fun onPlay() { dispatch("play") }
            override fun onPause() { dispatch("pause") }
            override fun onSkipToNext() { dispatch("next") }
            override fun onSkipToPrevious() { dispatch("prev") }
            override fun onStop() { dispatch("stop") }
            override fun onSeekTo(pos: Long) {
                val ch = actionChannel ?: return
                main.post { ch.invokeMethod("seek", pos) }
            }
        })
        // Declare LOCAL media playback so the system routes us to the active media
        // device (Bluetooth/wired earbuds) rather than forcing the phone speaker.
        s.setPlaybackToLocal(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .build()
        )
        s.isActive = true
        session = s
        createChannel(ctx)
    }

    /**
     * Forward a transport press to Dart.
     *
     * Returns FALSE when there is no live Dart side to receive it — the Flutter
     * engine was torn down (app swiped out of Recents) while the native audio
     * singleton kept playing. Callers must treat that as "the UI is gone" and
     * tear down, because a notification whose buttons silently do nothing, and
     * which is setOngoing() so it cannot even be swiped away, leaves the user
     * with music they have no way to stop.
     */
    fun dispatch(action: String): Boolean {
        val ch = actionChannel ?: return false
        main.post { ch.invokeMethod("action", action) }
        return true
    }

    private fun createChannel(ctx: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = ctx.getSystemService(NotificationManager::class.java)
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(CHANNEL_ID, "Playback", NotificationManager.IMPORTANCE_LOW)
                ch.setShowBadge(false)
                ch.setSound(null, null)
                ch.enableVibration(false)
                nm.createNotificationChannel(ch)
            }
        }
    }

    // Lock-screen / notification art. Two things matter here:
    //  1. DOWNSCALE. decodeFile() with no options decodes at full resolution —
    //     a 3000x3000 cover is ~36 MB as ARGB_8888, which is an instant crash on
    //     a low-RAM phone at the moment the track changes. Nothing on a lock
    //     screen needs more than ~512 px.
    //  2. Catch Throwable, not Exception. OutOfMemoryError is an Error, so it
    //     went straight through the old `catch (e: Exception)` guard.
    private fun loadArt() {
        if (artPath == artLoadedPath) return
        artLoadedPath = artPath
        val path = artPath
        if (path == null) { art = null; return }
        art = try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            var sample = 1
            val longest = maxOf(bounds.outWidth, bounds.outHeight)
            while (longest / sample > ART_MAX_PX) sample *= 2
            BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
        } catch (t: Throwable) {
            null // includes OutOfMemoryError — never crash over cover art
        }
    }

    fun applyToSession() {
        val s = session ?: return
        loadArt()
        val mb = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, title)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, artist)
            .putString(MediaMetadata.METADATA_KEY_ALBUM, album)
            .putLong(MediaMetadata.METADATA_KEY_DURATION, durationMs)
        if (art != null) mb.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, art)
        s.setMetadata(mb.build())

        val actions = PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_SKIP_TO_NEXT or
            PlaybackState.ACTION_SKIP_TO_PREVIOUS or PlaybackState.ACTION_SEEK_TO or
            PlaybackState.ACTION_STOP
        val st = if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED
        val pb = PlaybackState.Builder()
            .setActions(actions)
            .setState(st, positionMs, if (playing) 1.0f else 0.0f)
            .build()
        s.setPlaybackState(pb)
    }

    @Suppress("DEPRECATION")
    fun buildNotification(ctx: Context): Notification {
        val s = session ?: run { ensure(ctx); session!! }
        loadArt()
        fun svcIntent(action: String): PendingIntent {
            val i = Intent(ctx, MediaService::class.java).setAction(action)
            val f = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            else PendingIntent.FLAG_UPDATE_CURRENT
            return PendingIntent.getService(ctx, action.hashCode(), i, f)
        }
        val launch = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
        val contentPI = PendingIntent.getActivity(
            ctx, 0, launch,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        )

        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            Notification.Builder(ctx, CHANNEL_ID) else Notification.Builder(ctx)
        b.setSmallIcon(R.drawable.ic_stat_lotus)
            .setContentTitle(title)
            .setContentText(artist)
            .setContentIntent(contentPI)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(playing)
            .setOnlyAlertOnce(true)
        if (art != null) b.setLargeIcon(art)
        b.addAction(Notification.Action.Builder(
            android.R.drawable.ic_media_previous, "Previous", svcIntent("PREV")).build())
        if (playing) {
            b.addAction(Notification.Action.Builder(
                android.R.drawable.ic_media_pause, "Pause", svcIntent("PAUSE")).build())
        } else {
            b.addAction(Notification.Action.Builder(
                android.R.drawable.ic_media_play, "Play", svcIntent("PLAY")).build())
        }
        b.addAction(Notification.Action.Builder(
            android.R.drawable.ic_media_next, "Next", svcIntent("NEXT")).build())
        val style = Notification.MediaStyle()
            .setMediaSession(s.sessionToken)
            .setShowActionsInCompactView(0, 1, 2)
        b.setStyle(style)
        return b.build()
    }
}

/** Foreground service that hosts the media notification (required for a reliable
 *  background-playback + lock-screen control on modern Android). */
class MediaService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    // Start as a TYPED media-playback foreground service. On Android 10+ the type
    // must be given explicitly (the 3-arg overload); the old 2-arg call left the
    // service without a declared type at runtime, so the platform did not grant
    // it media-playback foreground status and the process was trimmed as an
    // ordinary cached app — which is exactly what ApplicationExitInfo showed
    // (reason=13 TOO MANY CACHED PROCS, importance=400) after ~20-30 min of
    // background listening.
    private fun startFg() {
        val n = MediaController.buildNotification(this)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(MediaController.NOTIF_ID, n,
                android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(MediaController.NOTIF_ID, n)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        MediaController.ensure(this)
        val transport = intent?.action in setOf("PLAY", "PAUSE", "NEXT", "PREV", "STOP")
        if (transport) {
            val delivered = when (intent?.action) {
                "PLAY" -> MediaController.dispatch("play")
                "PAUSE" -> MediaController.dispatch("pause")
                "NEXT" -> MediaController.dispatch("next")
                "PREV" -> MediaController.dispatch("prev")
                else -> MediaController.dispatch("stop")
            }
            // Nobody received it: the Flutter engine is gone but this service and
            // the native audio singleton are still alive. Every button on this
            // notification is dead and the notification itself is ongoing, so the
            // user cannot stop the music from anywhere. Tear the whole thing down
            // instead of leaving them stranded.
            if (!delivered) { teardownOrphaned(); return START_NOT_STICKY }
        }
        if (intent?.action == "HIDE") {
            // We were started via startForegroundService(), so the 5-second
            // startForeground() obligation applies even when hiding — call it
            // once, then tear down, or the system throws
            // ForegroundServiceDidNotStartInTimeException.
            try { startFg() } catch (e: Exception) {}
            MediaController.setWakeLock(this, false)
            stopForegroundCompat(true)
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            startFg()
        } catch (t: Throwable) {
            // We were started via startForegroundService(), so the system gives
            // us ~5 s to call startForeground() or it kills us with
            // ForegroundServiceDidNotStartInTimeException. Swallowing the
            // failure and carrying on left that obligation unmet. Going away
            // discharges it — no notification is far better than an ANR.
            MediaController.setWakeLock(this, false)
            stopSelf()
            return START_NOT_STICKY
        }
        // Hold the CPU while playing, release it (and the FGS) when paused.
        MediaController.setWakeLock(this, MediaController.playing)
        if (!MediaController.playing) stopForegroundCompat(false)
        return START_NOT_STICKY
    }

    /**
     * The UI died while audio kept playing. There is no Dart left to pause the
     * native player, and nothing in this process can reach it from Kotlin, so
     * ending the process is the only way to actually silence it. Clear the
     * notification and the session first so nothing is left behind.
     */
    private fun teardownOrphaned() {
        // Discharge the startForegroundService() obligation before going away,
        // or the system kills us with ForegroundServiceDidNotStartInTimeException.
        try { startFg() } catch (t: Throwable) {}
        MediaController.playing = false
        MediaController.setWakeLock(this, false)
        stopForegroundCompat(true)
        stopSelf()
        android.os.Process.killProcess(android.os.Process.myPid())
    }

    @Suppress("DEPRECATION")
    private fun stopForegroundCompat(remove: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(if (remove) STOP_FOREGROUND_REMOVE else STOP_FOREGROUND_DETACH)
        } else {
            stopForeground(remove)
        }
    }
}
