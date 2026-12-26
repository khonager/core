package dev.musicrumble

import java.util.concurrent.CancellationException
import kotlin.math.*

enum class Mode(val label: String, val hint: String) {
    ONSET("Onsets", "A short tap for each jump in loudness."),
    BASS("Bass", "Longer impacts follow low drum and bass attacks."),
    FLUX("Texture", "New lows thump, mids tap and bright sounds tap twice."),
    CONTOUR("Contour", "Higher tones feel shorter and sharper. Pitch is estimated."),
    HYBRID("Hybrid", "Bass accents anchor the changing pitch pattern.")
}

data class Pulse(val start: Int, val duration: Int, val strength: Float, val tone: Float)

/** Offline analysis of up to six seconds of signed 16-bit mono audio. All times in ms. */
object Dsp {
    const val RATE = 16000
    const val MS = 6000
    private const val STEP = 10
    private const val HOP = RATE * STEP / 1000
    private const val N = 512
    private val hann = DoubleArray(N) { 0.5 - 0.5 * cos(2 * PI * it / (N - 1)) }
    private val re = DoubleArray(N / 2) { cos(2 * PI * it / N) }
    private val im = DoubleArray(N / 2) { -sin(2 * PI * it / N) }
    private val reversed = IntArray(N) { Integer.reverse(it) ushr 23 }

    private fun checkpoint() {
        if (Thread.currentThread().isInterrupted) throw CancellationException()
    }

    private class Features(val n: Int) {
        val env = DoubleArray(n)
        val rises = Array(3) { DoubleArray(n) }
        val bassShare = DoubleArray(n)
        val flux = DoubleArray(n)
        val pitch = DoubleArray(n)
        var peak = 0.0
    }

    private fun spectrum(pcm: ShortArray, length: Int, f: Features) {
        // A 32 ms Hann frame centered every 10 ms. Sum positive bin changes
        // before pooling into bands so a pitch swap can survive equal loudness.
        val x = DoubleArray(N)
        val y = DoubleArray(N)
        val prev = DoubleArray(N / 2)
        var prevEnv = 0.0
        for (frame in 0 until f.n) {
            checkpoint()
            val pos = frame * HOP
            var power = 0.0
            for (i in pos until min(length, pos + HOP)) {
                val s = pcm[i].toDouble()
                power += s * s
            }
            val level = sqrt(power / HOP)
            f.peak = max(f.peak, level)
            f.env[frame] = max(0.0, level - prevEnv)
            prevEnv = 0.4 * prevEnv + 0.6 * level
            for (i in 0 until N) {
                val sample = pos - N / 2 + i
                x[reversed[i]] = if (sample in 0 until length) pcm[sample] * hann[i] else 0.0
                y[i] = 0.0
            }
            var half = 1
            while (half < N) {
                val stride = N / (half * 2)
                for (start in 0 until N step half * 2) {
                    for (k in 0 until half) {
                        val a = start + k
                        val b = a + half
                        val w = k * stride
                        val xr = re[w] * x[b] - im[w] * y[b]
                        val yr = im[w] * x[b] + re[w] * y[b]
                        x[b] = x[a] - xr
                        y[b] = y[a] - yr
                        x[a] += xr
                        y[a] += yr
                    }
                }
                half *= 2
            }
            var lowPower = 0.0
            var totalPower = 0.0
            for (k in 1 until N / 2) {
                val mag = sqrt(x[k] * x[k] + y[k] * y[k]) / (N / 4)
                val delta = max(0.0, mag - prev[k])
                prev[k] = mag
                val band = when {
                    k <= 4 -> 0  // 31–125 Hz
                    k <= 44 -> 1 // 156–1375 Hz
                    else -> 2
                }
                f.rises[band][frame] += delta * delta
                if (band == 0) lowPower += mag * mag
                totalPower += mag * mag
            }
            f.bassShare[frame] = lowPower / max(1.0, totalPower)
            for (band in f.rises) {
                band[frame] = sqrt(band[frame])
                f.flux[frame] += band[frame]
            }
        }
    }

