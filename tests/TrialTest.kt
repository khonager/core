package dev.musicrumble

import kotlin.random.Random

fun main() {
    for (count in 5..10) repeat(100) { seed ->
        val trials = plan(count, Random(seed))
        check(trials.size == 5 * count)
        check(trials.map { it.target to it.mode }.distinct().size == trials.size)
        check(trials.zipWithNext().none { it.first.target == it.second.target })
        check(trials.all { it.target in it.choices && it.choices.toSet().size == 4 && it.choices.all { i -> i in 0 until count } })
        check(trials.chunked(count).all { block ->
            block.map { it.target }.toSet().size == count &&
                block.groupingBy { it.mode }.eachCount().values.all { it in (count / 5)..((count + 4) / 5) }
        })
    }
    val t = plan(5).first()
    val replies = listOf(Response(t,t.target,1500,1,false,"Test"), Response(t,-1,2100,1,false,"Test"))
    check(replies.percent() == 50 && replies.medianMs() == 1800L)
    println("600 balanced plans passed, 5 to 10 tracks. Scoring and median passed.")
}
