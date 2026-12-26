package dev.musicrumble

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.drawable.Icon
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.MediaPlayer
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.Uri
import android.os.Binder
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.widget.Toast
import java.io.File
import java.util.Collections
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.Future
import kotlin.random.Random

/** Queue positions identify entries, so even two copies of one track can be removed independently. */
internal class TrackQueue(private val random: Random = Random.Default) {
    private val entries = mutableListOf<Song>()
    val songs: List<Song> = Collections.unmodifiableList(entries)
    var index = -1
        private set
    private val upcoming = mutableListOf<Int>()
    private val history = mutableListOf<Int>()
    var shuffle = false
        set(value) {
            if (value != field) {
                field = value
                resetOrder()
            }
        }
    var repeatMode = 0
        set(value) { field = value.coerceIn(0, 2) }

    fun replace(songs: List<Song>, start: Int) {
        val copy = songs.toList()
        entries.clear()
        entries.addAll(copy)
        index = if (entries.isEmpty()) -1 else start.coerceIn(entries.indices)
        resetOrder()
    }

    private fun resetOrder() {
        history.clear()
        upcoming.clear()
        if (shuffle) {
            entries.indices.filterTo(upcoming) { it != index }
            upcoming.shuffle(random)
        }
    }

    fun enqueue(song: Song, next: Boolean) {
        if (entries.isEmpty()) return replace(listOf(song), 0)
        val at = if (next) index + 1 else entries.size
        entries.add(at, song)
        if (shuffle) {
            for (list in listOf(upcoming, history)) {
                for (i in list.indices) if (list[i] >= at) list[i]++
            }
            upcoming.add(if (next) 0 else upcoming.size, at)
        }
    }

    fun remove(at: Int) {
        if (at !in entries.indices) return
        entries.removeAt(at)
        for (list in listOf(upcoming, history)) {
            list.removeAll { it == at }
            for (i in list.indices) if (list[i] > at) list[i]--
        }
        if (index > at) index--
        else if (index == at) {
            index = if (shuffle && upcoming.isNotEmpty()) upcoming.removeAt(0)
                    else minOf(at, entries.lastIndex)
            history.removeAll { it == index }
        }
    }

    fun jump(at: Int) {
        if (at !in entries.indices || at == index) return
        if (shuffle) {
            if (history.size >= entries.size) history.removeAt(0)
            history.add(index)
            upcoming.remove(at)
        }
        index = at
    }

    // Repeat one only applies to automatic completion. Explicit Next can always move forward.
    fun next(automatic: Boolean): Boolean {
        if (index < 0) return false
        if (automatic && repeatMode == 2) return true
        if (shuffle) {
            if (upcoming.isEmpty()) {
                if (automatic && repeatMode == 0) return false
                resetOrder()
            }
            if (upcoming.isNotEmpty()) jump(upcoming.first())
        } else if (index < entries.lastIndex) index++
        else if (automatic && repeatMode == 0) return false
        else index = 0
        return true
    }

    fun previous() {
        if (shuffle) {
            if (history.isNotEmpty()) {
                upcoming.add(0, index)
                index = history.removeAt(history.lastIndex)
                upcoming.remove(index)
            }
        } else if (index > 0) index--
        else if (index == 0 && repeatMode == 1) index = entries.lastIndex
    }
}

/** Local binder and all state transitions run on the main looper. No player is opened by binding. */
class Playback : Service() {
    inner class Local : Binder() { val service: Playback get() = this@Playback }
    private val binder = Local()
    override fun onBind(intent: Intent) = binder