    // Approximate a single prominent periodic component, not source separation.
    // Box-filter to 4 kHz and attenuate subs before normalized autocorrelation.
    private fun pitch(pcm: ShortArray, length: Int, f: Features) {
        val signal = DoubleArray(length / 4)
        var low = 0.0
        for (i in signal.indices) {
            val j = i * 4
            val v = (pcm[j] + pcm[j + 1] + pcm[j + 2] + pcm[j + 3]) * 0.25
            low += 0.23 * (v - low)
            signal[i] = v - low
        }
        val ac = DoubleArray(46)
        for (frame in 0 until f.n step 2) {
            checkpoint()
            val middle = frame * HOP / 4
            val start = max(middle - 96, 0)
            val end = min(middle + 96, signal.size)
            if (end - start < 90) continue
            var energy = 0.0
            for (i in start until end) energy += signal[i] * signal[i]
            if (energy < (end - start) * (f.peak * 0.04).pow(2)) continue
            var best = 0.0
            for (lag in 4..45) {
                var sum = 0.0
                var norm = 0.0
                for (i in (start + lag) until end) {
                    val a = signal[i]
                    val b = signal[i - lag]
                    sum += a * b
                    norm += a * a + b * b
                }
                ac[lag] = 2 * sum / max(1.0, norm)
                if (lag in 6..44) best = max(best, ac[lag])
            }
            // Pick the first strong local peak to limit subharmonic errors.
            for (lag in 6..44) {
                val v = ac[lag]
                if (v >= max(0.65, best * 0.91) && v >= ac[lag - 1] && v > ac[lag + 1]) {
                    val refine = 0.5 * (ac[lag + 1] - ac[lag - 1]) /
                        max(1e-8, 2 * v - ac[lag - 1] - ac[lag + 1])
                    f.pitch[frame] = 12 * log2(4000.0 / (lag + refine))
                    break
                }
            }
        }
    }

    private data class Hit(val ms: Int, val weight: Float, val band: Int)

    private fun attacks(f: Features, values: DoubleArray, spacing: Int): List<Hit> {
        val sorted = values.sortedArray()
        val scale = max(sorted.last() * 0.28, sorted[(values.size - 1) * 96 / 100])
        val floor = max(f.peak * 0.035, scale * 0.25)
        val candidates = ArrayList<Hit>()
        for (i in values.indices) {
            val v = values[i]
            if (v < floor || (i > 0 && values[i - 1] >= v) ||
                (i < values.lastIndex && values[i + 1] > v)) continue
            val left = max(0, i - 10)
            val right = min(values.lastIndex, i + 10)
            var sum = 0.0
            for (k in left..right) sum += values[k]
            if (v < 1.48 * sum / (right - left + 1)) continue
            val band = f.rises.indices.maxByOrNull { f.rises[it][i] } ?: 0
            candidates.add(Hit(i * STEP, min(1.0, v / scale).toFloat(), band))
        }
        val chosen = ArrayList<Hit>()
        for (h in candidates.sortedByDescending { it.weight }) {
            if (chosen.none { abs(it.ms - h.ms) < spacing }) chosen.add(h)
        }
        return chosen.sortedBy { it.ms }
    }

