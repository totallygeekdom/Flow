@file:OptIn(ExperimentalForeignApi::class)

package io.github.aedev.flow.shared.compat

import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.alloc
import kotlinx.cinterop.convert
import kotlinx.cinterop.free
import kotlinx.cinterop.nativeHeap
import kotlinx.cinterop.ptr
import kotlinx.cinterop.reinterpret
import kotlinx.cinterop.sizeOf
import kotlinx.cinterop.usePinned
import platform.zlib.ZLIB_VERSION
import platform.zlib.Z_BUF_ERROR
import platform.zlib.Z_DEFAULT_COMPRESSION
import platform.zlib.Z_DEFAULT_STRATEGY
import platform.zlib.Z_DEFLATED
import platform.zlib.Z_FINISH
import platform.zlib.Z_NO_FLUSH
import platform.zlib.Z_OK
import platform.zlib.Z_STREAM_END
import platform.zlib.deflate
import platform.zlib.deflateBound
import platform.zlib.deflateEnd
import platform.zlib.deflateInit2_
import platform.zlib.inflate
import platform.zlib.inflateEnd
import platform.zlib.inflateInit2_
import platform.zlib.z_stream

/** Negative window bits ask zlib for a stream without its own header and trailer. */
private const val RAW = -15
private const val MEMORY_LEVEL = 8

/** An empty array has no first element to point at. */
private fun ByteArray.pointable() = if (isEmpty()) ByteArray(1) else this

internal actual fun platformRawDeflate(data: ByteArray): ByteArray {
    val stream = nativeHeap.alloc<z_stream>()
    stream.zalloc = null
    stream.zfree = null
    stream.opaque = null
    val started =
        deflateInit2_(
            stream.ptr,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            RAW,
            MEMORY_LEVEL,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            sizeOf<z_stream>().convert(),
        )
    check(started == Z_OK) { "zlib couldn't start: $started" }
    try {
        val out = ByteArray(deflateBound(stream.ptr, data.size.convert()).toInt())
        return data.pointable().usePinned { input ->
            out.usePinned { output ->
                stream.next_in = input.addressOf(0).reinterpret()
                stream.avail_in = data.size.convert()
                stream.next_out = output.addressOf(0).reinterpret()
                stream.avail_out = out.size.convert()
                val result = deflate(stream.ptr, Z_FINISH)
                check(result == Z_STREAM_END) { "zlib couldn't finish: $result" }
            }
            out.copyOf(out.size - stream.avail_out.toInt())
        }
    } finally {
        deflateEnd(stream.ptr)
        nativeHeap.free(stream)
    }
}

internal actual class RawInflater {
    private val stream = nativeHeap.alloc<z_stream>()
    private var input = ByteArray(0)
    private var position = 0
    private var limit = 0
    private var done = false
    private var open = true

    init {
        stream.zalloc = null
        stream.zfree = null
        stream.opaque = null
        stream.next_in = null
        stream.avail_in = 0u
        val started = inflateInit2_(stream.ptr, RAW, ZLIB_VERSION, sizeOf<z_stream>().convert())
        check(started == Z_OK) { "zlib couldn't start: $started" }
    }

    actual fun setInput(bytes: ByteArray, offset: Int, length: Int) {
        input = bytes
        position = offset
        limit = offset + length
    }

    actual fun inflate(buffer: ByteArray): Int {
        if (done || buffer.isEmpty()) return 0
        return input.pointable().usePinned { source ->
            buffer.usePinned { target ->
                stream.next_in = if (position < limit) source.addressOf(position).reinterpret() else source.addressOf(0).reinterpret()
                stream.avail_in = (limit - position).convert()
                stream.next_out = target.addressOf(0).reinterpret()
                stream.avail_out = buffer.size.convert()
                val result = inflate(stream.ptr, Z_NO_FLUSH)
                position = limit - stream.avail_in.toInt()
                when (result) {
                    Z_STREAM_END -> done = true
                    // Z_BUF_ERROR: no progress without more input; the caller sees 0 bytes, as from Java's Inflater.
                    Z_OK, Z_BUF_ERROR -> Unit
                    else -> throw DataFormatException("zlib error $result")
                }
                buffer.size - stream.avail_out.toInt()
            }
        }
    }

    actual fun finished(): Boolean = done

    actual val remaining: Int get() = limit - position

    actual fun end() {
        if (!open) return
        open = false
        inflateEnd(stream.ptr)
        nativeHeap.free(stream)
    }
}
