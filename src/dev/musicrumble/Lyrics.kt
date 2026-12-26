package dev.musicrumble

import kotlin.math.abs

/** Either side can be blank. A negative time means that neither file timed this line. */
data class Line(val ms: Long, val original: String, val translation: String)

object Lyrics {
    private const val MAX_LINES = 5000
    private const val MAX_CHARS = 524288
    private const val TOLERANCE_MS = 850L
    private val stamp = Regex("""\[(\d{1,4}):([0-5]\d)(?:[.:](\d{1,3}))?]""")
    private val wordTime = Regex("""<\d{1,4}:[0-5]\d(?:[.:]\d{1,3})?>""")
    private val offset = Regex("""(?i)\[offset:\s*([+-]?\d{1,9})\s*]""")
    private val header = Regex("""(?i)\[(?:ar|al|ti|au|by|re|ve|la|length|id|tool|language):.*]""")
    private data class Row(val ms: Long, val text: String)

    private fun rows(text: String): List<Row> {
        require(text.length <= MAX_CHARS && '\u0000' !in text) { "Choose a plain text or LRC file." }
        val lines = mutableListOf<Row>()
        var shift = 0L
        var chars = 0
        fun add(time: Long, words: String) {
            chars += words.length
            require(lines.size < MAX_LINES && chars <= MAX_CHARS && words.length <= 4096) {
                "Choose a shorter lyric file with up to 5,000 lines."
            }
            lines += Row(time, words)
        }
        for (raw in text.removePrefix("\uFEFF").lineSequence()) {
            val value = raw.trim()
            if (value.isBlank() || header.matches(value)) continue
            val change = offset.matchEntire(value)
            if (change != null) {
                shift = change.groupValues[1].toLong()
                continue
            }
            val times = ArrayList<Long>()
            var index = 0
            while (index < value.length && value[index] == '[') {
                val match = stamp.matchAt(value, index) ?: break
                val (_, minutes, seconds, fraction) = match.groupValues
                times.add(minutes.toLong() * 60_000 + seconds.toLong() * 1000 +
                    fraction.padEnd(3, '0').toLong())
                require(times.size <= MAX_LINES) { "Too many timestamps in one lyric line." }
                index = match.range.last + 1
                while (index < value.length && value[index].isWhitespace()) index++
            }
            val words = wordTime.replace(value.substring(index), "").trim()
            if (words.isEmpty()) continue
            if (times.isEmpty()) add(-1, words) else times.forEach { add(it, words) }
        }
        if (lines.none { it.ms >= 0 }) return lines
        // Apply the global millisecond shift even when the offset tag comes last.
        val shifted = lines.map { if (it.ms < 0) it else it.copy(ms = (it.ms + shift).coerceAtLeast(0)) }
        return if (shifted.all { it.ms >= 0 }) shifted.sortedBy { it.ms } else shifted
    }

    /** Match nearby timed lines first. Pair each remaining stretch by order without
     * moving a translated verse into the next anchored verse. Keep unpaired lines. */
    fun parse(original: String, translation: String = ""): List<Line> {
        val a = rows(original)
        val b = rows(translation)
        val out = ArrayList<Line>()
        var left = 0
        var right = 0
        fun emitUntil(endA: Int, endB: Int) {
            while (left < endA || right < endB) {
                val x = if (left < endA) a[left++] else null
                val y = if (right < endB) b[right++] else null
                val ms = x?.ms?.takeIf { it >= 0 } ?: y?.ms ?: -1
                out += Line(ms, x?.text.orEmpty(), y?.text.orEmpty())
            }
        }
        val timedA = a.indices.filter { a[it].ms >= 0 }
        val timedB = b.indices.filter { b[it].ms >= 0 }
        var i = 0
        var j = 0
        while (i < timedA.size && j < timedB.size) {
            val x = a[timedA[i]].ms
            val y = b[timedB[j]].ms
            val distance = abs(x - y)
            val closerA = i + 1 < timedA.size && abs(a[timedA[i + 1]].ms - y) < distance
            val closerB = j + 1 < timedB.size && abs(b[timedB[j + 1]].ms - x) < distance
            when {
                distance <= TOLERANCE_MS && !closerA && !closerB -> {
                    emitUntil(timedA[i], timedB[j])
                    emitUntil(timedA[i] + 1, timedB[j] + 1)
                    i++
                    j++
                }
                x <= y -> i++
                else -> j++
            }
        }
        emitUntil(a.size, b.size)
        return out
    }
}

