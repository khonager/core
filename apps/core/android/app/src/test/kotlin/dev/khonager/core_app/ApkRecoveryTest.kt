package dev.khonager.core_app

import org.junit.Assert.*
import org.junit.Test

class ApkRecoveryTest {
    private val checkpoint = 35_000L
    private val observer = ApkRecovery()

    @Test fun disconnectedAt35RechecksQueueOnceWhenNetworkIsValidated() {
        assertEquals("offline", observer.observe(0, checkpoint, false, false, 0).display)
        val waiting = observer.observe(60_000, checkpoint, false, false, 0)
        assertFalse(waiting.checkQueue)
        assertFalse(waiting.interrupt)
        val retry = observer.observe(61_000, checkpoint, true, false, 1)
        assertEquals("retrying", retry.display)
        assertTrue(retry.checkQueue)
        repeat(7) { n ->
            assertFalse(observer.observe(61_000L + 2000*n, checkpoint, true, false, 1).checkQueue)
        }
        assertTrue(observer.observe(76_000, checkpoint, true, false, 1).checkQueue)
        assertNull(observer.observe(78_000, checkpoint, true, true, 1).display)
    }

    @Test fun staleWriterIsInterruptedButNewWriterGetsAFreshDeadline() {
        val start = observer.observe(0, checkpoint, true, true, 0)
        assertFalse(start.checkQueue)
        assertFalse(start.interrupt)
        val stale = observer.observe(ApkRecovery.STALL_MS, checkpoint, true, true, 0)
        assertEquals("retrying", stale.display)
        assertTrue(stale.interrupt)
        assertFalse(stale.checkQueue)
        assertFalse(observer.observe(50_000, checkpoint, true, false, 1).interrupt)
        assertFalse(observer.observe(65_000, checkpoint, true, true, 1).interrupt)
        assertFalse(observer.observe(89_000, checkpoint + 1, true, true, 1).interrupt)
        assertFalse(observer.observe(110_000, checkpoint + 1, true, true, 1).interrupt)
    }

    @Test fun ordinarySlowDownloadsNeverReplaceAWritingWorker() {
        repeat(100) { n ->
            val active = observer.observe(40_000L * n, checkpoint + n, true, true, 0)
            assertFalse(active.interrupt)
            assertFalse(active.checkQueue)
            assertNull(active.display)
        }
    }

    @Test fun onlyQueuedWorkWithoutProgressCanOutliveNormalBackoff() {
        assertFalse(observer.observe(0, checkpoint, true, false, 1).stalledQueue)
        assertFalse(observer.observe(30_000, checkpoint, true, false, 1).stalledQueue)
        val expired = observer.observe(45_000, checkpoint, true, false, 1)
        assertTrue(expired.stalledQueue)
        assertTrue(expired.checkQueue)
        assertFalse(expired.interrupt)
        assertFalse(observer.observe(46_000, checkpoint, true, true, 1).stalledQueue)
        assertFalse(observer.observe(100_000, checkpoint, false, false, 1).stalledQueue)
    }
}
