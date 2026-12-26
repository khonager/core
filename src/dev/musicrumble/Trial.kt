package dev.musicrumble

import kotlin.random.Random

data class Trial(val target: Int, val mode: Mode, val choices: List<Int>)
data class Response(val trial: Trial, val choice: Int, val ms: Long, val plays: Int,
                    val interrupted: Boolean, val route: String) {
    val hit get() = trial.target == choice
}

/**
 * Each song crosses each mode once. Balance early/late exposures using cyclic rotations
 * of one random mode permutation. Each exposure block is independently shuffled.
 */
fun plan(count: Int, random: Random = Random.Default): List<Trial> {
    require(count in 5..10)
    val ids = (0 until count).shuffled(random)
    val modes = Mode.values().toList().shuffled(random)
    val trials = mutableListOf<Trial>()
    repeat(modes.size) { block ->
        val order = ids.indices.shuffled(random).toMutableList()
        if (trials.lastOrNull()?.target == ids[order.first()]) order.add(order.removeAt(0))
        for (i in order) {
            val target = ids[i]
            val alternatives = ids.filter { it != target }.shuffled(random).take(3)
            trials += Trial(target, modes[(i + block) % modes.size], (alternatives + target).shuffled(random))
        }
    }
    return trials
}

fun List<Response>.percent() = if (isEmpty()) 0 else (count { it.hit } * 100 + size / 2) / size
fun List<Response>.medianMs(): Long {
    if (isEmpty()) return 0L
    val times = map { it.ms }.sorted()
    return (times[(size - 1) / 2] + times[size / 2]) / 2
}