    private fun contour(f: Features, onsets: List<Hit>): List<Pulse> {
        val voiced = f.pitch.filter { it > 0 }.sorted()
        if (voiced.isEmpty()) return emptyList()
        val lo = voiced[voiced.lastIndex / 10]
        val hi = voiced[voiced.lastIndex * 9 / 10]
        val center = (hi + lo) / 2
        val span = max(6.0, hi - lo)
        val notes = ArrayList<Pulse>()
        var anchor = 0.0
        var lastVoiced = -1000
        for (i in 0 until f.n - 2 step 2) {
            val p = f.pitch[i]
            val next = f.pitch[i + 2]
            // Two adjacent voiced windows must agree to within two semitones.
            if (p == 0.0 || abs(next - p) > 2.0) continue
            val t = i * STEP
            val onset = onsets.firstOrNull { abs(t - it.ms) <= 35 }
            val at = onset?.ms ?: t
            val fresh = t - lastVoiced >= 80 || abs(p - anchor) >= 1.65 || onset != null
            lastVoiced = t
            if (fresh && at - (notes.lastOrNull()?.start ?: -1000) >= 145) {
                anchor = p
                val tone = (0.50 + (p - center) / span).toFloat().coerceIn(0.10f, 0.90f)
                notes.add(Pulse(at, (133 - 99 * tone).roundToInt(), 0.47f + 0.32f * tone, tone))
            }
        }
        return notes
    }

    private fun hybrid(bass: List<Hit>, notes: List<Pulse>, flux: List<Hit>): List<Pulse> {
        val mix = ArrayList<Pulse>()
        for (beat in bass) {
            if (beat.weight < 0.43f || beat.ms - (mix.lastOrNull()?.start ?: -1000) < 225) continue
            val nearby = notes.minByOrNull { abs(it.start - beat.ms) }
                ?.takeIf { abs(it.start - beat.ms) <= 85 }
            mix.add(Pulse(beat.ms, nearby?.duration ?: 103, 0.69f + 0.26f * beat.weight, nearby?.tone ?: 0.14f))
        }
        for (note in notes) {
            if (mix.none { abs(it.start - note.start) < 140 }) {
                mix.add(note.copy(strength = note.strength * 0.83f))
            }
        }
        // Keep isolated bright attacks in unvoiced gaps.
        for (h in flux) {
            if (h.weight > 0.50f && mix.none { abs(it.start - h.ms) < 230 }) {
                mix.add(Pulse(h.ms, 40, 0.47f, 0.88f))
            }
        }
        return mix.sortedBy { it.start }
    }

    private fun safe(events: List<Pulse>, ms: Int): List<Pulse> {
        // Reserve a 30 ms rest before every following attack. If the clip is
        // dense, compress widths across the whole clip to keep the ending.
        val bounded = ArrayList<Pulse>()
        var last = -100
        for ((i, event) in events.withIndex()) {
            val until = min(ms, events.getOrNull(i + 1)?.let { it.start - 30 } ?: ms)
            val d = min(event.duration, until - event.start)
            if (d >= 20 && event.start >= last + 30) {
                bounded.add(event.copy(duration = min(145, d)))
                last = event.start + bounded.last().duration
            }
        }
        val budget = ms * 35 / 100
        val total = bounded.sumOf { it.duration }
        if (total <= budget) return bounded
        // Some envelope actuators need a 20 ms rise and a 20 ms fall.
        val minimum = if (40 * bounded.size <= budget && bounded.all { it.duration >= 40 }) 40 else 20
        val base = minimum * bounded.size
        if (base >= budget) return bounded.take(budget / 20).map { it.copy(duration = minimum) }
        return bounded.map { it.copy(duration = minimum + (it.duration - minimum) * (budget - base) / (total - base)) }
    }

