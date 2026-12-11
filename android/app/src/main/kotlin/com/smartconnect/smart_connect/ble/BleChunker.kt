package com.smartconnect.smart_connect.ble

import java.io.ByteArrayOutputStream
import java.util.concurrent.atomic.AtomicInteger

/**
 * Splits outbound UTF-8 payloads into BLE-safe chunks with a 5-byte framing header:
 * [0] Magic (0x53), [1..2] FrameGroupId (u16 BE), [3] ChunkIndex (u8), [4] TotalChunks (u8)
 * and reassembles inbound chunk sequences with stale-buffer eviction.
 */
object BleChunker {
    private val groupSequence = AtomicInteger(1)

    fun nextGroupId(): Int = groupSequence.getAndIncrement() and 0xFFFF

    fun maxFrameBytes(negotiatedMtu: Int): Int {
        val attPayload = (negotiatedMtu - BleConstants.ATT_OVERHEAD).coerceAtLeast(20)
        return minOf(attPayload, BleConstants.MAX_ATTRIBUTE_BYTES)
    }

    fun chunk(payload: ByteArray, negotiatedMtu: Int, groupId: Int = nextGroupId()): List<ByteArray> {
        val frameLimit = maxFrameBytes(negotiatedMtu)
        val maxDataPerChunk = (frameLimit - BleConstants.HEADER_SIZE).coerceAtLeast(15)

        if (payload.isEmpty()) {
            val emptyFrame = ByteArray(BleConstants.HEADER_SIZE)
            emptyFrame[0] = BleConstants.MAGIC_BYTE
            emptyFrame[1] = ((groupId ushr 8) and 0xFF).toByte()
            emptyFrame[2] = (groupId and 0xFF).toByte()
            emptyFrame[3] = 0
            emptyFrame[4] = 1
            return listOf(emptyFrame)
        }

        val totalChunks = (payload.size + maxDataPerChunk - 1) / maxDataPerChunk
        require(totalChunks in 1..255) {
            "Payload too large for BLE framing: ${payload.size} bytes ($totalChunks chunks)"
        }

        val frames = ArrayList<ByteArray>(totalChunks)
        for (index in 0 until totalChunks) {
            val start = index * maxDataPerChunk
            val end = minOf(start + maxDataPerChunk, payload.size)
            val sliceLength = end - start

            val frame = ByteArray(BleConstants.HEADER_SIZE + sliceLength)
            frame[0] = BleConstants.MAGIC_BYTE
            frame[1] = ((groupId ushr 8) and 0xFF).toByte()
            frame[2] = (groupId and 0xFF).toByte()
            frame[3] = index.toByte()
            frame[4] = totalChunks.toByte()
            System.arraycopy(payload, start, frame, BleConstants.HEADER_SIZE, sliceLength)
            frames.add(frame)
        }
        return frames
    }
}

class BleReassemblyBuffer {
    private data class PendingAssembly(
        val totalChunks: Int,
        val createdAtMs: Long,
        val chunks: Array<ByteArray?>,
        var receivedCount: Int = 0,
    )

    private val lock = Any()
    private val pending = HashMap<String, PendingAssembly>()

    fun append(sourceKey: String, rawFrame: ByteArray, nowMs: Long = System.currentTimeMillis()): ByteArray? {
        if (rawFrame.size < BleConstants.HEADER_SIZE) return null
        if (rawFrame[0] != BleConstants.MAGIC_BYTE) return null

        val groupId = ((rawFrame[1].toInt() and 0xFF) shl 8) or (rawFrame[2].toInt() and 0xFF)
        val chunkIndex = rawFrame[3].toInt() and 0xFF
        val totalChunks = rawFrame[4].toInt() and 0xFF

        if (totalChunks == 0 || chunkIndex >= totalChunks) return null

        val slice = rawFrame.copyOfRange(BleConstants.HEADER_SIZE, rawFrame.size)
        if (totalChunks == 1) {
            return slice
        }

        val mapKey = "$sourceKey:$groupId"
        synchronized(lock) {
            pruneExpiredLocked(nowMs)

            val entry = pending.getOrPut(mapKey) {
                PendingAssembly(
                    totalChunks = totalChunks,
                    createdAtMs = nowMs,
                    chunks = arrayOfNulls(totalChunks),
                )
            }

            if (entry.totalChunks != totalChunks) {
                pending.remove(mapKey)
                return null
            }

            if (entry.chunks[chunkIndex] == null) {
                entry.chunks[chunkIndex] = slice
                entry.receivedCount++
            }

            if (entry.receivedCount == entry.totalChunks) {
                pending.remove(mapKey)
                val out = ByteArrayOutputStream()
                for (chunk in entry.chunks) {
                    if (chunk != null) out.write(chunk)
                }
                return out.toByteArray()
            }
            return null
        }
    }

    fun clear() {
        synchronized(lock) {
            pending.clear()
        }
    }

    private fun pruneExpiredLocked(nowMs: Long) {
        val iterator = pending.entries.iterator()
        while (iterator.hasNext()) {
            val item = iterator.next()
            if (nowMs - item.value.createdAtMs > BleConstants.REASSEMBLY_TIMEOUT_MS) {
                iterator.remove()
            }
        }
    }
}
