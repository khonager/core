package dev.musicrumble

import java.util.concurrent.CancellationException
import kotlin.math.*

private val modes = Mode.values().toList()

private fun verify(events: Map<Mode, List<Pulse>>, ms: Int) {
    check(events.keys == modes.toSet())
    for ((mode, pulses) in events) {
        var next = 0
        for (p in pulses) {
            check(p.start >= next && p.duration in 20..145 && p.start + p.duration <= ms) { "$mode $p" }
            check(p.strength in 0f..1f && p.tone in 0f..1f)
            next = p.start + p.duration + 30
        }
        check(pulses.sumOf { it.duration } <= ms * 35 / 100)
    }
}

// Opposite linear test sweeps have the same attack schedule and gain envelope.
private fun sweep(up: Boolean): ShortArray = ShortArray(Dsp.RATE * 6) { i ->
    val t = (i % (Dsp.RATE / 2)).toDouble() / Dsp.RATE - 0.05
    if (t <= 0 || t >= 0.30) 0 else {
        val hz = if (up) 200.0 + 500 * t else 500.0 - 500 * t
        val envelope = min(1.0, min(t, 0.30 - t) * 200)
        (16000 * envelope * sin(2 * PI * t * hz)).roundToInt().toShort()
    }
}

// Normalized L1 of 50 ms motor-on bins. Intentionally discard amplitude and
// tone to check whether any difference survives a timing-only actuator.
private fun distance(a: List<Pulse>, b: List<Pulse>): Double {
    fun bins(events: List<Pulse>): IntArray {
        val activity = IntArray(Dsp.MS / 50)
        for (p in events) for (t in p.start until p.start + p.duration) activity[t / 50]++
        return activity
    }
    val x = bins(a)
    val y = bins(b)
    return x.indices.sumOf { abs(x[it] - y[it]) }.toDouble() / max(1, x.sum() + y.sum())
}

fun main() {
    check(Dsp.names.size == 5 && Dsp.names.toSet().size == 5)
    val kicks = listOf(
        listOf(0, 4, 8, 12), listOf(0, 2, 8, 10), listOf(0, 6, 12),
        listOf(0, 3, 5, 12), listOf(0, 8, 10, 12, 14)
    )
    var maxKickError = 0
    val traces = Dsp.names.indices.map { index ->
        val pcm = Dsp.fixture(index)
        check(pcm.size == 96000 && pcm.contentEquals(Dsp.fixture(index)))
        val map = Dsp.analyze(pcm)
        verify(map, Dsp.MS)
        check(map == Dsp.analyze(pcm))
        check(map.values.all { it.isNotEmpty() })
        check(map.values.toSet().size == modes.size)
        check(map.values.flatten().all { it.duration >= 40 })
        val targets = (0..2).flatMap { bar -> kicks[index].map { bar * 2000 + it * 125 + 40 } }
        val measured = map.getValue(Mode.BASS).map { it.start }
        check(targets.size == measured.size)
        maxKickError = max(maxKickError, targets.zip(measured).maxOf { abs(it.first - it.second) })
        println(Dsp.names[index] + "  " + map.values.map { it.size })
        map
    }
    println("Max kick error $maxKickError ms")
    check(maxKickError <= 25)
    for (length in listOf(0, 112, 320, 511, 96000, 104000)) {
        check(Dsp.analyze(ShortArray(length)).values.all { it.isEmpty() })
    }
    val random = java.util.Random(492)
    for (length in listOf(11, 330, 572, 1111, 47999, 95000, 96000, 109567)) {
        val noise = ShortArray(length) { random.nextInt().toShort() }
        verify(Dsp.analyze(noise), min(Dsp.MS, length * 1000 / Dsp.RATE))
    }
    val dense = ShortArray(96000) { i -> if ((i / 160) % 12 == 0) Short.MAX_VALUE else 0 }
    val crowded = Dsp.analyze(dense)
    verify(crowded, Dsp.MS)
    check(crowded.getValue(Mode.ONSET).last().start > 5750)
    val up = Dsp.analyze(sweep(true))
    val down = Dsp.analyze(sweep(false))
    val known = List(12) { it * 500 + 50 }
    val detected = up.getValue(Mode.ONSET).map { it.start }
    println("Sweep up / down onsets $detected / " + down.getValue(Mode.ONSET).map { it.start })
    check(up.getValue(Mode.BASS).isEmpty() && down.getValue(Mode.BASS).isEmpty())
    println("Bass detections " + up.getValue(Mode.BASS).take(4) + " / " + down.getValue(Mode.BASS).take(4))
    println("First contour pulses " + up.getValue(Mode.CONTOUR).take(4))
    println("First reverse pulses " + down.getValue(Mode.CONTOUR).take(4))
    for (mode in modes) {
        val patterns = traces.map { it.getValue(mode) }
        val pairs = patterns.indices.flatMap { i -> (0 until i).map { j -> distance(patterns[i], patterns[j]) } }
        val maxDuty = patterns.maxOf { p -> p.sumOf { it.duration } } / 60.0
        val minWidth = patterns.minOf { p -> p.minOf { it.duration } }
        val pitchDistance = distance(up.getValue(mode), down.getValue(mode))
        println("$mode  min=${pairs.minOrNull()} mean=${pairs.average()} maxDuty=$maxDuty minWidth=$minWidth sweeps=$pitchDistance")
        check(pairs.all { it > 0.0 })
    }
    check(known.size == detected.size && known.zip(detected).all { abs(it.first - it.second) <= 20 })
    check(distance(up.getValue(Mode.ONSET), down.getValue(Mode.ONSET)) < 0.05)
    check(distance(up.getValue(Mode.CONTOUR), down.getValue(Mode.CONTOUR)) > 0.15)
    check(distance(up.getValue(Mode.HYBRID), down.getValue(Mode.HYBRID)) > 0.15)
    check(up.getValue(Mode.CONTOUR).first().tone < down.getValue(Mode.CONTOUR).first().tone)
    val pcm = Dsp.fixture(0)
    check(Dsp.analyze(pcm + Dsp.fixture(1)) == Dsp.analyze(pcm))
    Thread.currentThread().interrupt()
    try {
        Dsp.analyze(pcm)
        error("Analysis ignored cancellation")
    } catch (expected: CancellationException) {
        check(Thread.interrupted())
    }
    println("DSP checks passed")
}