    fun analyze(pcm: ShortArray): Map<Mode, List<Pulse>> {
        checkpoint()
        val length = min(pcm.size, RATE * MS / 1000)
        val ms = length * 1000 / RATE
        if (ms < 20) return Mode.values().associateWith { emptyList() }
        val f = Features((length + HOP - 1) / HOP)
        spectrum(pcm, length, f)
        if (f.peak < 12.0) return Mode.values().associateWith { emptyList() }
        pitch(pcm, length, f)
        val onsets = attacks(f, f.env, 115)
        // Noise transients leak into the low bins. Require a substantial
        // low-band contribution around the attack before counting a kick.
        val low = DoubleArray(f.n) { i ->
            var bassRise = 0.0
            var totalRise = 0.0
            for (j in max(0, i - 1)..min(i + 1, f.n - 1)) {
                bassRise += f.rises[0][j]
                totalRise += f.flux[j]
            }
            if (bassRise >= 0.24 * totalRise && f.bassShare[i] >= 0.06) f.rises[0][i] else 0.0
        }
        val bass = attacks(f, low, 175)
        val flux = attacks(f, f.flux, 145)
        val notes = contour(f, onsets)
        val textures = ArrayList<Pulse>()
        for (h in flux) {
            val power = 0.36f + 0.52f * h.weight
            when (h.band) {
                0 -> textures.add(Pulse(h.ms, 92, power, 0.10f))
                1 -> textures.add(Pulse(h.ms, 47, power, 0.52f))
                else -> {
                    textures.add(Pulse(h.ms, 40, power, 0.93f))
                    textures.add(Pulse(h.ms + 70, 40, power * 0.87f, 0.93f))
                }
            }
        }
        return mapOf(
            Mode.ONSET to safe(onsets.map { Pulse(it.ms, 45, 0.35f + it.weight * 0.53f, 0.50f) }, ms),
            Mode.BASS to safe(bass.map {
                Pulse(it.ms, 74 + (42 * it.weight).toInt(), 0.47f + 0.46f * it.weight, 0.12f)
            }, ms),
            Mode.FLUX to safe(textures, ms),
            Mode.CONTOUR to safe(notes, ms),
            Mode.HYBRID to safe(hybrid(bass, notes, flux), ms)
        )
    }

    val names = listOf("Slate", "Ember", "Frost", "Moss", "Quartz")

    /** Diagnostic signals on a common 125 ms grid. A two-second cell repeats
     * three times. No scores, song excerpts, or externally generated audio.
     * Each row specifies ticks for low impacts, swept test tones and noise. */
    private val cells = arrayOf(
        arrayOf(intArrayOf(0, 4, 8, 12), intArrayOf(0, 8), intArrayOf(6, 14)),
        arrayOf(intArrayOf(0, 2, 8, 10), intArrayOf(0, 2, 8, 10), intArrayOf(4, 12)),
        arrayOf(intArrayOf(0, 6, 12), intArrayOf(0, 6, 12), intArrayOf(2, 3, 8, 9, 14, 15)),
        arrayOf(intArrayOf(0, 3, 5, 12), intArrayOf(0, 3, 5, 7, 12), intArrayOf(10, 11)),
        arrayOf(intArrayOf(0, 8, 10, 12, 14), intArrayOf(0, 4, 8, 10, 12, 14), intArrayOf(6))
    )

    fun fixture(index: Int): ShortArray {
        val cell = cells[index]
        val segment = DoubleArray(RATE * 2)
        var seed = index + 47
        for (kind in cell.indices) for (tick in cell[kind]) {
            checkpoint()
            val at = (40 + 125 * tick) * RATE / 1000
            val width = intArrayOf(155, 198, 58)[kind]
            val slope = doubleArrayOf(-145.0, 140.0, -55.0, 68.0, 0.0)[index]
            for (i in 0 until width * RATE / 1000) {
                val t = i.toDouble() / RATE
                val u = t * 1000 / width
                val rise = min(1.0, t * 250)
                val fall = min(1.0, (1.0 - u) * 12)
                val sample = when (kind) {
                    0 -> 0.44 * exp(-4.0 * u) * sin(2 * PI * t * (87 - 17 * u))
                    1 -> {
                        0.37 * exp(-1.4 * u) * sin(2 * PI * t * (335 + slope * (u - 1)))
                    }
                    else -> {
                        seed = seed * 1664525 + 1013904223
                        0.48 * exp(-3.2 * u) * seed / Int.MAX_VALUE
                    }
                }
                segment[(at + i) % segment.size] += rise * fall * sample
            }
        }
        return ShortArray(RATE * MS / 1000) {
            (segment[it % segment.size].coerceIn(-1.0, 1.0) * 32767).roundToInt().toShort()
        }
    }
}
