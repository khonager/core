package dev.musicrumble

import android.graphics.*
import android.view.*
import android.text.TextUtils
import android.widget.*
import android.util.LruCache
import java.util.concurrent.Executors
import kotlin.math.*

/** Presentation-only components. Album covers are sampled locally, never looked up remotely. */
abstract class Chrome : Surface() {
    protected val catalog by lazy { Catalog(applicationContext) }
    private val artWorker = Executors.newSingleThreadExecutor()
    private val bitmaps = object : LruCache<String, Bitmap>(12*1024*1024) {
        override fun sizeOf(key:String, value:Bitmap) = value.allocationByteCount
    }
    private val loadingArt=mutableMapOf<String, MutableList<java.lang.ref.WeakReference<Cover>>>()
    override fun onDestroy() {
        artWorker.shutdownNow()
        super.onDestroy()
    }
    protected fun single(value:String,size:Int=15,color:Int=INK,bold:Boolean=false) =
        txt(value,size,color,bold).apply {
            maxLines=1
            ellipsize=TextUtils.TruncateAt.END
        }

    protected fun icon(symbol:String, label:String, bg:Int=Color.TRANSPARENT, tint:Int=INK, scale:Int=24,
                       go:()->Unit) = Glyph(symbol,tint,scale).apply {
        contentDescription=label
        isFocusable=true
        tap(bg,48,go)
        if(bg==ACID) {
            background=android.graphics.drawable.RippleDrawable(android.content.res.ColorStateList.valueOf(0x33000000),box(ACID,50),box(WHITE,50))
        }
    }
    inner class Glyph(val mark:String,val tint:Int,val scale:Int) : View(this@Chrome) {
        private val paint=Paint(Paint.ANTI_ALIAS_FLAG).apply {
            strokeCap=Paint.Cap.ROUND
            strokeJoin=Paint.Join.ROUND
            color=tint
            strokeWidth=1.9f
        }
        override fun onDraw(c:Canvas) {
            val k=minOf(width/24f,height/24f,d(scale)/24f)
            c.translate(width/2f-12*k,height/2f-12*k)
            c.scale(k,k)
            fun line(a:Int,b:Int,x:Int,y:Int)=c.drawLine(a.toFloat(),b.toFloat(),x.toFloat(),y.toFloat(),paint)
            fun dot(x:Int,y:Int,r:Float=1.5f)=c.drawCircle(x.toFloat(),y.toFloat(),r,paint)
            fun tri(x:Int,y:Int=12,w:Int=11) {
                val r=w*.68f
                c.drawPath(Path().apply { moveTo(x.toFloat(),y-r);lineTo((x+w).toFloat(),y.toFloat());lineTo(x.toFloat(),y+r);close() },paint)
            }
            paint.style=Paint.Style.STROKE
            when(mark) {
                "add" -> { line(5,12,19,12);line(12,5,12,19) }
                "back" -> {line(5,12,19,12);line(5,12,12,5);line(5,12,12,19)}
                "down" -> {line(5,9,12,16);line(12,16,19,9)}
                "more" -> {paint.style=Paint.Style.FILL; for(x in listOf(5,12,19)) dot(x,12)}
                "search" -> {dot(10,10,6.8f);line(15,15,21,21)}
                "play" -> {paint.style=Paint.Style.FILL;tri(7,12,13)}
                "pause" -> {paint.strokeWidth=4.4f;line(8,6,8,18);line(16,6,16,18)}
                "prev","next" -> {
                    if(mark=="prev") c.scale(-1f,1f,12f,12f)
                    paint.style=Paint.Style.FILL;tri(5,12,11);paint.strokeWidth=3f;line(18,6,18,18)
                }
                "shuffle" -> {
                    line(3,6,6,6);line(6,6,9,9);line(3,18,6,18);line(6,18,16,6);line(16,6,21,6)
                    line(14,15,17,18);line(17,18,21,18)
                    for(y in listOf(6,18)){line(21,y,18,y-3);line(21,y,18,y+3)}
                }
                "repeat","one" -> {
                    line(3,10,3,7);line(3,7,6,5);line(6,5,19,5);line(19,5,16,2);line(19,5,16,8)
                    line(21,14,21,17);line(21,17,18,19);line(18,19,5,19);line(5,19,8,22);line(5,19,8,16)
                    if(mark=="one"){line(12,10,12,14);line(10,11,12,10)}
                }
                "music" -> {line(4,5,4,19);line(9,5,9,19);line(14,5,19,19)}
                "queue" -> {for(y in listOf(5,11,17))line(3,y,if(y==17)10 else 20,y);paint.style=Paint.Style.FILL;tri(15,17,6)}
                "game" -> {for((i,h) in listOf(2,6,9,4,2).withIndex())line(4+i*4,12-h,4+i*4,12+h)}
                "lyrics" -> {c.drawRoundRect(3f,4f,21f,18f,4f,4f,paint);line(8,18,6,21);line(7,9,17,9);line(7,13,13,13)}
                "check" -> {line(4,12,10,18);line(10,18,20,6)}
                "remove" -> {line(6,6,18,18);line(6,18,18,6)}
                "folder" -> {c.drawPath(Path().apply{moveTo(3f,5f);lineTo(9f,5f);lineTo(11f,8f);lineTo(21f,8f);lineTo(21f,19f);lineTo(3f,19f);close()},paint)}
                "replay" -> {c.drawArc(4f,4f,20f,20f,216f,302f,false,paint);line(4,3,4,9);line(4,9,10,9)}
            }
        }
    }

