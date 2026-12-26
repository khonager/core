package dev.musicrumble

import android.app.AlertDialog
import android.content.*
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Color
import android.net.Uri
import android.os.*
import android.text.Editable
import android.text.TextWatcher
import android.view.*
import android.widget.*
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.Future

private enum class Pane { LIBRARY, LISTS, GAMES, GROUP, LIST, NOW, QUEUE, WORDS }
private data class Entry(val label:String,val detail:String,val song:Song?,val group:String?=null)

@Suppress("DEPRECATION","OVERRIDE_DEPRECATION")
class MainActivity : Chrome(), ServiceConnection {
    private val worker=Executors.newSingleThreadExecutor()
    private val main=Handler(Looper.getMainLooper())
    private var bound=false
    private var player: Playback?=null
    @Volatile private var catalogLoaded=false
    private var catalogReady=false
    private var catalogFailed=false
    private var scanId=0
    private val trail=mutableListOf(Pane.LIBRARY)
    private val at get()=trail.last()
    private var groupName=""
    private var field=0
    private var query=""
    private var searchBox=false
    private var scanning:Future<*>?=null
    private var scanMessage=""
    private var selectedTextSong=""
    private var focused=false
    private var refreshQueued=false
    private var list:ListView?=null
    private var tick:((Long,Long)->Unit)?=null
    private val timer=object:Runnable {
        override fun run(){
            player?.let{tick?.invoke(it.position,it.duration)}
            if(focused) main.postDelayed(this,350)
        }
    }

    override fun onCreate(savedInstanceState:Bundle?) {
        super.onCreate(savedInstanceState)
        selectedTextSong=savedInstanceState?.getString("textSong").orEmpty()
        if(Build.VERSION.SDK_INT>=33) onBackInvokedDispatcher.registerOnBackInvokedCallback(
            android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT){back()}
        bound=bindService(Intent(this,Playback::class.java),this,Context.BIND_AUTO_CREATE)
        loadCatalog()
    }
    private fun loadCatalog(){
        catalogFailed=false
        draw()
        worker.execute {
            val ok=runCatching { catalog.load() }.isSuccess
            catalogLoaded=ok
            runOnUiThread {
                if(!isDestroyed) {
                    catalogReady=ok
                    catalogFailed=!ok
                    draw()
                }
            }
        }
    }
    override fun onServiceConnected(name:ComponentName, binder:IBinder) {
        player=(binder as Playback.Local).service
        player?.changed={
            if(!refreshQueued && focused) {
                refreshQueued=true
                main.post { refreshQueued=false; if(focused && !isDestroyed) draw(true) }
            }
        }
        draw()
    }
    override fun onServiceDisconnected(name:ComponentName) { player=null; draw() }
    override fun onSaveInstanceState(out:Bundle) {
        out.putString("textSong",selectedTextSong)
        super.onSaveInstanceState(out)
    }
    override fun onResume(){
        super.onResume()
        focused=true
        draw(true)
        main.post(timer)
    }
    override fun onPause(){
        focused=false
        main.removeCallbacks(timer)
        super.onPause()
    }
    override fun onDestroy() {
        player?.changed=null
        if(bound) unbindService(this)
        scanId++
        scanning?.cancel(true)
        worker.shutdown()
        super.onDestroy()
    }
    override fun onConfigurationChanged(c:Configuration) { super.onConfigurationChanged(c);draw(true) }
    override fun onBackPressed()=back()
    private fun cancelScan(){
        scanId++
        scanning?.cancel(true)
        scanning=null
        scanMessage=""
        draw()
    }
    private fun back(){
        if(scanning!=null){cancelScan();return}
        if(searchBox && at==Pane.LIBRARY) { searchBox=false;query="";draw() }
        else if(trail.size>1) { trail.removeAt(trail.lastIndex); draw() }
        else if(at!=Pane.LIBRARY) navigate(Pane.LIBRARY,true)
        else moveTaskToBack(true)
    }
    private fun navigate(pane:Pane,root:Boolean=false) {
        if(root) {
            trail.clear()
            query=""
            searchBox=false
        }
        val idx=trail.indexOf(pane)
        if(idx<0) trail.add(pane) else while(trail.size>idx+1)trail.removeAt(trail.lastIndex)
        draw()
    }
    private fun say(message:String) {Toast.makeText(this,message,Toast.LENGTH_LONG).show()}
    private fun stamp(ms:Long):String = "%d:%02d".format(Locale.ROOT,ms/60000,ms/1000%60)
    private fun List<Song>.inList(name:String):List<Song> {
        val lookup=associateBy{it.uri}
        return catalog.lists[name].orEmpty().mapNotNull{lookup[it]}
    }
    private fun group(song:Song)=when(field) {
        1 -> song.album
        2 -> song.artist
        else -> song.folder
    }
    private fun matches(song:Song)=query.isBlank() || listOf(song.title,song.artist,song.album,song.folder).any{it.contains(query,true)}
    private fun confirm(title:String,explain:String,action:String,yes:()->Unit) {
        AlertDialog.Builder(this).setTitle(title).setMessage(explain)
            .setPositiveButton(action){_,_->yes()}.setNegativeButton("Cancel",null).show()
    }
    private fun menu(title:String,labels:List<String>,choose:(Int)->Unit){
        AlertDialog.Builder(this).setTitle(title).setItems(labels.toTypedArray()){_,i -> choose(i)}
            .setNegativeButton("Cancel",null).show()
    }
    private fun mutate(work:()->Unit, complete:()->Unit={draw(true)}) {
        worker.execute {
            val issue=runCatching{ check(catalogLoaded);work() }.exceptionOrNull()
            runOnUiThread {
                if(!isDestroyed) {
                    if(issue==null) complete() else say((issue as? IllegalArgumentException)?.message?:"Could not save that change.")
                }
            }
        }
    }

