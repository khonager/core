package android.os
import android.media.AudioAttributes
import android.os.vibrator.*
class Build {
    companion object { @JvmField val MODEL="Fake" }
    class VERSION {
        companion object { @JvmField var SDK_INT=36; @JvmField val RELEASE="16" }
    }
}
object SystemClock {
    var now = 100L
    @JvmStatic fun elapsedRealtime()=now
}
class VibratorManager(val defaultVibrator: Vibrator?)
class Vibrator(
    val exists: Boolean=true,
    val amplitude: Boolean=true,
    val envelope: Boolean=true,
    val freq: Boolean=true,
    val reject: Boolean=false
) {
    var cancels = 0
    var last: VibrationEffect? = null
    fun hasVibrator()=exists
    fun hasAmplitudeControl()=amplitude
    fun areEnvelopeEffectsSupported()=envelope
    val envelopeEffectInfo = VibratorEnvelopeEffectInfo()
    val frequencyProfile = if (freq) VibratorFrequencyProfile() else null
    fun cancel(){ cancels++; last=null }
    fun vibrate(e: VibrationEffect, attrs: AudioAttributes){ check(Build.VERSION.SDK_INT <33); last=e }
    fun vibrate(e: VibrationEffect, attrs: VibrationAttributes){
        check(Build.VERSION.SDK_INT >=33)
        if (reject && e.kind=="freq") throw IllegalArgumentException()
        last=e
    }
}
class VibrationAttributes {
    companion object { @JvmStatic fun createForUsage(usage:Int)=VibrationAttributes() }
}
class VibrationEffect(val kind: String, val times: LongArray, val drive: IntArray, val hz: FloatArray) {
    companion object {
        @JvmStatic fun createWaveform(times:LongArray,drive:IntArray,repeat:Int):VibrationEffect {
            check(repeat<0)
            return VibrationEffect("amplitude",times,drive,floatArrayOf())
        }
        @JvmStatic fun createWaveform(times:LongArray,repeat:Int):VibrationEffect {
            check(repeat<0)
            return VibrationEffect("timing",times,intArrayOf(),floatArrayOf())
        }
    }
    class WaveformEnvelopeBuilder {
        val times=mutableListOf<Long>()
        val drive=mutableListOf<Int>()
        val hz=mutableListOf<Float>()
        fun setInitialFrequencyHz(f:Float):WaveformEnvelopeBuilder{ check(f in 105f..185f); return this }
        fun addControlPoint(a:Float,f:Float,ms:Long):WaveformEnvelopeBuilder {
            check(a in 0f..0.74f)
            check(f in 105f..185f)
            check(ms in 20L..1000L)
            times+=ms
            drive+=(a*255f).toInt()
            hz+=f
            return this
        }
        fun build():VibrationEffect {
            check(drive.last()==0)
            check(times.sum()<=6000)
            return VibrationEffect("freq",times.toLongArray(),drive.toIntArray(),hz.toFloatArray())
        }
    }
}
