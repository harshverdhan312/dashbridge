package com.smartconnect.smart_connect.ble

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.charset.StandardCharsets

class BleChunkerTest {
    @Test
    fun `single frame round-trip under MTU 517`() {
        val data = "Hello Smart Connect".toByteArray(StandardCharsets.UTF_8)
        val chunks = BleChunker.chunk(data, negotiatedMtu = 517, groupId = 7)

        assertEquals(1, chunks.size)
        assertTrue(chunks[0].size <= BleConstants.MAX_ATTRIBUTE_BYTES)

        val buffer = BleReassemblyBuffer()
        val reassembled = buffer.append("AA:BB:CC:DD:EE:FF", chunks[0])
        assertNotNull(reassembled)
        assertArrayEquals(data, reassembled)
    }

    @Test
    fun `multi-chunk out-of-order reassembly under MTU 23`() {
        val text = "A".repeat(120)
        val data = text.toByteArray(StandardCharsets.UTF_8)
        val chunks = BleChunker.chunk(data, negotiatedMtu = 23, groupId = 42)

        assertTrue(chunks.size > 1)
        for (frame in chunks) {
            assertTrue(frame.size <= 20)
        }

        val buffer = BleReassemblyBuffer()
        val reversed = chunks.reversed()
        var output: ByteArray? = null
        for (i in reversed.indices) {
            val result = buffer.append("11:22:33:44:55:66", reversed[i], nowMs = 1_000L)
            if (i < reversed.lastIndex) {
                assertNull(result)
            } else {
                output = result
            }
        }

        assertNotNull(output)
        assertArrayEquals(data, output)
    }

    @Test
    fun `stale incomplete frames are purged after timeout`() {
        val data = ByteArray(100) { 0x42 }
        val chunks = BleChunker.chunk(data, negotiatedMtu = 23, groupId = 99)
        assertTrue(chunks.size > 2)

        val buffer = BleReassemblyBuffer()
        assertNull(buffer.append("peer", chunks[0], nowMs = 1_000L))
        // Trigger prune after 6 seconds
        assertNull(buffer.append("peer", chunks[1], nowMs = 7_500L))
    }
}