    private fun chooseFiles(code:Int) {
        val tree=code==2
        val intent=Intent(if(tree)Intent.ACTION_OPEN_DOCUMENT_TREE else Intent.ACTION_OPEN_DOCUMENT).apply {
            if(!tree){
                addCategory(Intent.CATEGORY_OPENABLE)
                type=if(code==1) "audio/*" else "*/*"
                if(code==1)putExtra(Intent.EXTRA_ALLOW_MULTIPLE,true)
            }
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            if(code<=2)addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
            putExtra(Intent.EXTRA_LOCAL_ONLY,true)
        }
        try{ startActivityForResult(intent,code) }catch(_:Exception){say("No local file picker is available.")}
    }
    private fun importMenu(){
        AlertDialog.Builder(this)
            .setTitle("Add local music")
            .setMessage("Choose WAV, MP3 or FLAC files, or a music folder. Only the selected files or folder stay readable. Audio stays where it is.")
            .setPositiveButton("Files"){_,_-> chooseFiles(1)}
            .setNeutralButton("Folder"){_,_-> chooseFiles(2)}
            .setNegativeButton("Cancel",null).show()
    }
    override fun onActivityResult(requestCode:Int,resultCode:Int,data:Intent?) {
        super.onActivityResult(requestCode,resultCode,data)
        if(resultCode!=RESULT_OK || data==null)return
        val files=linkedSetOf<Uri>()
        data.data?.let(files::add)
        data.clipData?.let { values-> repeat(values.itemCount){ values.getItemAt(it).uri?.let(files::add) } }
        if(files.isEmpty())return
        if(requestCode in 3..4) {
            val uri=selectedTextSong
            mutate({
                val song=catalog.songs.firstOrNull{it.uri==uri} ?: error("Song no longer in library")
                catalog.attachText(song,files.first(),requestCode==4)
            }){say("Attached to the selected song.");draw(true)}
            return
        }
        if(requestCode !in 1..2 || scanning!=null)return
        scanMessage="Reading music…"
        val generation=++scanId
        scanning=worker.submit {
            val outcome=try {
                check(catalogLoaded)
                catalog.scan(files.toList(), requestCode==2) { n->
                    if(n%8==0) runOnUiThread { if(!isDestroyed && generation==scanId && scanning!=null){scanMessage="Reading music · $n"; draw(true)} }
                }
            } catch(_:Exception) { "Import stopped. Choose a local file or a different folder." }
            runOnUiThread {
                if(!isDestroyed && generation==scanId && scanning!=null) {
                    scanning=null
                    scanMessage=""
                    field=0
                    say(outcome)
                    navigate(Pane.LIBRARY,true)
                }
            }
        }
        draw()
    }

