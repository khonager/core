import dev.musicrumble.Media
import kotlin.math.*
import java.lang.reflect.InvocationTargetException

fun main() {
    val method = Media::class.java.getDeclaredMethod("resample", FloatArray::class.java)
    method.isAccessible = true
    fun resample(pcm:FloatArray) = method.invoke(Media, pcm) as ShortArray
    for (rate in listOf(8000,16000,22050,44100,48000,96000,192000)) {
        val tone=FloatArray(rate*6){ (0.25*sin(2*PI*1000*it/rate)).toFloat() }
        val stamp=System.nanoTime()
        val out=resample(tone)
        val ms=(System.nanoTime()-stamp)/1000000.0
        check(out.size==96000)
        val rms=sqrt(out.sumOf{it.toDouble()*it}/out.size)
        check(abs(rms-5792.6)<30)
        val spike=FloatArray(rate*6).apply { this[rate*3]=1f }
        val pos=resample(spike).withIndex().maxBy{it.value}.index
        check(abs(pos-48000)<=1)
        println("rate=$rate outputN=${out.size} rms=$rms peakFrame=$pos tookMS=$ms")
        if (rate>24000) {
            val mixed=FloatArray(rate*6){(tone[it]+0.25*sin(2*PI*11000*it/rate)).toFloat()}
            val filtered=resample(mixed)
            val delta = sqrt((100 until out.size-100).sumOf{ (out[it]-filtered[it]).toDouble().pow(2) }/(out.size-200))
            println(" alias RMS diff=$delta")
            check(delta<8)
        }
    }
    fun expect(data:FloatArray, expected:Class<*>) {
        try {
            resample(data)
            error("Expected failure")
        } catch(e:InvocationTargetException) {
            check(expected.isInstance(e.cause))
            println("expected ${e.cause}")
        }
    }
    expect(FloatArray(96000), IllegalArgumentException::class.java)
    expect(FloatArray(96000){0.01f}, IllegalArgumentException::class.java)
    Thread.currentThread().interrupt()
    expect(FloatArray(96000), InterruptedException::class.java)
}
