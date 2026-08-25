package com.soundsgood.sounds_good

import android.content.ContentUris
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.app.Activity
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Native bridge for "My Music" auto-scan. Reads the device's own audio library
 * (internal + SD card) through MediaStore — the same index every music player on
 * Android uses — and, on demand, copies a chosen track into the app cache so the
 * native miniaudio engine (which decodes from a plain file path) can play it.
 *
 * Read-only and fully on-device: nothing is uploaded; we only read the user's
 * audio after they grant the audio permission from the Flutter side.
 */
class MainActivity : FlutterActivity() {
    private val channel = "sounds_good/media"
    private val audioChannel = "sounds_good/audio"

    private var focusChannel: MethodChannel? = null
    private var audioManager: AudioManager? = null
    private var focusRequest: AudioFocusRequest? = null

    // Storage Access Framework "save to…" dialog (let the user choose where the
    // exported MP3 goes — internal storage, SD card, Downloads, Drive, etc.).
    private var pendingSaf: MethodChannel.Result? = null
    private val safCreateRequest = 4011

    // When focus is lost (e.g. an incoming call), tell Flutter to stop playback.
    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK ->
                runOnUiThread { focusChannel?.invokeMethod("focusLoss", null) }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Hardware volume buttons control MEDIA volume whenever the app is up
        // (and the OS routes them to our media stream when the screen is off).
        volumeControlStream = AudioManager.STREAM_MUSIC
    }

    // The three worker pools below are owned by THIS activity, and on Android the
    // Flutter activity is routinely torn down and recreated while the process
    // (and the audio singleton) live on. Their core threads never time out, so
    // without this every recreation stranded five idle threads AND pinned the
    // dead activity alive through the pool that referenced it.
    //
    // shutdown(), not shutdownNow(): queued work is allowed to finish rather
    // than being interrupted mid file-copy, which would leave a method-channel
    // result hanging forever on the Dart side.
    override fun onDestroy() {
        io.shutdown()
        ioPlay.shutdown()
        ioArt.shutdown()

        // Drop the bridge back to Dart. It points at THIS engine's messenger, and
        // holding a dangling reference makes MediaController.dispatch() look like
        // it succeeded when in fact nothing receives the press.
        MediaController.actionChannel = null

        // isFinishing distinguishes the two cases that both land here:
        //  - RECREATION (isFinishing false): the documented case the audio
        //    singleton exists for. Leave everything running; configureFlutterEngine
        //    will hand MediaController a fresh channel.
        //  - DISMISSAL (isFinishing true): the user swiped the app away. The engine
        //    is gone for good, so nothing — not the app, not the notification's own
        //    buttons — can reach the native player any more. Leaving it playing
        //    strands the user with music they cannot stop and an ongoing
        //    notification they cannot even swipe away, so stop cleanly instead.
        val dismissed = isFinishing
        super.onDestroy()
        if (dismissed) shutdownEverything()
    }

    /**
     * Full stop after the user dismissed the app.
     *
     * Done here rather than by messaging MediaService, for two reasons: the
     * service's HIDE action only removes the NOTIFICATION and would leave the
     * music playing invisibly, which is worse than the bug; and Android 12+
     * forbids starting a foreground service from the background, which is
     * exactly the state we are in while finishing.
     *
     * Ending the process is what actually silences the player: it lives in the
     * native library behind Dart's FFI, so with the engine gone there is no way
     * to reach it from Kotlin.
     */
    private fun shutdownEverything() {
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(MediaController.NOTIF_ID)
        } catch (t: Throwable) { /* going away regardless */ }
        try { stopService(Intent(this, MediaService::class.java)) } catch (t: Throwable) {}
        MediaController.playing = false
        android.os.Process.killProcess(android.os.Process.myPid())
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        focusChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, audioChannel)
        focusChannel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "requestFocus" -> { requestAudioFocus(); result.success(null) }
                "abandonFocus" -> { abandonAudioFocus(); result.success(null) }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channel).setMethodCallHandler { call, result ->
            // All of these do file I/O — run them OFF the main thread so they never
            // block the UI (which was causing slow loads + a mid-song stutter), then
            // reply on the main thread.
            when (call.method) {
                "queryAudio" -> io.execute {
                    try { val r = queryAudio(); runOnUiThread { result.success(r) } }
                    catch (e: Exception) { runOnUiThread { result.error("query_failed", e.message, null) } }
                }
                "cacheUri" -> {
                    val uri = call.argument<String>("uri")
                    val id = call.argument<String>("id")
                    val name = call.argument<String>("name") ?: "track"
                    // The track the user just TAPPED runs on a dedicated executor so its
                    // copy is never stuck behind background prefetch/art copies (which
                    // was the intermittent "few seconds" album-switch delay).
                    val priority = call.argument<Boolean>("priority") ?: false
                    if (uri == null || id == null) {
                        result.error("bad_args", "uri and id required", null)
                    } else (if (priority) ioPlay else io).execute {
                        try { val r = cacheUri(uri, id, name); runOnUiThread { result.success(r) } }
                        catch (e: Exception) { runOnUiThread { result.error("cache_failed", e.message, null) } }
                    }
                }
                "albumArt" -> ioArt.execute {
                    val r = try { albumArt(call.argument<String>("albumId"), call.argument<String>("uri")) } catch (e: Exception) { null }
                    runOnUiThread { result.success(r) }
                }
                else -> result.notImplemented()
            }
        }

        // ---- Lock-screen / notification media controls ----
        val mediaSessionChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sounds_good/media_session")
        MediaController.actionChannel = mediaSessionChannel // native button presses -> Dart
        mediaSessionChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    MediaController.title = call.argument<String>("title") ?: "Sounds Great"
                    MediaController.artist = call.argument<String>("artist") ?: ""
                    MediaController.album = call.argument<String>("album") ?: ""
                    MediaController.durationMs = (call.argument<Number>("durationMs"))?.toLong() ?: 0L
                    MediaController.positionMs = (call.argument<Number>("positionMs"))?.toLong() ?: 0L
                    MediaController.playing = call.argument<Boolean>("playing") ?: false
                    MediaController.artPath = call.argument<String>("artPath")
                    MediaController.ensure(this)
                    MediaController.applyToSession()
                    startMediaService("UPDATE")
                    result.success(null)
                }
                "hide" -> { startMediaService("HIDE"); result.success(null) }
                else -> result.notImplemented()
            }
        }

        // ---- Storage Access Framework: let the user pick where to save the MP3 ----
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sounds_good/saf").setMethodCallHandler { call, result ->
            when (call.method) {
                "pickSaveUri" -> {
                    if (pendingSaf != null) { result.error("busy", "a save is already in progress", null); return@setMethodCallHandler }
                    val name = call.argument<String>("name") ?: "mix.mp3"
                    pendingSaf = result
                    try {
                        val i = Intent(Intent.ACTION_CREATE_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE)
                            .setType("audio/mpeg")
                            .putExtra(Intent.EXTRA_TITLE, name)
                        startActivityForResult(i, safCreateRequest)
                    } catch (e: Exception) {
                        pendingSaf = null
                        result.error("no_saf", e.message, null)
                    }
                }
                "writeUri" -> {
                    val src = call.argument<String>("src")
                    val uri = call.argument<String>("uri")
                    if (src == null || uri == null) { result.error("bad_args", "src and uri required", null) }
                    else io.execute {
                        var disp: String? = null
                        val ok = try {
                            val stream = contentResolver.openOutputStream(Uri.parse(uri))
                                ?: throw IllegalStateException("no output stream for uri")
                            stream.use { out ->
                                File(src).inputStream().use { it.copyTo(out) }
                            }
                            disp = safDisplayName(Uri.parse(uri))
                            true
                        } catch (e: Exception) { false }
                        runOnUiThread { result.success(if (ok) (disp ?: "") else null) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == safCreateRequest) {
            val r = pendingSaf
            pendingSaf = null
            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            r?.success(uri?.toString())
        }
    }

    /** The user-facing file name for a SAF document URI (for the "Saved" message). */
    private fun safDisplayName(uri: Uri): String? {
        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) c.getString(0) else null
            }
        } catch (e: Exception) { null }
    }

    private fun startMediaService(action: String) {
        val i = Intent(this, MediaService::class.java).setAction(action)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
        } catch (e: Exception) { /* don't crash if the OS refuses (e.g. background limits) */ }
    }

    // AUDIO-SAFE thread factory: every background worker runs at
    // THREAD_PRIORITY_BACKGROUND so file copies + art extraction can NEVER
    // compete with the real-time audio callback for CPU (that contention =
    // underruns = audible skips, especially on budget phones). The C++ decode
    // workers already do this (nice +5/+10); these Kotlin pools must too.
    private fun bgFactory(name: String) = java.util.concurrent.ThreadFactory { r ->
        Thread({
            android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_BACKGROUND)
            r.run()
        }, name)
    }
    // Background worker for MediaStore queries + file copies (keeps the UI thread free).
    private val io = java.util.concurrent.Executors.newFixedThreadPool(2, bgFactory("sg-io"))
    // Dedicated single worker for the actively-tapped track's copy so it isn't
    // queued behind background prefetch/album-art work on the shared pool.
    // (Also background priority: it's I/O-bound, so this costs no tap latency.)
    private val ioPlay = java.util.concurrent.Executors.newSingleThreadExecutor(bgFactory("sg-io-play"))
    // Dedicated workers for album-art extraction: thumbnails used to share `io`
    // with multi-MB audio cache copies, so a long list's art crawled in behind
    // prefetch work. Art requests are small/bursty — give them their own lane.
    private val ioArt = java.util.concurrent.Executors.newFixedThreadPool(2, bgFactory("sg-io-art"))

    // Folder-name segments that are containers, not the artist folder. The artist
    // folder is the first segment AFTER the last of these (e.g. Music/Band/Album -> Band).
    private val mediaRoots = setOf(
        "music", "audio", "media", "songs", "sounds", "mp3", "itunes", "my music",
        "download", "downloads", "sdcard", "storage", "emulated"
    )

    /** Top folder under the music root from a MediaStore RELATIVE_PATH, e.g.
     *  "Music/Bob Marley/Legend/" -> "Bob Marley". null if files sit directly in a
     *  root with no artist subfolder (let tags decide then). */
    private fun topFolder(relPath: String?): String? {
        if (relPath.isNullOrBlank()) return null
        val segs = relPath.split('/').map { it.trim() }.filter { it.isNotEmpty() }
        if (segs.isEmpty()) return null
        var lastRoot = -1
        for (i in segs.indices) if (segs[i].lowercase() in mediaRoots) lastRoot = i
        return when {
            lastRoot >= 0 -> if (lastRoot + 1 < segs.size) segs[lastRoot + 1] else null
            else -> segs.first()
        }
    }

    /** All music tracks across every external volume, with tags. */
    private fun queryAudio(): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val genreById = genreMap()

        val baseProjection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.TRACK,
            MediaStore.Audio.Media.DISPLAY_NAME,
            MediaStore.Audio.Media.ALBUM_ID
        )
        // ALBUM_ARTIST groups compilations under one entry instead of scattering
        // each track's artist. BUCKET_DISPLAY_NAME = the folder the file lives in
        // (the user organizes by folder, so it's the truth for compilations).
        // Some providers lack these columns, so the query falls back without them.
        val albumArtistKey = "album_artist"
        val bucketKey = MediaStore.Audio.Media.BUCKET_DISPLAY_NAME
        val relPathKey = MediaStore.Audio.Media.RELATIVE_PATH
        val projection = baseProjection + albumArtistKey + bucketKey + relPathKey
        val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0"

        // Query every external volume so SD-card audio is included, not just primary.
        val volumes: Collection<String> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.getExternalVolumeNames(this)
        } else {
            listOf("external")
        }

        for (vol in volumes) {
            val collection = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                MediaStore.Audio.Media.getContentUri(vol)
            } else {
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
            }
            // Try with album_artist; if the provider rejects it, fall back to base.
            val cursor = try {
                contentResolver.query(collection, projection, selection, null, null)
            } catch (e: Exception) {
                contentResolver.query(collection, baseProjection, selection, null, null)
            }
            cursor?.use { c ->
                val idCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                val titleCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
                val artistCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
                val albumCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
                val durCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
                val trackCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.TRACK)
                val nameCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DISPLAY_NAME)
                val albumIdCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM_ID)
                val albumArtistCol = c.getColumnIndex(albumArtistKey) // -1 if absent
                val bucketCol = c.getColumnIndex(bucketKey)           // -1 if absent
                val relCol = c.getColumnIndex(relPathKey)             // -1 if absent
                while (c.moveToNext()) {
                    val id = c.getLong(idCol)
                    val uri = ContentUris.withAppendedId(collection, id).toString()
                    val artist = c.getString(artistCol)
                    val album = c.getString(albumCol)
                    val albumArtist = if (albumArtistCol >= 0) c.getString(albumArtistCol) else null
                    val bucket = if (bucketCol >= 0) c.getString(bucketCol) else null
                    val rel = if (relCol >= 0) c.getString(relCol) else null
                    // The TOP folder under the music root (e.g. Music/<Band>/<Album> -> <Band>)
                    // is how the user organizes music, so it's the Artists grouping key.
                    val folder = topFolder(rel) ?: bucket
                    var track = c.getInt(trackCol)
                    if (track > 1000) track %= 1000 // MediaStore encodes disc# as 1xxx
                    out.add(
                        mapOf(
                            "id" to id.toString(),
                            "uri" to uri,
                            "title" to c.getString(titleCol),
                            "artist" to if (artist == "<unknown>") null else artist,
                            "album" to album,
                            "albumArtist" to if (albumArtist == "<unknown>") null else albumArtist,
                            "folder" to folder,
                            "genre" to genreById[id],
                            "duration" to c.getLong(durCol),
                            "track" to if (track > 0) track else null,
                            "name" to c.getString(nameCol),
                            "albumId" to c.getLong(albumIdCol).toString()
                        )
                    )
                }
            }
        }
        return out
    }

    /** Map of audio _id -> genre name (one extra pass; MediaStore has no join). */
    private fun genreMap(): Map<Long, String> {
        val map = HashMap<Long, String>()
        try {
            val genresUri = MediaStore.Audio.Genres.EXTERNAL_CONTENT_URI
            contentResolver.query(
                genresUri,
                arrayOf(MediaStore.Audio.Genres._ID, MediaStore.Audio.Genres.NAME),
                null, null, null
            )?.use { gc ->
                val gIdCol = gc.getColumnIndexOrThrow(MediaStore.Audio.Genres._ID)
                val gNameCol = gc.getColumnIndexOrThrow(MediaStore.Audio.Genres.NAME)
                while (gc.moveToNext()) {
                    val gId = gc.getLong(gIdCol)
                    val gName = gc.getString(gNameCol) ?: continue
                    if (gName.isBlank()) continue
                    val membersUri = MediaStore.Audio.Genres.Members.getContentUri("external", gId)
                    contentResolver.query(
                        membersUri,
                        arrayOf(MediaStore.Audio.Genres.Members.AUDIO_ID),
                        null, null, null
                    )?.use { mc ->
                        val aCol = mc.getColumnIndexOrThrow(MediaStore.Audio.Genres.Members.AUDIO_ID)
                        while (mc.moveToNext()) map[mc.getLong(aCol)] = gName
                    }
                }
            }
        } catch (_: Exception) { /* genres are optional */ }
        return map
    }

    /** Copy a content:// audio file into the app cache; return its file path. */
    private fun cacheUri(uri: String, id: String, name: String): String? {
        val ext = name.substringAfterLast('.', "")
        val dir = File(cacheDir, "sg_music").apply { mkdirs() }
        val safeExt = if (ext.isNotEmpty() && ext.length <= 5) ".$ext" else ".audio"
        val out = File(dir, "t_$id$safeExt")
        if (out.exists() && out.length() > 0) return out.absolutePath
        contentResolver.openInputStream(Uri.parse(uri))?.use { input ->
            out.outputStream().use { output -> input.copyTo(output) }
        } ?: return null
        return out.absolutePath
    }

    /**
     * Cover art for a track, cached as a JPEG by album. Tries the album's art
     * first (shared by every track on the album), then the track's own embedded
     * picture. Returns the file path, or null if the track has no art.
     */
    private fun albumArt(albumId: String?, uri: String?): String? {
        val dir = File(cacheDir, "sg_art").apply { mkdirs() }
        val key = albumId ?: uri?.hashCode()?.toString() ?: return null
        val out = File(dir, "art_$key.jpg")
        val miss = File(dir, "art_$key.none") // remember "no art" so we don't retry
        if (out.exists() && out.length() > 0) return out.absolutePath
        if (miss.exists()) return null

        // 1) Album art (one image for the whole album).
        if (albumId != null) {
            try {
                val artUri = ContentUris.withAppendedId(
                    Uri.parse("content://media/external/audio/albumart"), albumId.toLong())
                contentResolver.openInputStream(artUri)?.use { input ->
                    out.outputStream().use { input.copyTo(it) }
                }
                if (out.exists() && out.length() > 0) return out.absolutePath
            } catch (_: Exception) { /* fall through */ }
        }
        // 2) Picture embedded in the audio file itself.
        if (uri != null) {
            val mmr = MediaMetadataRetriever()
            try {
                mmr.setDataSource(this, Uri.parse(uri))
                val pic = mmr.embeddedPicture
                if (pic != null && pic.isNotEmpty()) {
                    out.outputStream().use { it.write(pic) }
                    return out.absolutePath
                }
            } catch (_: Exception) {
            } finally {
                try { mmr.release() } catch (_: Exception) {}
            }
        }
        try { miss.createNewFile() } catch (_: Exception) {}
        return null
    }

    @Suppress("DEPRECATION")
    private fun requestAudioFocus() {
        val am = audioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .build()
            val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(attrs)
                .setOnAudioFocusChangeListener(focusListener)
                .build()
            focusRequest = req
            am.requestAudioFocus(req)
        } else {
            am.requestAudioFocus(focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        }
    }

    @Suppress("DEPRECATION")
    private fun abandonAudioFocus() {
        val am = audioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { am.abandonAudioFocusRequest(it) }
            focusRequest = null
        } else {
            am.abandonAudioFocus(focusListener)
        }
    }
}