    private fun draw(preserve:Boolean=false) {
        val oldIndex=if(preserve) list?.firstVisiblePosition?:0 else 0
        val oldTop=if(preserve) list?.getChildAt(0)?.top?:0 else 0
        val oldY=if(preserve && painted) scroll.scrollY else 0
        tick=null
        list=null
        canvas()
        painted=true
        val engine=player
        if(!catalogReady || engine==null) {
            sheet.heading("Music Rumble")
            if(catalogFailed) {
                sheet.note("Could not read your saved library. The original index has been preserved.")
                sheet.space(15)
                sheet.put(btn("Retry"){loadCatalog()})
            }else sheet.note(if(!bound)"Player unavailable. Reopen to retry." else "Opening your library…")
            return
        }
        if((at==Pane.NOW || at==Pane.WORDS) && engine.current==null) {
            navigate(Pane.LIBRARY,true)
            return
        }
        val top=scanning==null && at in listOf(Pane.LIBRARY,Pane.LISTS,Pane.GAMES)
        if(scanning!=null){rail.put(single("Music Rumble",18,INK,true),0,d(48),1f)} else if(top){
            rail.put(logo(),d(34),d(34))
            rail.space(8)
            rail.put(single("Music Rumble",18,INK,true),0,WRAP,1f)
            if(at==Pane.LIBRARY){
                if(catalog.songs.isNotEmpty())rail.put(icon(if(searchBox)"remove" else "search","Search"){
                    searchBox=!searchBox
                    query=""
                    draw()
                },d(48),d(48))
                rail.put(icon("add","Add music",SOFT){importMenu()},d(46),d(46))
            }
            if(at==Pane.LISTS)rail.put(icon("add","New playlist",SOFT){newList()},d(46),d(46))
        } else {
            rail.put(icon(if(at==Pane.NOW)"down" else "back","Back"){back()},d(46),d(46))
            rail.space(4)
            rail.put(single(when(at){
                Pane.QUEUE->"Up next"
                Pane.NOW->"Now playing"
                Pane.WORDS->"Lyrics"
                else->groupName
            },18,INK,true),0,WRAP,1f)
            if(at==Pane.NOW || at==Pane.WORDS) rail.put(icon("more","Song options"){
                songActions(engine.current!!)
            },d(46),d(46))
            if(at==Pane.LIST) rail.put(icon("more","Playlist options"){listActions(groupName)},d(46),d(46))
            if(at==Pane.QUEUE) rail.put(icon("remove","Clear queue"){
                confirm("Clear the queue?","Playback will stop.","Clear"){engine.stopPlayback();back()}
            },d(46),d(46))
        }
        if(scanning!=null) {
            sheet.space(20)
            sheet.put(ProgressBar(this),MATCH,d(38))
            sheet.heading(scanMessage)
            sheet.put(btn("Cancel import"){cancelScan()})
            return
        }
        when(at) {
            Pane.LIBRARY,Pane.LISTS,Pane.LIST,Pane.GROUP,Pane.QUEUE -> browse(engine)
            Pane.NOW -> now(engine)
            Pane.WORDS -> lyrics(engine)
            Pane.GAMES -> games()
        }
        if(at!=Pane.NOW && !(searchBox && at==Pane.LIBRARY)) navigation(engine,top)
        if(preserve && at!=Pane.WORDS) {
            list?.setSelectionFromTop(oldIndex,oldTop)
            if(oldY>0)scroll.post{scroll.scrollTo(0,oldY)}
        }
    }
    private var painted=false
    private fun useList(header:View?=null):ListView {
        page.removeView(scroll)
        val v=ListView(this).apply {
            divider=null
            setPadding(d(13),0,d(13),d(12))
            clipToPadding=false
            isVerticalScrollBarEnabled=false
            if(header!=null)addHeaderView(header,null,false)
        }
        page.addView(v,1,LinearLayout.LayoutParams(MATCH,0,1f))
        list=v
        return v
    }
    private fun navigation(engine:Playback,top:Boolean){
        val bottom=col()
        val current=engine.current
        if(current!=null) {
            val mini=row().apply {
                setPadding(d(8),d(7),d(4),d(7))
                tap(SOFT,15){navigate(Pane.NOW)}
                put(Cover(current,9),d(42),d(42))
                space(11)
                put(col().apply {
                    put(single(current.title,15,INK,true))
                    space(3)
                    put(single(current.artist,12,SUB))
                },0,WRAP,1f)
                put(toggle(engine,false),d(46),d(46))
                put(icon("next","Next track"){engine.next()},d(46),d(46))
            }
            bottom.put(mini)
            if(top) bottom.space(6)
        }
        if(top) bottom.put(row().apply {
            listOf(Triple(Pane.LIBRARY,"music","Library"),Triple(Pane.LISTS,"queue","Playlists"),Triple(Pane.GAMES,"game","Game")).forEach { (p,shape,title) ->
                val tint=if(p==at)ACID else SUB
                put(col().apply {
                    gravity=Gravity.CENTER
                    setPadding(0,d(6),0,d(4))
                    put(Glyph(shape,tint,23),d(24),d(24))
                    space(4)
                    put(single(title,12,tint,true).apply{gravity=Gravity.CENTER},MATCH)
                    tap(PAPER){navigate(p,true)}
                    contentDescription=title
                    isSelected=p==at
                    isFocusable=true
                },0,WRAP,1f)
            }
        })
        foot.setPadding(d(14),d(5),d(14),d(8))
        foot.put(bottom)
    }

