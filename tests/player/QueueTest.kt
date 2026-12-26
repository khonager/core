package dev.musicrumble

import kotlin.random.Random

/** Exercises the production queue implementation on the JVM without instantiating the Android Service. */
fun main() {
    val songs = List(8) { Song("content://fixture/$it", "Track $it", "", "", "", 60_000L) }
    val q = TrackQueue(Random(11))
    check(!q.next(true) && q.index == -1)
    q.enqueue(songs[0], false)
    q.enqueue(songs[2], false)
    q.enqueue(songs[1], true)
    check(q.index == 0 && q.songs == songs.take(3))
    check(q.next(true) && q.index == 1)
    q.remove(0)
    check(q.index == 0 && q.songs[q.index] == songs[1])
    q.enqueue(songs[1], true)
    q.jump(1)
    q.remove(0)
    check(q.songs == songs.subList(1, 3) && q.index == 0)
    q.remove(0)
    check(q.songs[q.index] == songs[2] && !q.next(true))
    q.repeatMode = 1
    check(q.next(true) && q.index == 0)
    q.remove(0)
    check(q.index == -1 && q.songs.isEmpty())
    q.replace(songs, songs.lastIndex)
    check(q.next(true) && q.index == 0)
    q.previous()
    check(q.index == songs.lastIndex)
    q.repeatMode = 2
    check(q.next(true) && q.index == songs.lastIndex)
    check(q.next(false) && q.index == 0)
    q.replace(q.songs, 3)
    check(q.songs == songs && q.index == 3)

    repeat(200) { seed ->
        val queue = TrackQueue(Random(seed))
        queue.shuffle = true
        queue.replace(songs, seed % songs.size)
        val seen = mutableSetOf(queue.index)
        while (queue.next(true)) check(seen.add(queue.index))
        check(seen.size == songs.size)
        queue.repeatMode = 1
        val last = queue.index
        check(queue.next(true) && last != queue.index)
        val first = queue.index
        queue.previous()
        check(queue.index == last && queue.next(false) && queue.index == first)
        val inserted = songs.first().copy(title = "Inserted")
        queue.enqueue(inserted, true)
        val prev = queue.songs[queue.index]
        check(queue.next(false) && queue.songs[queue.index] == inserted)
        queue.previous()
        check(queue.songs[queue.index] == prev)
        check(queue.next(false) && queue.songs[queue.index] == inserted)
        queue.remove(queue.index)
        check(queue.songs == songs && queue.index in songs.indices)
    }

    repeat(100) { seed ->
        val random = Random(seed)
        val queue = TrackQueue(random)
        queue.replace(songs, 0)
        repeat(1_000) {
            val current = queue.songs.getOrNull(queue.index)
            when (random.nextInt(8)) {
                0 -> queue.shuffle = !queue.shuffle
                1 -> queue.repeatMode = random.nextInt(3)
                2 -> queue.next(random.nextBoolean())
                3 -> queue.previous()
                4 -> if (queue.songs.isNotEmpty()) queue.jump(random.nextInt(queue.songs.size))
                5 -> {
                    queue.enqueue(songs.random(random).copy(title = "$it"), random.nextBoolean())
                    if (current != null) check(queue.songs[queue.index] == current)
                }
                else -> if (queue.songs.isNotEmpty()) {
                    val at = random.nextInt(queue.songs.size)
                    val removedCurrent = at == queue.index
                    queue.remove(at)
                    if (!removedCurrent) check(queue.songs[queue.index] == current)
                }
            }
            check(if (queue.songs.isEmpty()) queue.index == -1 else queue.index in queue.songs.indices)
        }
    }
    println("Queue passed duplicate, play-next, removal, repeat, 200 shuffle cycles and 100,000 mixed operations.")
}

