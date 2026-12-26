package dev.musicrumble

import kotlin.random.Random

fun main() {
    var runs = 0
    for (count in 5..10) for (choiceCount in listOf(2, 4)) for (mode in Mode.values()) {
        val covered = mutableSetOf<Int>()
        repeat(128) { seed ->
            val deck = quickPlan(count, choiceCount, mode, Random(seed))
            val seen = mutableSetOf<Int>()
            check(deck.size == minOf(5, count - choiceCount + 1))
            for (question in deck) {
                check(question.mode == mode)
                check(question.choices.distinct().size == choiceCount && question.choices.size == choiceCount)
                check(question.target in question.choices)
                check(question.choices.none { it in seen || it !in 0 until count })
                seen.add(question.target)
                covered.add(question.target)
            }
            runs++
        }
        check(covered.size == count)
    }
    check(runCatching { quickPlan(4, 4, Mode.BASS) }.isFailure)
    check(runCatching { quickPlan(5, 3, Mode.BASS) }.isFailure)
    check(candidateOffsets(0L) == listOf(0, 24, 54))
    check(candidateOffsets(6_000) == listOf(0))
    check(candidateOffsets(106_000) == listOf(0, 27, 54, 79))
    for (duration in listOf(1L, 6000, 7125, 127000, Long.MAX_VALUE)) {
        val offsets = candidateOffsets(duration)
        check(offsets.first() == 0 && offsets.size <= 4 && offsets.size == offsets.distinct().size)
        check(offsets.all { it in 0..86400 && it <= maxOf(0, duration / 1000 - 6) })
    }
    val constant = Mode.values().associateWith { List(12) { Pulse(500 * it, 40, 0.5f, 0.5f) } }
    val varied = Mode.values().associateWith { List(12) {
        Pulse(it * 500 + it % 2 * 140, if (it % 2 == 0) 40 else 100, 0.5f, 0.5f)
    } }
    check(salience(varied)!! > salience(constant)!!)
    check(salience(varied - Mode.BASS) == null)
    check(salience(varied + (Mode.CONTOUR to emptyList())) == null)
    for (i in Dsp.names.indices) {
        val p = Dsp.analyze(Dsp.fixture(i))
        check(salience(p)!! in 0.0..1.0 && salience(p) == salience(p))
    }
    println("Passed $runs quick games, candidate bounds, cue variation and missing-cue checks")
}