    private fun toggle(engine:Playback,big:Boolean) =
        icon(if(engine.playing)"pause" else "play",if(engine.playing)"Pause" else "Play",
            if(big)ACID else Color.TRANSPARENT,if(big)PAPER else INK,if(big)34 else 24){engine.toggle()}

    private fun browse(engine:Playback){
        val all=catalog.songs
        if(at==Pane.LIBRARY && all.isEmpty()){
            sheet.space(18)
            sheet.put(Cover(null,24),MATCH,d(164))
            sheet.space(20)
            sheet.eyebrow("On this device")
            sheet.heading("Your music, by touch")
            sheet.note("Play full tracks, read two languages together, or guess a familiar song by its vibration.")
            sheet.space(22)
            sheet.put(btn("Choose a music folder",ACID){chooseFiles(2)})
            sheet.space(9)
            sheet.put(btn("Add local files"){chooseFiles(1)})
            sheet.space(15)
            sheet.note("WAV, MP3 and FLAC. Read access only to the files or folder you choose.")
            sheet.space(12)
            sheet.put(btn("Open the original vibration lab",PAPER,ACID){enterGame()})
            return
        }
        val browser=at==Pane.LIBRARY
        val grouped=browser && field>0
        val header=col().apply { setPadding(d(5),d(9),d(5),d(6)) }
        if(at==Pane.LISTS) {
            header.heading("Playlists")
            if(catalog.lists.isEmpty()){
                header.note("Build a set of familiar tracks for listening or guessing. Five songs unlock the game.")
                header.space(20)
                header.put(btn("New playlist",ACID){newList()})
            }
        }
        val area=useList()
        fun source()=when(at){
            Pane.GROUP -> all.filter {group(it)==groupName}
            Pane.LIST -> all.inList(groupName)
            Pane.QUEUE -> engine.queue.toList()
            Pane.LIBRARY -> all.filter(::matches).sortedBy {it.title.lowercase()}
            else -> emptyList()
        }
        var songs=source()
        val status=single("",14,SUB)
        val actions=row()
        val entries=object:BaseAdapter() {
            var items=emptyList<Entry>()
            override fun getCount()=items.size
            override fun getItem(position:Int)=items[position]
            override fun getItemId(position:Int)=position.toLong()
            override fun getView(position:Int,convert:View?,parent:ViewGroup):View {
                val holder=(convert?.tag as? Holder) ?: Holder()
                val e=items[position]
                val current=e.group==null && (if(at==Pane.QUEUE) engine.index==position else e.song?.uri==engine.current?.uri)
                holder.cover.bind(e.song)
                holder.title.text=e.label
                holder.title.setTextColor(if(current)ACID else INK)
                holder.artist.text=e.detail
                holder.duration.text=if(e.group==null && e.song!=null && e.song.duration>0)stamp(e.song.duration) else ""
                holder.root.tap(if(current)SOFT else PAPER,14){
                    if(e.group!=null){
                        groupName=e.group
                        navigate(if(at==Pane.LISTS)Pane.LIST else Pane.GROUP)
                    } else if(at==Pane.QUEUE) {
                        engine.jump(position)
                        navigate(Pane.NOW)
                    } else {
                        engine.play(songs,position)
                        navigate(Pane.NOW)
                    }
                }
                holder.control.visibility=if(grouped)View.GONE else View.VISIBLE
                holder.control.contentDescription="Options for ${e.label}"
                holder.control.setOnClickListener {
                    if(e.group!=null) listActions(e.group)
                    else if(e.song!=null)songActions(e.song,position)
                }
                return holder.root
            }
        }
        fun update(){
            songs=source()
            entries.items=when{
                at==Pane.LISTS -> catalog.lists.map{(key,links)->
                    Entry(key,"${links.size} tracks",all.firstOrNull {it.uri==links.firstOrNull()},key)
                }
                grouped -> songs.groupBy(::group).entries.sortedBy{it.key.lowercase()}.map { (key,tracks)->
                    Entry(key,"${tracks.size} tracks",tracks.first(),key)
                }
                else -> songs.map { Entry(it.title,it.artist,it) }
            }
            status.text=if(songs.isEmpty())"No tracks" else "${songs.size} track${if(songs.size==1)"" else "s"}"
            actions.visibility=if(songs.isEmpty())View.GONE else View.VISIBLE
            entries.notifyDataSetChanged()
        }
        var edit:EditText?=null
        if(browser) {
            if(searchBox) {
                edit=EditText(this).apply {
                    setSingleLine(true)
                    hint="Search titles, artists or folders"
                    setHintTextColor(SUB)
                    setTextColor(INK)
                    textSize=15f
                    setText(query)
                    setSelection(query.length)
                    setPadding(d(15),0,d(15),0)
                    background=box(SOFT,14)
                    addTextChangedListener(object:TextWatcher {
                        override fun beforeTextChanged(s:CharSequence?,st:Int,n:Int,a:Int){}
                        override fun onTextChanged(s:CharSequence?,st:Int,b:Int,count:Int){}
                        override fun afterTextChanged(s:Editable?) {query=s.toString(); update();area.setSelection(0)}
                    })
                }
                header.put(edit,MATCH,d(49))
                header.space(6)
            }else header.heading("Library")
            val tabs=row()
            listOf("Songs","Albums","Artists","Folders").forEachIndexed { i,title ->
                tabs.put(btn(title,if(field==i) SOFT else PAPER,if(field==i) ACID else SUB,size=13){
                    field=i;draw()
                }.apply{setPadding(0,d(8),0,d(8));isSelected=i==field},0,WRAP,1f)
            }
            header.put(tabs)
            header.space(8)
        }
        if(at!=Pane.LISTS) {
            if(at==Pane.LIST) {
                header.put(btn("Add songs   +", SOFT,ACID){pickSongs(groupName)})
                header.space(8)
            }
            header.put(row().apply {
                put(status,0,WRAP,1f)
                if(at!=Pane.QUEUE) {
                    actions.put(icon("game","Choose songs for game",PAPER,ACID){chooseGame(songs)},d(48),d(48))
                    actions.space(5)
                    actions.put(icon("shuffle","Shuffle songs",SOFT,INK,21){
                        if(songs.isNotEmpty()) {engine.shuffle=true;engine.play(songs,songs.indices.random())}
                    },d(46),d(46))
                    actions.space(8)
                    actions.put(icon("play","Play songs",ACID,PAPER,22){
                        if(songs.isNotEmpty()) {engine.shuffle=false;engine.play(songs,0)}
                    },d(46),d(46))
                    put(actions,WRAP)
                } else put(btn("Save playlist",SOFT,ACID){newList(songs.map{it.uri})},WRAP)
            })
        }
        // Keep search outside the recycling list so filtering never steals keyboard focus.
        if(edit!=null) {
            header.removeView(edit)
            page.addView(edit,1,LinearLayout.LayoutParams(MATCH,d(48)).apply {leftMargin=d(16); rightMargin=d(16)})
        }
        area.addHeaderView(header,null,false)
        area.adapter=entries
        update()
        edit?.apply {
            requestFocus()
            post { if(isAttachedToWindow)getSystemService(android.view.inputmethod.InputMethodManager::class.java)?.showSoftInput(this,0) }
        }
    }
    private inner class Holder {
        val cover=Cover(null,9)
        val title=single("",16,INK,true)
        val artist=single("",13,SUB)
        val duration=single("",12,SUB)
        val control=icon("more","Options",tint=SUB,scale=20){}
        val root=row().apply{
            tag=this@Holder
            setPadding(d(5),d(8),0,d(8))
            put(cover,d(49),d(49))
            space(13)
            put(col().apply {put(title);space(4);put(artist)},0,WRAP,1f)
            space(6)
            put(duration,WRAP)
            put(control,d(46),d(46))
        }
    }