    inner class Cover(song: Song?, private val radius:Int=10) : View(this@Chrome) {
        private val path=Path()
        private val area=RectF()
        private val p=Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        private var image:Bitmap?=null
        private var seed = 0
        private var shade:Shader?=null
        var key:String=""
        init { bind(song) }
        fun bind(song: Song?) {
            seed=(song?.title?:"Rumble").hashCode() and 0x7fffffff
            key=song?.art.orEmpty()
            shade=null
            image=if(key.isEmpty())null else bitmaps.get(key)
            invalidate()
            if(song!=null && key.isNotEmpty() && image==null && !artWorker.isShutdown){
                val id=key
                val list=loadingArt.getOrPut(id){mutableListOf()}
                list.add(java.lang.ref.WeakReference(this))
                if(list.size>1)return
                artWorker.execute {
                    val bitmap=runCatching{catalog.artwork(song)}.getOrNull()
                    runOnUiThread {
                        val waiting=loadingArt.remove(id)
                        if(bitmap!=null && !isDestroyed) {
                            bitmaps.put(id,bitmap)
                            waiting?.forEach { ref -> ref.get()?.takeIf { it.key==id }?.apply { image=bitmap;invalidate() } }
                        }
                    }
                }
            }
        }
        override fun onSizeChanged(w:Int,h:Int,oldw:Int,oldh:Int) {
            area.set(0f,0f,w.toFloat(),h.toFloat())
            path.reset()
            path.addRoundRect(area,d(radius).toFloat(),d(radius).toFloat(),Path.Direction.CW)
            shade=null
        }
        override fun onDraw(c:Canvas) {
            c.save()
            c.clipPath(path)
            val img=image
            if(img!=null){
                val factor=max(width.toFloat()/img.width,height.toFloat()/img.height)
                val w=img.width*factor;val h=img.height*factor
                p.shader=null
                c.drawBitmap(img,null,RectF((width-w)/2,(height-h)/2,(width+w)/2,(height+h)/2),p)
            } else {
                val x=width/2f; val y=height/2f
                val swatches=arrayOf(0xffa89aff.toInt(),0xfff18167.toInt(),0xff82dce1.toInt(),0xfff4c163.toInt(),0xffbef274.toInt(),0xfffeb4db.toInt())
                val ink=swatches[seed%swatches.size]
                p.style=Paint.Style.FILL
                if(shade==null) shade=LinearGradient(0f,0f,width.toFloat(),height.toFloat(),ink,0xff253339.toInt(),Shader.TileMode.CLAMP)
                p.shader=shade
                c.drawRect(area,p)
                p.shader=null
                c.rotate((seed%70-35).toFloat(),x,y)
                p.color=0xb5121922.toInt()
                for(i in 0..6){
                    val offset=(i-3)*x*.32f
                    val dy=(.33f+.72f*abs(sin(i*1.4f+(seed%13))))*y
                    c.drawRoundRect(x+offset-x*.12f,y-dy,x+offset+x*.12f,y+dy,x*.13f,x*.13f,p)
                }
                p.color=ink;c.drawCircle(x,y,x*.27f,p)
                p.color=PAPER;c.drawCircle(x,y,x*.064f,p)
            }
            c.restore()
        }
    }
}
