package dev.musicrumble

import kotlin.math.abs
import kotlin.random.Random

/** Casual rounds are separate from the counterbalanced benchmark in Trial.kt.
 * Removing every revealed answer from the pool keeps it out of later distractors
 * too, so no one gets an easier choice by eliminating a known previous answer. */
internal fun quickPlan(count: Int, choices: Int, mode: Mode, random: Random = Random.Default): List<Trial> {
    require(count in 5..10 && choices in listOf(2, 4))
    val pool = (0 until count).toMutableList()
    return List(minOf(5, count - choices + 1)) {
        val options = pool.shuffled(random).take(choices)
        val target = options.random(random)
        pool.remove(target)
        Trial(target, mode, options)
    }
}

/** At most four 6-second windows. An unknown duration gets three bounded probes.
 * Always include the start for short clips and sources without reliable seeking. */
internal fun candidateOffsets(durationMs: Long): List<Int> {
    if (durationMs <= 0L) return listOf(0, 24, 54)
    val last = (durationMs / 1000 - 6).coerceIn(0L, 86_400L).toInt()
    return listOf(0, 27, 54, 79).map { last * it / 100 }.distinct()
}

/** Higher scores favor dispersed attacks and varying rhythm, widths and tone.
 * An exploratory heuristic for choosing excerpts, never a recognition estimate. */
internal fun salience(patterns: Map<Mode, List<Pulse>>): Double? {
    fun variation(x: List<Double>, unit: Double): Double {
        if (x.size < 2) return 0.0
        val center = x.average()
        return (x.sumOf { abs(it - center) } / x.size / unit).coerceAtMost(1.0)
    }
    val scores = Mode.values().map { mode ->
        val p = patterns[mode].orEmpty()
        if (p.isEmpty()) return null
        val gaps = p.zipWithNext { a, b -> (b.start - a.start).toDouble() }
        val coverage = p.map { it.start / 1000 }.distinct().size / 6.0
        val rhythm = variation(gaps, 160.0)
        val width = variation(p.map { it.duration.toDouble() }, 32.0)
        val pitch = variation(p.map { it.tone.toDouble() }, 0.25)
        val pressure = variation(p.map { it.strength.toDouble() }, 0.18)
        0.36 * coverage + 0.26 * rhythm + 0.18 * width + 0.12 * pitch + 0.08 * pressure
    }
    return 0.75 * scores.average() + 0.25 * scores.minOrNull()!!
}