    private fun songActions(song:Song,index:Int=-1) {
        val engine=player?:return
        val options=mutableListOf<Pair<String,()->Unit>>()
        if(at==Pane.QUEUE && index>=0)options+= "Remove from queue" to { engine.remove(index) }
        if(at==Pane.LIST && index>=0)options+= "Remove from playlist" to {
            val key=groupName
            val updated=catalog.lists[key].orEmpty().toMutableList()
            if(index in updated.indices){updated.removeAt(index);mutate({catalog.saveList(key,updated)})}
        }
        options+="Play next" to {engine.enqueue(song,true);say("Playing next")}
        options+="Add to queue" to {engine.enqueue(song,false);say("Added to queue")}
        options+="Add to playlist" to {addToList(song)}
        options+="Track details" to {
            AlertDialog.Builder(this).setTitle(song.title)
                .setMessage(listOf(song.artist,song.album,song.folder,stamp(song.duration)).joinToString("\n"))
                .setPositiveButton("Done",null).show()
        }
        if(at!=Pane.QUEUE)options+="Forget track" to {
            confirm("Forget ${song.title}?","Remove this library entry, its lyrics and playlist entries. The source file stays intact.","Forget"){
                mutate({catalog.forget(song)}){
                    for(i in engine.queue.indices.reversed()) if(engine.queue[i].uri==song.uri)engine.remove(i)
                    draw()
                }
            }
        }
        menu(song.title,options.map{it.first}){options[it].second()}
    }
    private fun newList(uris:List<String> = emptyList()){
        val input=EditText(this).apply{hint="Playlist name";setSingleLine(true)}
        AlertDialog.Builder(this).setTitle("New playlist").setView(input)
            .setPositiveButton("Create"){_,_->
                val name=input.text.toString().trim()
                if(name.isBlank() || name in catalog.lists){say("Choose a new playlist name.");return@setPositiveButton}
                mutate({catalog.saveList(name,uris)}){
                    if(uris.isEmpty() && catalog.songs.isNotEmpty())pickSongs(name)
                    else say("Saved $name")
                    draw(true)
                }
            }.setNegativeButton("Cancel",null).show()
    }
    private fun pickSongs(name:String){
        val songs=catalog.songs
        if(songs.isEmpty()){importMenu();return}
        val checked=BooleanArray(songs.size)
        AlertDialog.Builder(this).setTitle("Add to $name")
            .setMultiChoiceItems(songs.map{"${it.title} · ${it.artist}"}.toTypedArray(),checked){_,i,on->checked[i]=on}
            .setPositiveButton("Add"){_,_->
                val added=songs.filterIndexed{i,_->checked[i]}.map{it.uri}
                mutate({catalog.saveList(name,catalog.lists[name].orEmpty()+added)})
            }.setNegativeButton("Cancel",null).show()
    }
    private fun addToList(song:Song){
        val keys=catalog.lists.keys.toList()
        if(keys.isEmpty()){newList(listOf(song.uri));return}
        menu("Add to playlist",keys+"New playlist…"){i->
            val name=keys.getOrNull(i)
            if(name==null)newList(listOf(song.uri))
            else mutate({catalog.saveList(name,catalog.lists[name].orEmpty()+song.uri)}){say("Added to $name");draw(true)}
        }
    }
    private fun listActions(name:String){
        menu(name,listOf("Add songs","Play guessing game","Delete playlist")){ i->when(i){
            0->pickSongs(name)
            1->chooseGame(catalog.songs.inList(name))
            else->confirm("Delete $name?","Only this playlist will be removed.","Delete"){
                mutate({catalog.deleteList(name)}){if(at==Pane.LIST)back() else draw()}
            }
        }}
    }

