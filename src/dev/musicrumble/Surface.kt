package dev.musicrumble

import android.app.Activity
import android.content.res.ColorStateList
import android.graphics.*
import android.graphics.drawable.*
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.view.*
import android.widget.*
import kotlin.math.*

const val INK = 0xfff4f6f2.toInt()
const val PAPER = 0xff111316.toInt()
const val SOFT = 0xff24282d.toInt()
const val ACID = 0xffcbfa75.toInt()
const val SUB = 0xffaab2ba.toInt()
const val MUTE = 0xffb5c3ba.toInt()
const val NIGHT = 0xff343a41.toInt()
const val WHITE = Color.WHITE
const val WRONG = 0xffffa687.toInt()
const val GOOD = 0xffcbfa75.toInt()
const val BLUE = 0xffa9baff.toInt()
const val SELECT = 0xff38482d.toInt()
const val MATCH = ViewGroup.LayoutParams.MATCH_PARENT
const val WRAP = ViewGroup.LayoutParams.WRAP_CONTENT

@Suppress("DEPRECATION")
abstract class Surface : Activity() {
    protected lateinit var sheet: LinearLayout
    protected lateinit var page: LinearLayout
    protected lateinit var rail: LinearLayout
    protected lateinit var foot: LinearLayout
    protected lateinit var scroll: ScrollView
    protected val density get() = resources.displayMetrics.density
    protected fun d(n: Int) = (n*density).roundToInt()
    protected val large get() = resources.configuration.fontScale > 1.14 || resources.configuration.screenWidthDp < 350
    protected fun col() = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    protected fun row() = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
    protected fun LinearLayout.put(v: View, w: Int=MATCH, h: Int=WRAP, weight: Float=0f) {
        addView(v, LinearLayout.LayoutParams(w, h, weight))
    }
    protected fun LinearLayout.space(n: Int) {
        if (orientation==LinearLayout.VERTICAL) put(Space(this@Surface), MATCH, d(n)) else put(Space(this@Surface), d(n), 1)
    }
    protected fun box(bg: Int, radius:Int=16) = GradientDrawable().apply {
        setColor(if(bg==INK) SOFT else bg)
        cornerRadius = d(radius).toFloat()
    }
    protected fun View.tap(bg: Int, radius: Int=16, handler: () -> Unit) {
        background = RippleDrawable(ColorStateList.valueOf(0x30bbbbbb),box(if(bg==ACID && this !is Button) SELECT else bg,radius),box(WHITE,radius))
        isSoundEffectsEnabled = false
        setOnClickListener { handler() }
    }
    protected fun txt(s:String, size:Int=15, color:Int=INK, bold:Boolean=false, mono:Boolean=false) =
        TextView(this).apply {
            text=s
            setTextColor(color)
            textSize=size.toFloat()
            typeface = Typeface.create(if (mono) "monospace" else if (bold) "sans-serif-medium" else "sans-serif",
                if(bold && size>=20) Typeface.BOLD else Typeface.NORMAL)
            includeFontPadding=false
            if (size>=20) letterSpacing = -.032f
            if (size in 13..17) setLineSpacing(d(2).toFloat(), 1f)
        }

    protected fun btn(s:String, bg:Int=SOFT, fg:Int=INK, enabled:Boolean=true, size:Int=15,
                      go:()->Unit) = Button(this).apply {
        setAllCaps(false)
        text=s
        gravity=Gravity.CENTER
        typeface=Typeface.create("sans-serif-medium",Typeface.NORMAL)
        textSize=size.toFloat()
        setTextColor(if(bg==INK || bg==ACID) PAPER else fg)
        letterSpacing=0f
        stateListAnimator = null
        minWidth=0
        minimumWidth=0
        setMinHeight(d(49))
        minimumHeight=d(49)
        setPadding(d(8),d(9),d(8),d(9))
        tap(if(bg==INK) ACID else bg,15,go)
        isEnabled=enabled
        if(!enabled) alpha=.48f
    }
    protected fun LinearLayout.eyebrow(label:String) {
        put(txt(label.uppercase(),12,SUB,true).apply { letterSpacing=.105f })
    }
    protected fun LinearLayout.note(s:String,color:Int=SUB) = put(txt(s,14,color))
    protected fun LinearLayout.heading(s:String) {
        space(8)
        put(txt(s,28,INK,true))
        space(8)
    }
    protected fun LinearLayout.pair(a:View,b:View) {
        put(row().apply { put(a,0,WRAP,1f); space(9); put(b,0,WRAP,1f) })
    }