    private val tracks = TrackQueue()
    val queue: List<Song> get() = tracks.songs
    val index: Int get() = tracks.index
    val current: Song? get() = queue.getOrNull(index)
    var changed: (() -> Unit)? = null
    var shuffle: Boolean
        get() = tracks.shuffle
        set(value) {
            if (value != tracks.shuffle) {
                tracks.shuffle = value
                changed?.invoke()
            }
        }
    var repeatMode: Int
        get() = tracks.repeatMode
        set(value) {
            if (value.coerceIn(0, 2) != tracks.repeatMode) {
                tracks.repeatMode = value
                changed?.invoke()
            }
        }
    var playing = false // Includes preparing with an outstanding Play request.
        private set
    private var savedMs = 0L
    private var lengthMs = 0L
    val duration: Long get() = if (lengthMs > 0) lengthMs else (current?.duration ?: 0L).coerceAtLeast(0)
    val position: Long get() = if (ready) {
        try { player?.currentPosition?.toLong()?.coerceAtLeast(0) ?: savedMs }
        catch (_: IllegalStateException) { savedMs }
    } else savedMs

    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var load: Future<*>? = null
    private var cancel: CancellationSignal? = null
    private var generation = 0L
    private var player: MediaPlayer? = null
    private var artwork: Bitmap? = null
    private var ready = false
    private var started = false
    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build()
    private lateinit var audio: AudioManager
    private lateinit var notifications: NotificationManager
    private var focus: AudioFocusRequest? = null
    private var resumeOnGain = false
    private var session: MediaSession? = null
    private var token = ""
    private val idle = Runnable { if (!playing) silenceForGame() }
    private val timeout = Runnable { if (!ready) failed() }
    private val unplug = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY && (playing || resumeOnGain)) pause()
        }
    }

    override fun onCreate() {
        super.onCreate()
        audio = getSystemService(AudioManager::class.java)!!
        notifications = getSystemService(NotificationManager::class.java)!!
        notifications.createNotificationChannel(NotificationChannel(
            CHANNEL, "Music playback", NotificationManager.IMPORTANCE_LOW
        ).apply { setSound(null, null); enableVibration(false) })
        val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(unplug, filter, RECEIVER_NOT_EXPORTED)
        else registerReceiver(unplug, filter)
    }

    fun play(songs: List<Song>, index: Int) {
        if (songs.isEmpty()) return
        tracks.replace(songs, index)
        switchTrack(true)
    }

    fun enqueue(song: Song, next: Boolean) {
        tracks.enqueue(song, next)
        changed?.invoke()
    }

    fun jump(index: Int) {
        if (index !in queue.indices) return
        tracks.jump(index)
        switchTrack(true)
    }

    fun remove(index: Int) {
        if (index !in queue.indices) return
        val wasCurrent = index == this.index
        tracks.remove(index)
        if (current == null) stopPlayback()
        else if (wasCurrent) switchTrack(playing)
        else changed?.invoke()
    }

    fun toggle() = if (playing) pause() else resume()
    fun previous() {
        if (current == null) return
        if (position >= 3_000) seek(0)
        else {
            tracks.previous()
            switchTrack(true)
        }
    }

    fun next() { if (tracks.next(false)) switchTrack(true) }

    fun seek(ms: Long) {
        if (current == null) return
        savedMs = ms.coerceIn(0L, if (duration > 0) duration else Int.MAX_VALUE.toLong())
        if (ready) {
            try { player?.seekTo(savedMs, MediaPlayer.SEEK_CLOSEST) }
            catch (_: IllegalStateException) { failed(); return }
        }
        publish()
    }

    private fun switchTrack(autoplay: Boolean) {
        releaseTrack()
        savedMs = 0
        lengthMs = 0
        if (autoplay) resume() else pause()
    }

    private fun resume() {
        val song = current ?: return
        if (resumeOnGain) abandon()
        playing = true
        main.removeCallbacks(idle)
        // Android 15+ requires a foreground service (or foreground app) before asking for focus.
        if (session == null) {
            try {
                startSession()
                startForegroundService(command(KEEP))
                postControls(first = true)
            } catch (_: RuntimeException) {
                failed("Open Music Rumble to start playback again.")
                return
            }
        }
        if (ready) startReady()
        else {
            if (player == null && load == null) open(song)
            publish()
        }
    }

    // Catalog writes covers no larger than 512px into this private cache.
    // Missing art must never block playing the file or trigger a second media lookup.
    private fun thumbnail(song: Song): Bitmap? {
        if (!song.art.matches(Regex("[0-9a-f]{64}[.]jpg"))) return null
        val file = File(cacheDir, "library-covers/" + song.art)
        return try {
            if (file.length() !in 1..1_048_576L) return null
            BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = 2 })
        } catch (_: RuntimeException) { null }
    }

    private fun open(song: Song) {
        val ticket = generation
        val signal = CancellationSignal()
        cancel = signal
        main.postDelayed(timeout, 20_000)
        load = worker.submit {
            var pending: MediaPlayer? = null
            try {
                val uri = Uri.parse(song.uri)
                require(uri.scheme == ContentResolver.SCHEME_CONTENT)
                contentResolver.openAssetFileDescriptor(uri, "r", signal)?.use { fd ->
                    signal.throwIfCanceled()
                    val mp = MediaPlayer()
                    pending = mp
                    mp.setAudioAttributes(attributes)
                    if (fd.declaredLength >= 0) mp.setDataSource(fd.fileDescriptor, fd.startOffset, fd.declaredLength)
                    else mp.setDataSource(fd.fileDescriptor)
                    signal.throwIfCanceled()
                    val cover = thumbnail(song)
                    main.post {
                        if (ticket != generation) mp.release()
                        else {
                            load = null
                            cancel = null
                            artwork = cover
                            prepare(mp)
                        }
                    }
                    pending = null
                } ?: throw IllegalArgumentException()
            } catch (_: Exception) {
                pending?.release()
                main.post { if (ticket == generation) failed() }
            }
        }
    }

    private fun prepare(mp: MediaPlayer) {
        player = mp
        try {
            mp.setWakeMode(applicationContext, PowerManager.PARTIAL_WAKE_LOCK)
            mp.setOnErrorListener { source, _, _ ->
                if (player === source) failed()
                true
            }
            mp.setOnPreparedListener { source ->
                if (player !== source) return@setOnPreparedListener
                main.removeCallbacks(timeout)
                try {
                    lengthMs = source.duration.toLong()
                    ready = true
                    if (savedMs > 0) source.seekTo(savedMs.coerceAtMost(duration), MediaPlayer.SEEK_CLOSEST)
                    if (playing) startReady() else publish()
                } catch (_: IllegalStateException) { failed() }
            }
            mp.setOnSeekCompleteListener { source -> if (player === source) publish() }
            mp.setOnCompletionListener { source ->
                if (player !== source || !playing) return@setOnCompletionListener
                if (tracks.next(true)) switchTrack(true)
                else {
                    releaseTrack()
                    savedMs = 0
                    pause()
                }
            }
            mp.prepareAsync()
        } catch (_: RuntimeException) { failed() }
    }

    private fun startReady() {
        try {
            if (!gain()) {
                pause()
                Toast.makeText(this, "Audio is busy. Tap play to try again.", Toast.LENGTH_SHORT).show()
                return
            }
            player!!.start()
            started = true
        } catch (_: RuntimeException) { failed(); return }
        publish()
    }

    private fun gain(): Boolean {
        if (focus != null) return true
        lateinit var request: AudioFocusRequest
        val listener = AudioManager.OnAudioFocusChangeListener { change ->
            if (focus === request) when (change) {
                AudioManager.AUDIOFOCUS_GAIN -> if (resumeOnGain) {
                    resumeOnGain = false
                    resume()
                }
                AudioManager.AUDIOFOCUS_LOSS -> pause()
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT,
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> if (playing) pause(transient = true)
            }
        }
        request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(attributes).setWillPauseWhenDucked(true)
            .setOnAudioFocusChangeListener(listener, main).build()
        if (audio.requestAudioFocus(request) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) return false
        focus = request
        return true
    }

    private fun abandon() {
        resumeOnGain = false
        val old = focus ?: return
        focus = null
        audio.abandonAudioFocusRequest(old)
    }

    private fun pause(transient: Boolean = false) {
        playing = false
        if (started) {
            // isPlaying() can lag behind start(). Always pause an issued start, including a fast unplug.
            started = false
            try { player?.pause() }
            catch (_: IllegalStateException) { failed(); return }
        }
        if (transient) resumeOnGain = true else abandon()
        main.removeCallbacks(idle)
        if (session != null) main.postDelayed(idle, 120_000)
        publish()
    }

    private fun releaseTrack() {
        generation++
        main.removeCallbacks(timeout)
        cancel?.cancel()
        cancel = null
        load?.cancel(true)
        load = null
        ready = false
        started = false
        artwork = null
        val old = player
        player = null
        old?.release()
    }

    /** Invalidate pending opens, focus gains, stale media actions and session callbacks before the quiz. */
    fun silenceForGame() {
        savedMs = position
        shutdown()
        changed?.invoke()
    }

    fun stopPlayback() {
        shutdown()
        tracks.replace(emptyList(), 0)
        savedMs = 0
        lengthMs = 0
        changed?.invoke()
    }

    private fun shutdown() {
        playing = false
        main.removeCallbacks(idle)
        releaseTrack()
        abandon()
        token = ""
        val old = session
        session = null
        old?.isActive = false
        old?.release()
        stopForeground(STOP_FOREGROUND_REMOVE)
        notifications.cancel(ID)
        stopSelf()
    }

    private fun failed(message: String = "Couldn’t play this track. Check the local file and its access.") {
        silenceForGame()
        Toast.makeText(this, message, Toast.LENGTH_SHORT).show()
    }

    override fun onDestroy() {
        changed = null
        shutdown()
        worker.shutdownNow()
        unregisterReceiver(unplug)
        super.onDestroy()
    }

    private fun command(action: String) = Intent(this, Playback::class.java)
        .setAction(action).putExtra("session", token)

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (session == null) stopSelfResult(startId)
        else if (intent?.getStringExtra("session") == token) {
            when (intent.action) {
                PLAY -> if (!playing) resume()
                PAUSE -> pause()
                PREVIOUS -> previous()
                NEXT -> next()
                STOP -> silenceForGame()
            }
        }
        return START_NOT_STICKY
    }

    private fun launcher(): PendingIntent {
        val intent = Intent(Intent.ACTION_MAIN).setClassName(this, "$packageName.MainActivity")
            .addCategory(Intent.CATEGORY_LAUNCHER)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        return PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE)
    }

    @Suppress("DEPRECATION")
    private fun startSession() {
        token = UUID.randomUUID().toString()
        val media = MediaSession(this, "Music Rumble")
        session = media
        media.setSessionActivity(launcher())
        media.setFlags(MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS)
        media.setCallback(object : MediaSession.Callback() {
            override fun onPlay() { if (session === media && !playing) resume() }
            override fun onPause() { if (session === media) pause() }
            override fun onStop() { if (session === media) silenceForGame() }
            override fun onSkipToPrevious() { if (session === media) previous() }
            override fun onSkipToNext() { if (session === media) next() }
            override fun onSeekTo(pos: Long) { if (session === media) seek(pos) }
            override fun onCustomAction(action: String, extras: Bundle?) { if (action == STOP) onStop() }
        }, main)
        media.isActive = true
    }

    private fun publish() {
        if (session != null) {
            try { postControls(first = false) }
            catch (_: RuntimeException) { failed("Couldn’t open media controls."); return }
        }
        changed?.invoke()
    }

    private fun systemIcon(name: String): Int = resources.getIdentifier(name, "drawable", "android")

    private fun postControls(first: Boolean) {
        val media = session ?: return
        val song = current ?: return
        val state = when {
            !playing -> PlaybackState.STATE_PAUSED
            !ready -> PlaybackState.STATE_BUFFERING
            else -> PlaybackState.STATE_PLAYING
        }
        val actions = PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_SEEK_TO or
            PlaybackState.ACTION_SKIP_TO_NEXT or PlaybackState.ACTION_SKIP_TO_PREVIOUS or
            PlaybackState.ACTION_STOP or (if (playing) PlaybackState.ACTION_PAUSE else PlaybackState.ACTION_PLAY)
        media.setMetadata(MediaMetadata.Builder()
            .apply { artwork?.let { putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, it) } }
            .putString(MediaMetadata.METADATA_KEY_TITLE, song.title)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, song.artist)
            .putString(MediaMetadata.METADATA_KEY_ALBUM, song.album)
            .putLong(MediaMetadata.METADATA_KEY_DURATION, duration).build())
        media.setPlaybackState(PlaybackState.Builder().setActions(actions)
            .setState(state, position, if (playing && ready) 1f else 0f)
            .addCustomAction(STOP, "Stop", systemIcon("ic_delete")).build())

        fun action(id: String, drawable: String, label: String): Notification.Action {
            val intent = PendingIntent.getService(this, token.hashCode(), command(id),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            return Notification.Action.Builder(Icon.createWithResource("android", systemIcon(drawable)), label, intent).build()
        }
        val stop = action(STOP, "ic_delete", "Stop")
        val builder = Notification.Builder(this, CHANNEL)
            .setSmallIcon(systemIcon("ic_media_play"))
            .setContentTitle(song.title)
            .setContentText(song.artist)
            .setContentIntent(launcher())
            .setDeleteIntent(stop.actionIntent)
            .setCategory(Notification.CATEGORY_TRANSPORT)
            .setOngoing(playing).setOnlyAlertOnce(true).setShowWhen(false)
            .setStyle(Notification.MediaStyle().setMediaSession(media.sessionToken).setShowActionsInCompactView(0, 1, 2))
            .addAction(action(PREVIOUS, "ic_media_previous", "Previous"))
            .addAction(if (playing) action(PAUSE, "ic_media_pause", "Pause") else action(PLAY, "ic_media_play", "Play"))
            .addAction(action(NEXT, "ic_media_next", "Next"))
            .addAction(stop)
        artwork?.let { builder.setLargeIcon(it) }
        if (Build.VERSION.SDK_INT >= 31) builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        val note = builder.build()
        if (!first) notifications.notify(ID, note)
        else if (Build.VERSION.SDK_INT >= 29) startForeground(ID, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        else startForeground(ID, note)
    }

    private companion object {
        const val CHANNEL = "music.local"
        const val ID = 746
        const val KEEP = "dev.musicrumble.KEEP"
        const val PLAY = "dev.musicrumble.PLAY"
        const val PAUSE = "dev.musicrumble.PAUSE"
        const val STOP = "dev.musicrumble.STOP"
        const val PREVIOUS = "dev.musicrumble.PREVIOUS"
        const val NEXT = "dev.musicrumble.NEXT"
    }
}

