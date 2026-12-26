package dev.musicrumble

import android.annotation.TargetApi
import android.content.Context
import android.media.AudioAttributes
import android.os.Build
import android.os.SystemClock
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import java.util.Locale
import kotlin.math.roundToInt

private const val WINDOW_MS = 6000
private const val ON_BUDGET_MS = 2100
private const val REST_MS = 30
private const val MAX_DRIVE = .74f

// Vendor services can throw even if Android advertises the capability.
private inline fun <T> probe(request: () -> T): T? = try {
    request()
} catch (_: RuntimeException) {
    null
} catch (_: LinkageError) {
    null
}

/** One foreground controller per activity. A successful request cannot prove motor motion. */
class Motor(context: Context) {
    private val vibrator = probe {
        if (Build.VERSION.SDK_INT >= 31) {
            context.getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            context.getSystemService(Vibrator::class.java)
        }
    }
    val available = probe { vibrator?.hasVibrator() } == true
    private val amplitude = available && probe { vibrator?.hasAmplitudeControl() } == true
    private val profile = if (available && Build.VERSION.SDK_INT >= 36) {
        probe { Envelopes.inspect(requireNotNull(vibrator)) }
    } else null
    private val fallback = if (amplitude) "Amplitude" else "Timing only"
    private var endMs = 0L

    var route: String = when {
        !available -> "No motor"
        profile != null -> "Frequency"
        else -> fallback
    }
        private set

    val report: String
        get() = buildString {
            append("${Build.MODEL} · Android ${Build.VERSION.RELEASE} · API ${Build.VERSION.SDK_INT}\n")
            if (!available) {
                append("No vibrator detected. Audio and previews still work.")
            } else {
                append("Output · $route\n")
                if (profile != null) {
                    append("Envelope · ${profile.low.roundToInt()}–${profile.high.roundToInt()} Hz")
                    append(" · ${String.format(Locale.US, "%.2f", profile.peak)} g peak\n")
                    append("${profile.minMs}–${profile.maxMs} ms per point · ${profile.size} per block\n")
                    append("Fallback · $fallback")
                } else {
                    append("Frequency control unavailable")
                }
                if (!amplitude) append("\nOn/off fallback uses fixed strength and shorter taps.")
            }
        }

    @Synchronized
    fun stop() {
        val now = SystemClock.elapsedRealtime()
        if (now < endMs) endMs = now
        if (available) probe { vibrator?.cancel() }
    }

    /** All routes share one bounded, one-shot sequence. No delayed callbacks can restart it. */
    @Synchronized
    fun play(pulses: List<Pulse>, comfort: Int): Boolean {
        stop()
        val motor = vibrator ?: return false
        if (!available || comfort <= 0) return false
        val rest = (endMs + REST_MS - SystemClock.elapsedRealtime()).coerceIn(0L, REST_MS.toLong())
        val safe = sanitize(pulses, rest.toInt())
        if (safe.isEmpty()) return false
        val gain = comfort.coerceAtMost(100) / 100f
        val finish = safe.last().let { it.start + it.duration }
        if (profile != null && Build.VERSION.SDK_INT >= 36) {
            val result = probe {
                val effect = Envelopes.build(motor, profile, safe, gain)
                submit(motor, effect)
                true
            }
            if (result == true) {
                route = "Frequency"
                val last = safe.last()
                endMs = SystemClock.elapsedRealtime() + last.start + maxOf(last.duration, 2 * profile.minMs)
                return true
            }
        }
        val success = probe {
            submit(motor, waveform(safe, gain, amplitude))
            true
        } == true
        if (success) {
            route = fallback
            endMs = SystemClock.elapsedRealtime() + finish
        }
        return success
    }

    @Suppress("DEPRECATION")
    private fun submit(motor: Vibrator, effect: VibrationEffect) {
        if (Build.VERSION.SDK_INT >= 33) {
            motor.vibrate(effect, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_MEDIA))
        } else {
            motor.vibrate(effect, AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build())
        }
    }
}

private fun sanitize(input: List<Pulse>, rest: Int): List<Pulse> {
    val result = ArrayList<Pulse>()
    var budget = ON_BUDGET_MS
    var next = 0
    // Input is already time ordered. Never move an overlapping pulse into a later beat.
    val shift = (rest - (input.firstOrNull()?.start ?: 0).coerceAtLeast(0)).coerceAtLeast(0)
    for (p in input) {
        if (p.start !in 0 until WINDOW_MS || p.duration <= 0 ||
            !p.strength.isFinite() || p.strength <= 0f || !p.tone.isFinite()) continue
        val start = p.start + shift
        if (start < next) continue
        val duration = minOf(p.duration.coerceIn(20, 145), budget, WINDOW_MS - start)
        if (duration < 20) break
        result += Pulse(start, duration, p.strength.coerceAtMost(1f), p.tone.coerceIn(0f, 1f))
        next = start + duration + REST_MS
        budget -= duration
    }
    return result
}