    override fun onCreate(savedInstanceState:Bundle?) {
        super.onCreate(savedInstanceState)
        window.statusBarColor=PAPER
        window.navigationBarColor=PAPER
        window.decorView.systemUiVisibility = 0
        if(Build.VERSION.SDK_INT >= 30) window.setDecorFitsSystemWindows(false)
    }

    protected fun canvas() {
        page = col().apply { setBackgroundColor(PAPER) }
        rail = row().apply { setPadding(d(18),d(6),d(18),d(6)) }
        sheet = col().apply { setPadding(d(18),0,d(18),d(16)) }
        scroll = ScrollView(this).apply { addView(sheet); isVerticalScrollBarEnabled=false }
        foot = row().apply { setPadding(d(18),d(8),d(18),d(12)) }
        page.put(rail)
        page.put(scroll,MATCH,0,1f)
        page.put(foot)
        val frame = FrameLayout(this).apply {
            setBackgroundColor(PAPER)
            addView(page, FrameLayout.LayoutParams(MATCH, MATCH, Gravity.CENTER_HORIZONTAL))
            addOnLayoutChangeListener { v, _, _, _, _, _, _, _, _ ->
                val width = min(d(620), v.width - v.paddingLeft - v.paddingRight)
                if (width > 0 && page.layoutParams.width != width)
                    page.layoutParams = FrameLayout.LayoutParams(width,MATCH,Gravity.CENTER_HORIZONTAL)
            }
            if(Build.VERSION.SDK_INT >= 30) setOnApplyWindowInsetsListener { v, insets ->
                val pad = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout() or WindowInsets.Type.ime())
                v.setPadding(pad.left,pad.top,pad.right,pad.bottom)
                insets
            }
        }
        setContentView(frame)
    }
    protected fun logo() = ImageView(this).apply {
        setImageResource(resources.getIdentifier("icon", "drawable", packageName))
    }

    inner class Trace(private val pulses:List<Pulse>) : View(this@Surface) {
        var started = -1L
        private val pen = Paint(Paint.ANTI_ALIAS_FLAG)
        init { contentDescription = "Six-second vibration timeline, ${pulses.size} pulses" }
        override fun onDraw(c: Canvas) {
            val center = (height-d(22))/2f
            val base = (height-d(3)).toFloat()
            val w = width-d(5).toFloat()
            pen.textSize=d(11).toFloat()
            pen.typeface=Typeface.MONOSPACE
            pen.style=Paint.Style.FILL
            for (i in 0..6) {
                val x = d(2) + w*i/6
                pen.color=0xff405047.toInt()
                pen.strokeWidth = density
                c.drawLine(x,0f,x,center*2,pen)
                pen.color=MUTE
                pen.textAlign=when(i){0->Paint.Align.LEFT;6->Paint.Align.RIGHT;else->Paint.Align.CENTER}
                if(i%2==0) c.drawText("0${i}s",x,base,pen)
            }
            pen.color=0xff596960.toInt()
            for(i in 0..72) c.drawCircle(d(2)+w*i/72,center,density,pen)
            for (p in pulses) {
                val x = d(2) + w*p.start/6000f
                val radius = max(1.6f*density, p.duration*w/12000f)
                val h = (.11f + .86f*p.strength) * center
                pen.color=ACID
                c.drawRoundRect(x,center-h,min(width.toFloat(),x+2*radius),center+h,radius,radius,pen)
            }
            val elapsed = SystemClock.elapsedRealtime() - started
            if(started>=0 && elapsed < 6000) {
                pen.color=WHITE
                val x = d(2)+w*elapsed/6000f
                c.drawLine(x,0f,x,center*2,pen)
                postInvalidateOnAnimation()
            }
        }
    }

    inner class Symbol(private val mode:Mode): View(this@Surface) {
        private val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply { color=INK; strokeCap=Paint.Cap.ROUND }
        private val levels = when(mode) {
            Mode.ONSET -> listOf(1f,0f,.45f,0f,1f,0f,.45f)
            Mode.BASS -> listOf(.2f,.9f,.9f,.2f,.55f,.55f,.2f)
            Mode.FLUX -> listOf(.22f,.7f,.7f,.06f,1f,.14f,.5f)
            Mode.CONTOUR -> listOf(.1f,.3f,.6f,1f,.65f,.4f,.1f)
            Mode.HYBRID -> listOf(.15f,.6f,.2f,1f,.8f,.3f,.55f)
        }
        override fun onDraw(c: Canvas) {
            val step=min(width/9f,4.7f*density)
            pen.strokeWidth=step*.6f
            levels.forEachIndexed { i,f ->
                val x=width/2f+(i-3)*step
                val dy=height*.4f*f
                c.drawLine(x,height/2f-dy,x,height/2f+dy+.1f,pen)
            }
        }
    }
}
