package dev.khonager.core_app

// Elapsed time only. A process restart forgets observations, not the durable
// WorkManager constraints, retry budget, or the verified transfer identity.
internal class ApkRecovery {
    companion object {
        const val MAX_FAILURES = 4
        fun failedAttempts(previous: Int, advanced: Boolean) =
            if (advanced) 0 else previous.coerceIn(0, MAX_FAILURES - 1) + 1
        const val STALL_MS = 45_000L
        const val CHECK_MS = 15_000L
    }

    private var lastSize = -1L
    private var changedAt = 0L
    private var nextCheck = 0L
    private var wasOffline = false
    private var connected = false
    private var active = false

    data class Status(val display: String?, val checkQueue: Boolean, val interrupt: Boolean, val stalledQueue: Boolean = false)

    fun observe(now: Long, done: Long, online: Boolean, writing: Boolean, failures: Int): Status {
        val recovered = wasOffline && online
        wasOffline = !online
        if (connected != online || lastSize != done || writing != active) {
            changedAt = now
            lastSize = done
            nextCheck = now
        }
        active = writing
        connected = online
        if (!online) return Status("offline", false, false)
        val stale = now - changedAt >= STALL_MS
        val check = !writing && now >= nextCheck
        if (check) nextCheck = now + CHECK_MS
        val waiting = !writing && (failures > 0 || now - changedAt >= 5_000)
        return Status(if (stale || waiting) "retrying" else null, check, writing && stale, !writing && (stale || recovered))
    }
}
