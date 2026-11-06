package com.jm.notes

/** Annex-B parameter sets may be embedded in keyframes, not just config packets. */
internal class GlassesVideoPackets {
    private val parameters = sortedMapOf<Int, ByteArray>()
    var revision = 0; private set
    val configuration: ByteArray?
        get() = if ((32..34).all { parameters.containsKey(it) }) parameters.values.fold(byteArrayOf()) { a, b -> a + b } else null

    data class Frame(val bytes: ByteArray, val keyFrame: Boolean, val hasPicture: Boolean)

    fun inspect(bytes: ByteArray): Frame {
        var key = false
        var picture = false
        for (unit in split(bytes)) {
            val prefix = if (unit[2] == 1.toByte()) 3 else 4
            if (unit.size < prefix + 2) continue
            val type = (unit[prefix].toInt() and 0x7e) shr 1
            if (type in 32..34 && parameters[type]?.contentEquals(unit) != true) {
                parameters[type] = unit
                revision++
            }
            if (type in 0..31) picture = true
            if (type in 16..23) key = true
        }
        return Frame(bytes, key, picture)
    }

    fun clear() { parameters.clear(); revision++ }

    companion object {
        fun split(bytes: ByteArray): List<ByteArray> {
            val starts = mutableListOf<Int>()
            var i = 0
            while (i + 3 <= bytes.size) {
                val three = bytes[i] == 0.toByte() && bytes[i + 1] == 0.toByte() && bytes[i + 2] == 1.toByte()
                val four = i + 4 <= bytes.size && bytes[i] == 0.toByte() && bytes[i + 1] == 0.toByte() && bytes[i + 2] == 0.toByte() && bytes[i + 3] == 1.toByte()
                if (three || four) { starts.add(i); i += if (four) 4 else 3 } else i++
            }
            return starts.mapIndexed { index, start -> bytes.copyOfRange(start, starts.getOrNull(index + 1) ?: bytes.size) }
        }
    }
}
