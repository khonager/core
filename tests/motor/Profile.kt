package android.os.vibrator
import android.util.Range
class VibratorFrequencyProfile {
    val maxOutputAccelerationGs = 2f
    val minFrequencyHz = 90f
    val maxFrequencyHz = 225f
    fun getFrequencyRange(min: Float):Range<Float> { check(min>=1.19f); return Range(105f,185f) }
    fun getOutputAccelerationGs(hz:Float):Float {
        check(hz in 105f..185f)
        return if(hz<150f) 1.2f else 2f
    }
}
class VibratorEnvelopeEffectInfo {
    val minControlPointDurationMillis=20L
    val maxControlPointDurationMillis=1000L
    val maxSize=16
    val maxDurationMillis=16000L
}
