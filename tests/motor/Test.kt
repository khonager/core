import dev.musicrumble.*
import android.content.Context
import android.os.*
fun main(){
    val pair = listOf(Pulse(0,60,1f,0f),Pulse(3000,70,1f,1f))
    for (v in listOf(null,Vibrator(exists=false))) {
        val m=Motor(Context(v))
        check(!m.available && !m.play(pair,80) && m.route=="No motor")
        m.stop()
    }
    println("PASS absent service and no vibrator")
    val v=Vibrator()
    val m=Motor(Context(v))
    check(m.available && m.play(pair,100))
    check(m.route=="Frequency")
    val effect=v.last!!
    check(effect.kind=="freq" && effect.times.sum()==3070L && effect.hz.first()==105f && effect.hz.last()==185f)
    check(effect.drive.first()>effect.drive[effect.drive.lastIndex-1])
    check(m.report.contains("105–185"))
    println("PASS API 36 reported frequencies, response-aware attenuation, long gap, elapsed time")
    SystemClock.now+=22
    m.stop()
    check(v.last==null && v.cancels>=2)
    check(m.play(pair, 80))
    check(v.last!!.times.first()==30L && v.last!!.drive.first()==0)
    check(!m.play(pair, 0) && v.last==null)
    println("PASS stop, restart quiet interval, zero comfort")
    for (v2 in listOf(Vibrator(freq=false),Vibrator(envelope=false),Vibrator(reject=true))) {
        val m2=Motor(Context(v2))
        check(m2.play(pair,100) && v2.last!!.kind=="amplitude" && m2.route=="Amplitude")
    }
    val tooClose=listOf(Pulse(0,20,1f,0f),Pulse(50,25,1f,1f))
    SystemClock.now+=5000
    check(m.play(tooClose,70) && m.route=="Amplitude")
    check(v.last!!.times.toList()==listOf(0L,20L,30L,25L))
    println("PASS API 36 missing curve, unsupported, rejected, envelope cannot fit")
    val stress=(0 until 200).map{Pulse(it*180,175,2f,-1f)}
    val devices=listOf(Vibrator(),Vibrator(amplitude=false))
    for(api in listOf(26,31,33,35)) for (v3 in devices) {
        Build.VERSION.SDK_INT=api
        val m3=Motor(Context(v3))
        check(m3.play(stress,150))
        val e=v3.last!!
        val active=e.times.filterIndexed{i,_ -> i%2==1}
        val rests=e.times.filterIndexed{i,_ -> i%2==0}.drop(1)
        check(e.kind==(if(v3.amplitude)"amplitude" else "timing"))
        check(e.times.sum()<=6000 && active.sum()<=2100)
        check(active.all{it in 20L..145L} && rests.all{it>=30L})
        check(e.drive.all{it in 0..189})
        check(!m3.play(emptyList(), 70))
        check(!m3.play(listOf(Pulse(0,100,Float.NaN,0f),Pulse(6000,35,1f,0f)),80))
    }
    println("PASS API 26/31/33/35 waveform & on/off, duration, rest, duty, invalid inputs")
    Build.VERSION.SDK_INT=36
    var frequency=0
    var waveform=0
    for (index in Dsp.names.indices) {
        for ((_,pattern) in Dsp.analyze(Dsp.fixture(index))) {
            SystemClock.now+=6030
            check(m.play(pattern,65))
            if (m.route=="Frequency") frequency++ else waveform++
        }
    }
    check(frequency>0)
    println("PASS built-in signals on simulated API 36 at 20 ms minimum transition, $frequency frequency and $waveform fallback")
}
