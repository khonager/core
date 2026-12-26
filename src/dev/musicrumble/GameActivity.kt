package dev.musicrumble

import android.app.AlertDialog
import android.content.Intent
import android.content.ContextWrapper
import android.provider.DocumentsContract
import java.io.File
import java.security.MessageDigest
import android.content.res.Configuration
import android.net.Uri
import android.graphics.Color
import android.os.*
import android.text.InputType
import android.text.TextUtils
import android.view.*
import android.widget.*
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.Locale
import java.util.concurrent.CancellationException
import kotlin.math.*

private enum class Screen { LAB, SONGS, TUNE, BLIND, RESULTS, SCORE }

@Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
class GameActivity : Surface() {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val motor by lazy { Motor(this) }
    private val sound = Speaker()
    private val settings by lazy { getSharedPreferences("pilot", MODE_PRIVATE) }
    private val vault by lazy { Vault(applicationContext) }
    private val selection by lazy { intent.getStringArrayListExtra("songs")?.toList() }
    private val fromPlayer get() = selection != null
    private val resultsKey get() = if (fromPlayer) "lastSelection" else "last"
    private var quick = false
    private var screen = Screen.LAB
    private var demo = emptyList<Clip>()
    private var local = emptyList<Clip>()
    private var samples = true
    private val active get() = if (samples) demo else local
    private var cursor = 0
    private var mode = Mode.HYBRID
    private var trace: Trace? = null
    private var live: TextView? = null
    private var level = 55
    private var gap = 100
    private var tempo = 110
    private var offset = 0
    private val learned = mutableSetOf<String>()
    private var schedule = emptyList<Trial>()
    private val answers = mutableListOf<Response>()
    private var current = 0
    private var started = -1L
    private var plays = 0
    private var interrupted = false
    private var saved = ""
    private var loading = true
    private var busy = ""
    private var task: Future<*>? = null
    private var ticket = 0
    private var message = ""
    private var lastPlay = -1000L
    private var end: Runnable? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val state = savedInstanceState
        if(Build.VERSION.SDK_INT >= 33) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(
                android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT
            ) { if(screen == Screen.LAB) finish() else onBackPressed() }
        }
        level = settings.getInt("level",55)
        saved = settings.getString(resultsKey,"").orEmpty()
        offset = state?.getInt("offset") ?: 0
        if(state?.getBoolean("songs")==true) screen=Screen.SONGS
        selection?.let {
            prepareSelection(it)
            return
        }
        render()
        worker.execute {
            try {
                val clips = vault.local()
                val tests = vault.demos()
                main.post {
                    if(isDestroyed || isFinishing) return@post
                    loading=false
                    demo=tests
                    local=clips
                    samples = local.isEmpty()
                    render()
                }
            } catch(_: Exception) {
                main.post {
                    if(!isDestroyed) {
                        loading=false
                        message="Could not open the private clip folder. Check free space and reopen."
                        render()
                    }
                }
            }
        }
    }

    /** Reuse the versioned 0.1 clip codec with a separate, bounded cache.
     * Each directory represents one URI and file revision. No original pilot
     * files are touched, even when the player cache is cleared by Android. */
    private fun cachedExcerpt(catalog:Catalog, song:Song): Clip? {
        val uri = Uri.parse(song.uri)
        require(uri.scheme == "content")
        // A missing grant must not silently unlock a stale local copy.
        val size = contentResolver.openAssetFileDescriptor(uri, "r")?.use { it.length }
            ?: throw IllegalArgumentException()
        val modified = runCatching {
            contentResolver.query(uri, arrayOf(DocumentsContract.Document.COLUMN_LAST_MODIFIED), null, null, null)
                ?.use { cursor -> if (cursor.moveToFirst()) cursor.getLong(0) else null }
        }.getOrNull()
        val key = listOf("windows-1", song.uri, song.duration, size, modified).joinToString("\u0000")
        val digest = MessageDigest.getInstance("SHA-256").digest(key.toByteArray())
            .joinToString("") { "%02x".format(Locale.ROOT, it.toInt() and 255) }
        val root = catalog.quizFolder(song)
        val folder = File(root, digest)
        root.listFiles().orEmpty().filter { it.isDirectory && it != folder && it.name.matches(Regex("[a-f0-9]{64}")) }
            .forEach { it.deleteRecursively() }
        val stash = Vault(object : ContextWrapper(applicationContext) {
            override fun getNoBackupFilesDir(): File = folder
        })
        root.setLastModified(System.currentTimeMillis())
        val title = song.title.trim().ifBlank { "Track" }.take(100)
        val cached = stash.local().firstOrNull { it.valid }
        if (cached != null) return cached.copy(title=title)

        var best:Clip? = null
        var bestScore = -1.0
        val deadline = SystemClock.elapsedRealtime() + 16_000L
        for (start in candidateOffsets(song.duration)) {
            if (Thread.currentThread().isInterrupted) throw InterruptedException()
            if (SystemClock.elapsedRealtime() >= deadline) break
            val pcm = try {
                Media.decode(applicationContext, uri, start)
            } catch (_: IllegalArgumentException) { continue }
            val clip = stash.create(title, start, pcm)
            val score = salience(clip.patterns) ?: continue
            if (score > bestScore) {
                best = clip
                bestScore = score
            }
        }
        if (Thread.currentThread().isInterrupted) throw InterruptedException()
        best?.let { clip -> runCatching { stash.save(clip) } }
        return best
    }

    private fun prepareSelection(uris:List<String>) {
        val token = ++ticket
        loading = false
        busy = "Finding six-second excerpts…"
        render()
        task = worker.submit {
            val clips = mutableListOf<Clip>()
            val issues = mutableListOf<String>()
            try {
                require(uris.size in 5..10 && uris.distinct().size == uris.size)
                val catalog = Catalog(applicationContext)
                catalog.load()
                val byUri = catalog.songs.associateBy { it.uri }
                for ((i, key) in uris.withIndex()) {
                    if (Thread.currentThread().isInterrupted) return@submit
                    main.post {
                        if (ticket==token && !isDestroyed && !isFinishing) {
                            busy = "Choosing excerpts   ·   ${i+1} / ${uris.size}"
                            render()
                        }
                    }
                    val song = byUri[key]
                    if (song == null) {
                        issues.add("Track ${i+1} is no longer in the library.")
                        continue
                    }
                    val excerpt = try {
                        cachedExcerpt(catalog,song)
                    } catch (_: SecurityException) {
                        catalog.quizFolder(song).deleteRecursively()
                        issues.add("Access expired for ${song.title.take(60)}. Select the file again in the player.")
                        continue
                    } catch (_: java.io.FileNotFoundException) {
                        catalog.quizFolder(song).deleteRecursively()
                        issues.add("Could not open ${song.title.take(60)}. Select it again in the player.")
                        continue
                    } catch (_: InterruptedException) { return@submit }
                      catch (_: CancellationException) { return@submit }
                      catch (_: Exception) { null }
                    if (excerpt == null) {
                        issues.add("${song.title.take(60)} has no readable six-second section with all five cues.")
                    } else if (clips.any { it.pcm.contentEquals(excerpt.pcm) }) {
                        issues.add("${excerpt.title} repeats another clip.")
                    } else {
                        // A stable track number also disambiguates two versions with the same name.
                        clips.add(excerpt.copy(title="${i+1} · ${excerpt.title}"))
                    }
                }
            } catch (_: Exception) {
                issues.add("Select 5–10 different songs from the player.")
            }
            // Only our own transient caches are eligible for eviction.
            runCatching {
                File(cacheDir, "quiz-clips").listFiles().orEmpty()
                    .filter { it.isDirectory && it.name.matches(Regex("[a-f0-9]{64}")) }
                    .sortedByDescending { it.lastModified() }.drop(24).forEach { it.deleteRecursively() }
            }
            main.post {
                if (ticket != token || isDestroyed || isFinishing) return@post
                busy = ""
                samples = false
                if (issues.isNotEmpty() || clips.size != uris.size) {
                    message = issues.firstOrNull() ?: "The selection could not be opened."
                } else {
                    local = clips
                }
                render()
            }
        }
    }

    override fun onSaveInstanceState(out: Bundle) {
        out.putInt("offset",offset)
        out.putBoolean("songs",screen==Screen.SONGS)
        super.onSaveInstanceState(out)
    }
    private fun stop() {
        end?.let(main::removeCallbacks)
        sound.stop()
        motor.stop()
        trace?.apply { started=-1L; invalidate() }
        live?.text="Stopped"
    }
    private fun interrupt() {
        stop()
        if (screen==Screen.BLIND && answers.size==current && started>=0) {
            started=-1L
            interrupted=true
            render()
        }
    }
    override fun onPause() {
        interrupt()
        super.onPause()
    }
    override fun onDestroy() {
        stop()
        ticket++
        main.removeCallbacksAndMessages(null)
        worker.shutdownNow()
        super.onDestroy()
    }
    override fun onConfigurationChanged(c:Configuration) {
        super.onConfigurationChanged(c)
        interrupt()
        render()
    }
    override fun onBackPressed() {
        when {
            busy.isNotBlank() -> cancelImport()
            screen==Screen.BLIND -> AlertDialog.Builder(this).apply {
                interrupt()
                setTitle(if (quick) "End quick play?" else "End this test?")
                setMessage(if(quick) "Quick scores stay separate from saved blind tests."
                    else "You can save the results for the questions you answered.")
                setPositiveButton(if(quick) "End round" else "End test") { _,_ -> finishTest() }
                setNegativeButton("Resume",null)
            }.show()
            screen==Screen.LAB -> finish()
            else -> go(Screen.LAB)
        }
    }
    private fun go(target:Screen) {
        stop()
        screen=target
        message=""
        render()
    }
    private fun toast(text:String) = Toast.makeText(this,text,Toast.LENGTH_SHORT).show()

    private fun render() {
        trace=null
        live=null
        canvas()
        rail.apply {
            if(screen==Screen.LAB) {
                put(btn("‹",SOFT,INK,size=24){ finish() }.apply {
                    contentDescription="Back to player"
                },d(48))
                space(9)
                put(txt("Music Rumble",if(large) 17 else 20,INK,true),0,WRAP,1f)
                put(btn("Tune",SOFT,INK,size=14) { go(Screen.TUNE) }.apply {
                    contentDescription="Tune vibration"
                },d(68))
            } else {
                put(btn("‹",SOFT,INK,size=24){ onBackPressed() }.apply {
                    contentDescription="Back"
                },d(49))
                space(12)
                put(txt(when(screen) {
                    Screen.SONGS->"Clip library"
                    Screen.TUNE->"Tune vibration"
                    Screen.BLIND->if(quick) "Quick play" else "Blind test"
                    Screen.SCORE->"Quick score"
                    else->"Results"
                },21,INK,true),0,WRAP,1f)
                if(screen==Screen.BLIND) put(txt("${current+1} / ${schedule.size}",14,SUB,true,true), WRAP)
            }
        }
        sheet.apply {
            if(message.isNotEmpty()) {
                space(10)
                note(message,WRONG)
            }
            if(loading || busy.isNotBlank()) {
                space(44)
                put(ProgressBar(this@GameActivity),MATCH,d(40))
                space(18)
                put(txt(busy.ifEmpty { "Preparing five test signals…" },17,INK,true).apply { gravity=Gravity.CENTER })
                if(!loading) foot.put(btn(if(fromPlayer) "Cancel" else "Cancel import",INK,WHITE){cancelImport()})
                return
            }
            if (fromPlayer && local.isEmpty()) {
                space(14)
                note("Choose different songs in the player. Your practice library is unchanged.")
                foot.put(btn("Back to player",INK,WHITE) { finish() })
                return
            }
            if (!fromPlayer && demo.isEmpty()) {
                note("The practice library is unavailable. Reopen the game to retry.")
                foot.put(btn("Back to player",INK,WHITE) { finish() })
                return
            }
            when (screen) {
                Screen.LAB -> lab()
                Screen.SONGS -> if(fromPlayer) selections() else library()
                Screen.TUNE -> tuning()
                Screen.BLIND -> trial()
                Screen.RESULTS -> results()
                Screen.SCORE -> quickScore()
            }
        }
    }

    private fun action(label:String,ready:Boolean=true,go:()->Unit) = foot.apply {
        put(btn(label,INK,WHITE,ready){go()},0,WRAP,1f)
        space(9)
        put(btn("Stop",SOFT){stop()},if(large) d(86) else d(80))
    }

    private fun perform(pulses:List<Pulse>, audio:ShortArray?=null):Boolean {
        val now=SystemClock.elapsedRealtime()
        if(now-lastPlay<350L) return false
        lastPlay=now
        stop()
        // This is the only audio entry point. Never construct an AudioTrack for a hidden trial.
        if (audio!=null && (screen==Screen.LAB || screen==Screen.BLIND && answers.size>current)) {
            try { sound.play(audio) } catch(_:Exception) {
                sound.stop()
                toast("Could not start practice audio.")
                return false
            }
        }
        val vibrated = motor.play(pulses,level)
        if (!vibrated && audio==null) {
            toast("No vibration available for this pattern.")
            return false
        }
        trace?.apply { started=now; invalidate() }
        live?.text=when {
            !vibrated -> "Playing audio only"
            audio==null -> "Vibrating"
            else -> "Audio + vibration"
        }
        end = Runnable {
            stop()
            live?.text="Ready"
        }.also { main.postDelayed(it,6060) }
        return true
    }

    private fun LinearLayout.lab() {
        val clip = active[cursor]
        val pulses = clip.patterns.getValue(mode)
        val practiced = txt("",14,SUB)
        fun updatePractice() {
            practiced.text = "Played ${active.count { it.id in learned }} of ${active.size}   ·   ${motor.route}"
        }
        updatePractice()
        put(row().apply {
            put(txt(if(samples) "Test signals" else "My songs",15,INK,true),WRAP)
            space(8)
            put(txt("${cursor+1} / ${active.size}",13,SUB,false,true),0,WRAP,1f)
            put(btn(if(fromPlayer) "Clips  ›" else "Library  ›",PAPER,GOOD,size=15) { go(Screen.SONGS) },WRAP)
        })
        put(col().apply {
            background=box(INK,24)
            setPadding(d(17),d(14),d(17),d(16))
            put(row().apply {
                put(col().apply {
                    put(txt(clip.title,27,WHITE,true).apply { maxLines=2; ellipsize=TextUtils.TruncateAt.END })
                    space(3)
                    put(txt("${pulses.size} pulses   ·   ${clip.offset}–${clip.offset+6} s",13,MUTE))
                },0,WRAP,1f)
                space(5)
                put(btn("›",NIGHT,WHITE,size=26) {
                    stop()
                    cursor=(cursor+1)%active.size
                    render()
                }.apply { contentDescription="Next clip" },d(49))
            })
            space(20)
            val timeline=Trace(pulses)
            trace=timeline
            put(timeline,MATCH,d(if(resources.configuration.screenHeightDp>=760) 106 else 88))
            space(17)
            pair(btn("Feel only",ACID,INK,motor.available && pulses.isNotEmpty()){ perform(pulses) },
                btn(if(motor.available) "Play both" else "Play audio",NIGHT,WHITE) {
                    if(perform(pulses,clip.pcm)) {
                        learned.add(clip.id)
                        updatePractice()
                    }
                }.apply { contentDescription="Play audio with vibration" })
        })
        space(22)
        put(row().apply {
            put(txt("Vibration mode",18,INK,true),0,WRAP,1f)
            live=txt("Ready",13,SUB)
            put(live!!,WRAP)
        })
        space(12)
        val modes=Mode.values().toList()
        for (line in modes.chunked(if(large) 3 else 5)) {
            put(row().apply {
                line.forEachIndexed { i,m ->
                    if(i!=0) space(5)
                    put(col().apply {
                        setPadding(0,d(12),0,d(10))
                        put(Symbol(m),MATCH,d(24))
                        space(6)
                        put(txt(m.label,12,INK,true).apply { gravity=Gravity.CENTER })
                        isSelected=m==mode
                        contentDescription=m.label
                        importantForAccessibility=View.IMPORTANT_FOR_ACCESSIBILITY_YES
                        tap(if(m==mode) ACID else SOFT,14) {
                            stop()
                            mode=m
                            render()
                        }
                    },0,WRAP,1f)
                }
            })
            space(6)
        }
        space(5)
        note(if(pulses.isEmpty()) "No cues here. Choose another mode or excerpt." else mode.hint)
        space(15)
        if(!motor.available) note("No vibrator detected. You can listen and inspect the patterns.", WRONG)
        else if(samples) note("Learn each signal with Play both, or add familiar songs in Library.")
        else if(active.any { !it.valid }) note("Every clip needs all five patterns. Replace incomplete clips in Library.",WRONG)
        else put(practiced)
        if (saved.isNotEmpty()) {
            space(12)
            put(btn("Previous results",SOFT){go(Screen.RESULTS)})
        }
        val ready=active.size>=5 && active.all { it.valid }
        if(!ready) {
            action("Add or edit songs") { go(Screen.SONGS) }
            return
        }
        if (motor.available) {
            space(8)
            note("Quick play uses ${mode.label}. Blind test compares all five modes.")
        }
        foot.apply {
            put(btn("Quick play",ACID,INK,motor.available) { difficulty() },0,WRAP,1.08f)
            space(8)
            put(btn("Blind test",SOFT,INK,motor.available) { benchmark() },0,WRAP,1f)
            space(8)
            put(btn("Stop",NIGHT){stop()},d(68))
        }
    }

    private fun difficulty() {
        stop()
        fun rounds(k:Int) = minOf(5,active.size-k+1)
        val options = arrayOf(
            "Easy   ·   2 choices   ·   ${rounds(2)} questions",
            "Hard   ·   4 choices   ·   ${rounds(4)} questions"
        )
        AlertDialog.Builder(this)
            .setTitle("Quick play   ·   ${mode.label}")
            .setItems(options) { _, i ->
                quick = true
                schedule = quickPlan(active.size, if (i==0) 2 else 4, mode)
                answers.clear()
                current=0
                resetTrial()
                go(Screen.BLIND)
            }
            .setNegativeButton("Cancel",null)
            .show()
    }

    private fun benchmark() {
        stop()
        AlertDialog.Builder(this@GameActivity)
                .setTitle("${active.size*5} silent questions")
                .setMessage("Each clip appears once per mode. Choose one of four names after feeling a pattern. Learn the clips with audio first.\n\nYou can end early and export a partial result.")
                .setNegativeButton("Keep learning",null)
                .setPositiveButton("Begin") { _,_ ->
                    quick=false
                    schedule=plan(active.size)
                    answers.clear()
                    current=0
                    resetTrial()
                    go(Screen.BLIND)
                }.show()
    }
    private fun LinearLayout.selections() {
        space(14)
        eyebrow("From the player")
        heading("Practice a clip")
        note("Each excerpt has all five patterns. Tap a title to practice. Your original clip library stays separate.")
        space(16)
        local.forEachIndexed { i,c ->
            put(col().apply {
                setPadding(d(15),d(12),d(15),d(12))
                put(txt(c.title,16,INK,true))
                space(3)
                val played = if(c.id in learned) "Played   ·   " else ""
                put(txt("$played${c.offset}–${c.offset+6} s",14,SUB))
                tap(if(cursor==i) ACID else SOFT) {
                    cursor = i
                    go(Screen.LAB)
                }
            })
            space(8)
        }
        foot.put(btn("Back to player",INK,WHITE) { finish() })
    }

    private fun LinearLayout.library() {
        space(14)
        eyebrow("Local audio")
        heading("Pick familiar songs")
        note("Add 5–10 different songs you own or can use. Only the six-second excerpts and their patterns stay in this app.")
        space(12)
        put(row().apply {
            put(txt("Start at (seconds)",15,INK,true),0,WRAP,1f)
            val field = EditText(this@GameActivity).apply {
                inputType=InputType.TYPE_CLASS_NUMBER
                setText(offset.toString())
                selectAll()
                setSelectAllOnFocus(true)
                contentDescription="Start offset in seconds"
                gravity=Gravity.CENTER
                setTextColor(INK)
                background=box(SOFT)
            }
            put(field,d(92),d(48))
            val import = btn("Choose WAV, MP3 or FLAC   +",INK,WHITE,local.size<10) {
                val value = field.text.toString().toIntOrNull()
                if(value==null || value !in 0..3600) toast("Enter 0 to 3600 seconds.")
                else {
                    offset=value
                    val picker=Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type="audio/*"
                        putExtra(Intent.EXTRA_LOCAL_ONLY,true)
                        putExtra(Intent.EXTRA_ALLOW_MULTIPLE,true)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    try { startActivityForResult(picker,1) }
                    catch(_:Exception){toast("No file picker found.")}
                }
            }
            foot.put(import)
        })
        space(8)
        note("The start applies to the next import. Remove a clip to replace it.")
        space(19)
        eyebrow("My songs   ·   ${local.size} / 10")
        space(8)
        if(local.isEmpty()) {
            note("No clips yet. Use the button below to select files.")
            space(12)
        }
        fun item(c:Clip,i:Int,isSample:Boolean) {
            val missing = Mode.values().filter { c.patterns[it].isNullOrEmpty() }
            val detail = if(missing.isNotEmpty()) "Missing " + missing.joinToString { it.label } else
                (if(c.id in learned) "Played   ·   " else "") + "${c.offset}–${c.offset+6} s"
            put(row().apply {
                background=box(if(samples==isSample && cursor==i) SELECT else SOFT)
                put(col().apply {
                    setPadding(d(14),d(12),d(10),d(12))
                    put(txt(c.title,16,INK,true))
                    space(4)
                    put(txt(detail,13,if(missing.isEmpty()) SUB else WRONG))
                    tap(Color.TRANSPARENT) {
                        cursor=i
                        samples=isSample
                        go(Screen.LAB)
                    }
                },0,WRAP,1f)
                if(!isSample) put(btn("Remove",Color.TRANSPARENT,WRONG,size=13) {
                    AlertDialog.Builder(this@GameActivity).setTitle("Remove ${c.title}?")
                        .setMessage("Your original audio file stays intact.")
                        .setPositiveButton("Remove"){_,_ ->
                            worker.execute { vault.delete(c) }
                            local=local-c
                            learned.remove(c.id)
                            cursor=0
                            if(local.isEmpty()) samples=true
                            render()
                        }.setNegativeButton("Cancel",null).show()
                },WRAP)
            })
            space(7)
        }
        local.forEachIndexed { i,c -> item(c,i,false) }
        space(12)
        eyebrow("Test signals   ·   120 BPM")
        space(8)
        demo.forEachIndexed { i,c -> item(c,i,true) }
    }
    private fun cancelImport() {
        ticket++
        task?.cancel(true)
        if(fromPlayer) {
            finish()
            return
        }
        busy=""
        message="Import cancelled. No new clips saved."
        render()
    }

    override fun onActivityResult(requestCode:Int,resultCode:Int,data:Intent?) {
        super.onActivityResult(requestCode,resultCode,data)
        if(resultCode!=RESULT_OK || data==null) return
        if(requestCode==2 || requestCode==3) {
            val uri = data.data ?: return
            val json=if(requestCode==3) capabilities() else saved
            if (json.isBlank()) return
            worker.execute {
                val ok = runCatching {
                    require(uri.scheme=="content")
                    requireNotNull(contentResolver.openOutputStream(uri,"wt")).bufferedWriter().use { it.write(json) }
                }.isSuccess
                main.post { if(!isDestroyed) toast(if(ok) "JSON saved." else "Could not write the file.") }
            }
            return
        }
        if(requestCode!=1 || fromPlayer) return
        val list = mutableListOf<Uri>()
        data.clipData?.let { files ->
            repeat(min(11,files.itemCount)) { i -> files.getItemAt(i).uri?.let(list::add) }
        }
        data.data?.let(list::add)
        val uris=list.distinct()
        if(uris.isEmpty()) return
        if(loading) {
            // Ordered after cache restoration, including Android activity recreation in the picker.
            worker.execute { main.post { if(!isDestroyed) beginImport(uris) } }
        } else beginImport(uris)
    }
    private fun beginImport(uris:List<Uri>) {
        screen=Screen.SONGS
        if(uris.size+local.size>10) {
            message="Room for ${10-local.size} more clips. Select fewer files."
            render()
            return
        }
        message=""
        val token=++ticket
        val before=local
        val seconds=offset
        busy="Analyzing ${uris.size} local clips…"
        render()
        task = worker.submit {
            val next=mutableListOf<Clip>()
            val errors=mutableListOf<String>()
            for((i,uri) in uris.withIndex()) {
                if(Thread.currentThread().isInterrupted) return@submit
                main.post { if(ticket==token) {
                    busy="Analyzing clip ${i+1} of ${uris.size}…"
                    render()
                } }
                try {
                    val title=Media.title(this,uri)
                    val pcm=Media.decode(this,uri,seconds)
                    if((before+next).any { it.title.equals(title,true) || it.pcm.contentEquals(pcm) })
                        errors += "$title is already in the set."
                    else next+=vault.create(title,seconds,pcm)
                } catch(_:InterruptedException){return@submit}
                catch(_:CancellationException){return@submit}
                catch(e:IllegalArgumentException){ errors+=e.message ?: "Choose a different file." }
                catch(_:Exception){errors+="Could not read one of the files."}
            }
            main.post done@{
                if(ticket!=token || isDestroyed) return@done
                busy=""
                message=if(errors.isEmpty()) "" else "${errors.size} skipped. ${errors.first()}"
                if(next.isNotEmpty()){
                    local=before+next
                    samples=false
                    cursor=before.size
                    worker.execute {
                        for(c in next) try { vault.save(c) } catch(_:Exception) {
                            main.post { if(!isDestroyed) toast("Low storage. A clip is available only this session.") }
                        }
                    }
                }
                render()
            }
        }
    }

    private fun LinearLayout.tuning() {
        space(14)
        eyebrow("Device report")
        space(10)
        put(txt(motor.report,14,WHITE).apply {
            setPadding(d(16),d(15),d(16),d(15))
            background=box(INK,18)
            setLineSpacing(d(3).toFloat(),1f)
        })
        space(17)
        put(txt("Comfort",20,INK,true))
        space(5)
        note("Start low and check that each tap feels distinct. Only comfort applies to the game.")
        fun slider(label:String,units:String,initial:Int,minimum:Int,maximum:Int,save:(Int)->Unit) {
            space(13)
            val caption=txt("$initial$units",14,GOOD,true,true)
            put(row().apply { put(txt(label,15,INK,true),0,WRAP,1f); put(caption,WRAP) })
            put(SeekBar(this@GameActivity).apply {
                contentDescription=label
                max=maximum-minimum
                progress=initial-minimum
                progressTintList=android.content.res.ColorStateList.valueOf(GOOD)
                thumbTintList=android.content.res.ColorStateList.valueOf(GOOD)
                setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener {
                    override fun onProgressChanged(view:SeekBar,p:Int,user:Boolean){
                        val value=minimum+p
                        caption.text="$value$units"
                        save(value)
                    }
                    override fun onStartTrackingTouch(view:SeekBar){stop()}
                    override fun onStopTrackingTouch(view:SeekBar){}
                })
            },MATCH,d(42))
        }
        slider("Strength","%",level,5,100){level=it;settings.edit().putInt("level",it).apply()}
        slider("Silent gap"," ms",gap,30,300){gap=it}
        slider("Tempo"," bpm",tempo,60,180){tempo=it}
        note("Compare two taps, then a short beat. Low to high also changes pulse length on basic motors.")
        space(12)
        pair(btn("Tap pair",SOFT,INK,motor.available) {
            perform(listOf(Pulse(0,65,.9f,.4f),Pulse(65+gap,65,.9f,.4f)))
        },btn("Beat",SOFT,INK,motor.available) {
            perform(List(6) { Pulse(it*60000/tempo,80,if(it%2==0)1f else .65f,.4f) })
        })
        space(9)
        put(btn("Low to high",ACID,INK,motor.available) {
            perform(List(5){ Pulse(it*430,if(motor.route=="Frequency") 95 else 130-it*22,.9f,it/4f) })
        })
        space(14)
        live=txt("Ready",14,SUB)
        put(live!!)
        space(16)
        put(btn("Export capabilities",SOFT){ export(3, "music-rumble-capabilities.json") })
        space(7)
        note("Includes Android API and vibration support. Omits model, IDs, tracks and scores.")
        action("Done"){go(Screen.LAB)}
    }
    /** Allowlist only. The on-screen Motor.report contains the model and
     * must never be copied into an export, even on an unsupported device. */
    private fun capabilities(): String = JSONObject().apply {
        put("version",1)
        put("kind","motor-capabilities")
        put("androidApi",Build.VERSION.SDK_INT)
        put("motor",motor.available)
        put("output",motor.route)
        val v = runCatching {
            if(Build.VERSION.SDK_INT >= 31) getSystemService(VibratorManager::class.java)?.defaultVibrator
            else getSystemService(Vibrator::class.java)
        }.getOrNull()
        if (v!=null && motor.available) {
            runCatching { put("amplitude",v.hasAmplitudeControl()) }
            if(Build.VERSION.SDK_INT >= 36) {
                runCatching { put("envelopes",v.areEnvelopeEffectsSupported()) }
                runCatching { put("frequencyProfile",v.frequencyProfile!=null) }
                runCatching {
                    val info = v.envelopeEffectInfo ?: return@runCatching
                    put("minPointMs",info.minControlPointDurationMillis)
                    put("maxPointMs",info.maxControlPointDurationMillis)
                    put("maxPoints",info.maxSize)
                }
            }
        }
    }.toString(2)

    private fun export(request:Int,name:String) {
        stop()
        try {
            startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                type="application/json"
                addCategory(Intent.CATEGORY_OPENABLE)
                putExtra(Intent.EXTRA_TITLE,name)
                putExtra(Intent.EXTRA_LOCAL_ONLY,true)
            },request)
        } catch(_:Exception){toast("No file picker found.")}
    }

    private fun resetTrial() {
        started=-1L
        plays=0
        interrupted=false
    }
    private fun LinearLayout.trial() {
        val t=schedule[current]
        val clip=active[t.target]
        val pulses=clip.patterns.getValue(t.mode)
        val answered=answers.size>current
        space(16)
        put(ProgressBar(this@GameActivity,null,android.R.attr.progressBarStyleHorizontal).apply {
            max=schedule.size
            progress=answers.size
            progressTintList=android.content.res.ColorStateList.valueOf(GOOD)
        },MATCH,d(7))
        space(20)
        if(answered) {
            eyebrow(if(answers.last().hit) "Correct" else "The answer was")
            heading(clip.title)
            note("${t.mode.label}   ·   ${"%.1f".format(Locale.US,answers.last().ms/1000f)} seconds")
            space(16)
            put(btn("Replay with audio",ACID) { perform(pulses,clip.pcm) })
            space(16)
            note(t.mode.hint)
            action(if(current==schedule.lastIndex) (if(quick) "See score" else "View results") else "Next question   →"){
                stop()
                if(current==schedule.lastIndex) finishTest()
                else { current++; resetTrial(); render() }
            }
        } else {
            eyebrow("Vibration only")
            heading("Which clip is it?")
            note(if(interrupted && started<0) "Playback paused. Feel the pattern again."
                else "Feel the pattern, then choose one of ${t.choices.size} names.")
            space(19)
            val choices = mutableListOf<Button>()
            val play=btn(if(started>=0) "Feel again" else "Feel pattern",ACID) {}
            play.setOnClickListener {
                if(perform(pulses)) {
                    if(started<0) started=SystemClock.elapsedRealtime()
                    plays++
                    play.text="Feel again"
                    choices.forEach { b -> b.isEnabled=true; b.alpha=1f }
                }
            }
            put(play)
            space(20)
            t.choices.forEachIndexed { i,index ->
                val choice = btn("${'A'+i}      ${active[index].title}", SOFT,INK,started>=0) {
                    if(started<0 || answers.size!=current) return@btn
                    val ms = SystemClock.elapsedRealtime()-started
                    stop()
                    answers+=Response(t,index,ms,plays,interrupted,motor.route)
                    render()
                }.apply {
                    gravity=Gravity.START or Gravity.CENTER_VERTICAL
                    setPadding(d(18),d(14),d(18),d(14))
                }
                choices.add(choice)
                put(choice)
                space(9)
            }
            foot.put(btn(if(quick) "End round" else "End test",PAPER,INK){ onBackPressed() },0,WRAP,1f)
            foot.space(10)
            foot.put(btn("Stop",INK,WHITE){stop()},0,WRAP,1f)
        }
    }

    private fun LinearLayout.quickScore() {
        space(18)
        eyebrow("Quick play   ·   ${mode.label}   ·   ${schedule.first().choices.size} choices")
        heading("${answers.count { it.hit }} / ${answers.size} correct")
        note("This practice score stays separate from your blind tests. Tap a title to practice again.")
        space(20)
        answers.forEach { answer ->
            val idx = answer.trial.target
            put(col().apply {
                setPadding(d(15),d(12),d(15),d(12))
                put(txt(active[idx].title,16,INK,true))
                space(4)
                val result = if (answer.hit) "Correct" else "You chose ${active[answer.choice].title}"
                put(txt(result,14,if(answer.hit) GOOD else WRONG))
                tap(SOFT) {
                    cursor=idx
                    go(Screen.LAB)
                }
            })
            space(8)
        }
        foot.pair(btn("Practice",SOFT) { go(Screen.LAB) },btn("Play again",ACID) { difficulty() })
    }

    private fun finishTest() {
        if(answers.isEmpty()) {go(Screen.LAB);return}
        if(quick) {go(Screen.SCORE);return}
        // Replace clip identifiers with shuffled, session-only numbers. No file names, URIs or audio.
        val ids = active.indices.shuffled()
        val rows=JSONArray()
        for(a in answers) rows.put(JSONObject().apply {
            put("mode",a.trial.mode.name)
            put("target",ids[a.trial.target])
            put("options",JSONArray(a.trial.choices.map { ids[it] }))
            put("answer",ids[a.choice])
            put("correct",a.hit)
            put("responseMs",a.ms)
            put("plays",a.plays)
            put("interrupted",a.interrupted)
            put("output",a.route)
        })
        val summary = JSONArray()
        for(m in Mode.values()) {
            val subset=answers.filter { it.trial.mode==m }
            summary.put(JSONObject().apply {
                put("mode",m.name)
                put("n",subset.size)
                put("hits",subset.count { it.hit })
                if(subset.isNotEmpty()) {
                    put("accuracyPct",subset.percent())
                    put("medianMs",subset.medianMs())
                }
            })
        }
        saved=JSONObject().apply {
            put("version",1)
            put("set",if(samples)"signals" else "local")
            put("comfort",level)
            put("planned",schedule.size)
            put("chancePct",25)
            put("hits",answers.count { it.hit })
            put("accuracyPct",answers.percent())
            put("medianMs",answers.medianMs())
            put("modes",summary)
            put("trials",rows)
        }.toString(2)
        settings.edit().putString(resultsKey,saved).apply()
        go(Screen.RESULTS)
    }
    private fun LinearLayout.results() {
        val json=JSONObject(saved)
        val n=json.getJSONArray("trials").length()
        val correct=json.getInt("hits")
        space(18)
        eyebrow(if(json.getString("set")=="signals") "Test signals" else "My songs")
        heading("$correct / $n correct")
        note("${json.getInt("accuracyPct")}% accuracy   ·   25% chance   ·   ${json.getLong("medianMs")} ms median")
        if(n<json.getInt("planned")) note("Partial test", WRONG)
        space(20)
        val groups=json.getJSONArray("modes")
        repeat(groups.length()){ i ->
            val g=groups.getJSONObject(i)
            val label=Mode.valueOf(g.getString("mode")).label
            val count=g.getInt("n")
            val right=if(count>0) "${g.getInt("hits")}/$count   ·   ${g.getLong("medianMs")} ms" else "No trials"
            put(row().apply {
                put(txt(label,16,INK,true),0,WRAP,1f)
                put(txt(right,14,SUB),WRAP)
            })
            space(6)
            put(ProgressBar(this@GameActivity,null,android.R.attr.progressBarStyleHorizontal).apply {
                max=100
                progress=g.optInt("accuracyPct",0)
                progressTintList=android.content.res.ColorStateList.valueOf(GOOD)
            },MATCH,d(8))
            space(15)
        }
        note("A few trials can be misleading. Repeat with familiar songs. Timing starts on the first play and includes replays.")
        space(14)
        note("Only the latest result is kept. Export omits titles, audio and device identifiers.")
        space(16)
        put(btn("Export anonymous JSON",ACID) { export(2, "music-rumble.json") })
        foot.put(btn("Back to practice",INK,WHITE){go(Screen.LAB)})
    }
}