private fun waveform(pulses: List<Pulse>, gain: Float, variable: Boolean): VibrationEffect {
    val times = LongArray(2 * pulses.size)
    val drive = IntArray(times.size)
    var cursor = 0
    for ((i, p) in pulses.withIndex()) {
        // On fixed-strength devices reduce energized time. Android sets the actual amplitude.
        val duration = if (variable) p.duration else
            (p.duration * (.35f + .55f * gain)).roundToInt().coerceAtLeast(20)
        times[2 * i] = (p.start - cursor).toLong()
        times[2 * i + 1] = duration.toLong()
        drive[2 * i + 1] = (p.strength * gain * MAX_DRIVE * 255).roundToInt().coerceAtLeast(1)
        cursor = p.start + duration
    }
    return if (variable) VibrationEffect.createWaveform(times, drive, -1)
    else VibrationEffect.createWaveform(times, -1)
}

private data class Band(
    val low: Float, val high: Float, val peak: Float, val minMs: Int,
    val maxMs: Int, val size: Int, val maxTotal: Long
)

// Keep API 36 implementation types out of the controller's fields and method signatures.
@TargetApi(36)
private object Envelopes {
    fun inspect(motor: Vibrator): Band? {
        if (!motor.areEnvelopeEffectsSupported()) return null
        val info = motor.envelopeEffectInfo ?: return null
        val response = motor.frequencyProfile ?: return null
        val peak = response.maxOutputAccelerationGs
        if (!peak.isFinite() || peak <= 0f) return null
        val usable = response.getFrequencyRange(.60f * peak) ?: return null
        val lo = maxOf(usable.lower, response.minFrequencyHz)
        val hi = minOf(usable.upper, response.maxFrequencyHz)
        if (!lo.isFinite() || !hi.isFinite() || lo <= 0 || hi <= lo) return null
        val minMs = info.minControlPointDurationMillis
        val maxMs = info.maxControlPointDurationMillis
        if (minMs !in 1L..20L || maxMs < 145L || info.maxSize < 2) return null
        return Band(lo, hi, peak, minMs.toInt(), minOf(maxMs, WINDOW_MS.toLong()).toInt(),
            info.maxSize, info.maxDurationMillis)
    }

    fun build(motor: Vibrator, band: Band, pulses: List<Pulse>, gain: Float): VibrationEffect {
        val response = requireNotNull(motor.frequencyProfile)
        val builder = VibrationEffect.WaveformEnvelopeBuilder()
        var cursor = 0
        var active = 0
        for ((i, p) in pulses.withIndex()) {
            val hz = (band.low + p.tone * (band.high - band.low)).coerceIn(band.low, band.high)
            val capacity = response.getOutputAccelerationGs(hz)
            require(capacity.isFinite() && capacity > 0f)
            // Attenuate stronger areas of the response curve. Never boost past the comfort cap.
            val drive = p.strength * gain * MAX_DRIVE * minOf(1f, band.peak * .60f / capacity)
            if (i == 0) builder.setInitialFrequencyHz(hz)
            val gap = p.start - cursor
            if (gap > 0) {
                val parts = (gap + band.maxMs - 1) / band.maxMs
                require(gap / parts >= band.minMs)
                repeat(parts) { j ->
                    val duration = gap / parts + if (j < gap % parts) 1 else 0
                    builder.addControlPoint(0f, hz, duration.toLong())
                }
            }
            // Fit two ramps on slower actuators only when the entire pattern still fits.
            val duration = maxOf(p.duration, 2 * band.minMs)
            cursor = p.start + duration
            active += duration
            require(active <= ON_BUDGET_MS && cursor <= WINDOW_MS && cursor <= band.maxTotal)
            if (i < pulses.lastIndex) require(pulses[i + 1].start - cursor >= REST_MS)
            val attack = maxOf(band.minMs, minOf(20, duration / 3))
            val tail = duration - attack
            builder.addControlPoint(drive, hz, attack.toLong())
            if (tail >= band.minMs * 2) {
                builder.addControlPoint(drive, hz, (tail - band.minMs).toLong())
                builder.addControlPoint(0f, hz, band.minMs.toLong())
            } else {
                builder.addControlPoint(0f, hz, tail.toLong())
            }
        }
        // Android splits long lists across hardware blocks at maxSize. Keep one OS timeline.
        return builder.build()
    }
}