    private fun now(engine:Playback){
        val song=engine.current?:return
        val cfg=resources.configuration
        val size=minOf(cfg.screenWidthDp-56,(cfg.screenHeightDp*.38f).toInt().coerceAtLeast(155),400)
        sheet.apply {
            space(10)
            put(col().apply {
                gravity=Gravity.CENTER
                put(Cover(song,22),d(size),d(size))
            })
            space(21)
            put(row().apply {
                put(col().apply {
                    put(txt(song.title,25,INK,true).apply {maxLines=2;ellipsize=android.text.TextUtils.TruncateAt.END})
                    space(5)
                    put(single(song.artist+"  ·  "+song.album,14,SUB))
                },0,WRAP,1f)
                put(icon("add","Add to playlist",SOFT,ACID){addToList(song)},d(45),d(45))
            })
            space(8)
            val elapsed=single(stamp(engine.position),13,SUB)
            val total=single(stamp(engine.duration),13,SUB)
            var dragging=false
            val seek=SeekBar(this@MainActivity).apply{
                contentDescription="Seek through song"
                max=engine.duration.toInt().coerceAtLeast(1)
                progress=engine.position.toInt()
                progressTintList=ColorStateList.valueOf(ACID)
                thumbTintList=ColorStateList.valueOf(ACID)
                setPadding(d(10),0,d(10),0)
                setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener{
                    override fun onProgressChanged(s:SeekBar,v:Int,byUser:Boolean) {
                        if(byUser){elapsed.text=stamp(v.toLong());if(!dragging)engine.seek(v.toLong())}
                    }
                    override fun onStartTrackingTouch(s:SeekBar){dragging=true}
                    override fun onStopTrackingTouch(s:SeekBar){dragging=false;engine.seek(s.progress.toLong())}
                })
            }
            put(seek,MATCH,d(37))
            put(row().apply{
                put(elapsed,0,WRAP,1f)
                put(single("${engine.index+1} of ${engine.queue.size}",12,SUB),WRAP)
                put(total.apply{gravity=Gravity.END},0,WRAP,1f)
            })
            tick={position,length->
                if(!dragging) {
                    seek.max=length.toInt().coerceAtLeast(1)
                    seek.progress=position.toInt()
                    elapsed.text=stamp(position)
                    total.text=stamp(length)
                }
            }
            space(15)
            put(row().apply {
                put(icon("shuffle","Shuffle",tint=if(engine.shuffle)ACID else SUB){
                    engine.shuffle=!engine.shuffle
                    say(if(engine.shuffle)"Shuffle on" else "Shuffle off")
                },0,d(52),1f)
                put(icon("prev","Previous or restart",scale=29){engine.previous()},0,d(58),1f)
                space(8)
                put(toggle(engine,true),d(69),d(69))
                space(8)
                put(icon("next","Next track",scale=29){engine.next()},0,d(58),1f)
                put(icon(if(engine.repeatMode==2)"one" else "repeat","Repeat",tint=if(engine.repeatMode>0)ACID else SUB){
                    engine.repeatMode=(engine.repeatMode+1)%3
                    say(listOf("Repeat off","Repeat all","Repeat one")[engine.repeatMode])
                },0,d(52),1f)
            })
            space(22)
            put(row().apply {
                put(btn("Lyrics",SOFT,INK){navigate(Pane.WORDS)},0,WRAP,1f)
                space(8)
                put(btn("Queue",SOFT,INK){navigate(Pane.QUEUE)},0,WRAP,1f)
                space(8)
                put(icon("replay","Restart song",SOFT){engine.seek(0)},d(49),d(49))
            })
        }
    }
    private fun lyrics(engine:Playback){
        val song=engine.current?:return
        val intro=col().apply{
            space(4)
            put(single(song.title,19,INK,true))
            space(9)
            pair(btn("Original",SOFT,ACID){textMenu(song,false)},btn("Translation",SOFT,BLUE){textMenu(song,true)})
            space(12)
        }
        val area=useList(intro)
        worker.execute {
            val rows=runCatching{catalog.lyrics(song)}.getOrDefault(emptyList())
            runOnUiThread {
                if(isDestroyed || list!==area) return@runOnUiThread
                if(rows.isEmpty()){
                    intro.space(19)
                    intro.eyebrow("Two languages")
                    intro.heading("Read along")
                    intro.note("Attach a local LRC or text file in each language. Timed lines follow playback. Plain text pairs by line number.")
                    intro.space(16)
                    intro.note("Files are copied into this app for this song only. No lyrics are downloaded.")
                }
                var active=-1
                var auto=true
                val adapter=object:BaseAdapter(){
                    override fun getCount()=rows.size
                    override fun getItem(position:Int)=rows[position]
                    override fun getItemId(position:Int)=position.toLong()
                    override fun getView(position:Int,convert:View?,parent:ViewGroup):View {
                        val l=rows[position]
                        val highlight=active==position
                        return row().apply {
                            gravity=Gravity.TOP
                            setPadding(d(9),d(12),d(9),d(12))
                            put(txt(l.original,17,if(highlight)ACID else INK,true),0,WRAP,1f)
                            space(12)
                            put(txt(l.translation,17,if(highlight)BLUE else SUB),0,WRAP,1f)
                            if(l.ms>=0L)tap(if(highlight)SOFT else PAPER,11){auto=true;engine.seek(l.ms)}
                        }
                    }
                }
                area.adapter=adapter
                area.setOnScrollListener(object:AbsListView.OnScrollListener {
                    override fun onScrollStateChanged(view:AbsListView,state:Int){
                        if(state==AbsListView.OnScrollListener.SCROLL_STATE_TOUCH_SCROLL)auto=false
                    }
                    override fun onScroll(view:AbsListView,first:Int,visible:Int,total:Int){}
                })
                val timed=rows.withIndex().filter{it.value.ms>=0}.sortedBy{it.value.ms}
                tick={position,_->
                    val i=timed.binarySearchBy(position){it.value.ms}
                    val next=timed.getOrNull(if(i>=0)i else -i-2)?.index?:-1
                    if(next!=active){
                        active=next
                        adapter.notifyDataSetChanged()
                        if(active>=0 && auto && active+1 !in area.firstVisiblePosition..(area.lastVisiblePosition-1))
                            area.setSelectionFromTop(active+1,d(90))
                    }
                }
                tick?.invoke(engine.position,engine.duration)
            }
        }
    }
    private fun textMenu(song:Song,translation:Boolean){
        val type=if(translation)"translation" else "original"
        menu("Local $type",listOf("Choose LRC or text file","Remove $type")){ i->
            if(i==0){
                selectedTextSong=song.uri
                chooseFiles(if(translation)4 else 3)
            } else confirm("Remove $type?","Only the attached copy will be removed.","Remove"){
                mutate({catalog.clearText(song,translation)})
            }
        }
    }

    private fun games(){
        val songs=catalog.songs
        sheet.apply {
            space(12)
            put(col().apply{
                background=box(SOFT,24)
                setPadding(d(20),d(22),d(20),d(19))
                put(Glyph("game",ACID,55),d(55),d(55))
                space(16)
                put(txt("Name that vibration",25,INK,true))
                space(7)
                note("Pick 5–10 familiar tracks. Practice each clip, then try a quick round or a full blind test.")
                space(19)
                put(btn(if(songs.size>=5)"Choose songs" else "Add local music",ACID){
                    if(songs.size>=5)chooseGame(songs) else importMenu()
                })
            })
            space(16)
            put(btn("Original vibration lab",SOFT,INK){enterGame()})
            space(10)
            note("Your original clips, diagnostics, comfort setting and 0.1 blind test are here.")
            if(catalog.lists.isNotEmpty()){
                space(24)
                eyebrow("From playlists")
                for((name,links) in catalog.lists){
                    space(8)
                    put(btn("$name   ·   ${links.size}"){chooseGame(songs.inList(name))})
                }
            }
        }
    }
    private fun chooseGame(source:List<Song>){
        val songs=source.distinctBy {it.uri}
        if(songs.size<5){
            say("Choose a group with at least five different tracks.")
            return
        }
        val checks=BooleanArray(songs.size){songs.size<=10}
        val dialog=AlertDialog.Builder(this)
            .setTitle("Pick 5–10 familiar tracks")
            .setMultiChoiceItems(songs.map{"${it.title} · ${it.artist}"}.toTypedArray(),checks){_,i,value->checks[i]=value}
            .setNegativeButton("Cancel",null).setPositiveButton("Practice",null).show()
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
            val chosen=songs.filterIndexed{i,_->checks[i]}
            if(chosen.size !in 5..10)say("Select between five and ten tracks.")
            else {dialog.dismiss();enterGame(chosen)}
        }
    }
    private fun enterGame(selection:List<Song> = emptyList()){
        val engine=player?:return
        engine.silenceForGame()
        startActivity(Intent(this,GameActivity::class.java).apply {
            if(selection.isNotEmpty())putStringArrayListExtra("songs",ArrayList(selection.map{it.uri}))
        })
    }
}
