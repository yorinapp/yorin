package eu.kanade.tachiyomi.data.backup

import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.descriptors.PolymorphicKind
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.descriptors.SerialKind
import kotlinx.serialization.descriptors.StructureKind
import kotlinx.serialization.protobuf.ProtoNumber
import kotlinx.serialization.protobuf.ProtoType
import okio.Buffer
import okio.BufferedSink
import okio.BufferedSource
import java.io.IOException

/**
 * Drops the fields of an encoded message whose wire type is not one the model declares for that number.
 *
 * Every Mihon descendant shares the backup format, but the field numbers were never reserved: a fork can write a
 * string at a number this app declares as an integer. kotlinx serialization then fails the whole entry, and the
 * restore reports "backup is corrupted". Skipping such a field is what a protobuf reader does with an unknown one, so
 * the entry restores with that field at its default.
 *
 * Walks [descriptor] alongside the bytes and recurses into nested messages. Fields with no declared number, and any
 * the descriptor cannot judge (explicit `@ProtoType`, polymorphic or contextual values), are left alone.
 *
 * @return [bytes] itself when nothing was dropped.
 * A nested message whose bytes don't parse is dropped, like a field of the wrong wire type.
 *
 * @throws IOException when the outer bytes are not well-formed protobuf.
 */
@OptIn(ExperimentalSerializationApi::class)
internal fun dropMismatchedFields(descriptor: SerialDescriptor, bytes: ByteArray): ByteArray {
    val output = Buffer()
    return if (walk(descriptor, Buffer().write(bytes), output)) output.readByteArray() else bytes
}

private const val WIRE_VARINT = 0
private const val WIRE_FIXED64 = 1
private const val WIRE_LENGTH = 2
private const val WIRE_FIXED32 = 5

@OptIn(ExperimentalSerializationApi::class)
private fun walk(descriptor: SerialDescriptor, input: BufferedSource, output: BufferedSink): Boolean {
    val elements = elementsByNumber(descriptor)
    var changed = false
    while (!input.exhausted()) {
        val tag = input.readVarint()
        val number = (tag ushr 3).toInt()
        val wireType = (tag and 0x7).toInt()
        if (number == 0) throw IOException("Invalid field number 0")

        val element = elements[number]
        val expected = element?.let { expectedWireTypes(it) }
        if (expected != null && wireType !in expected) {
            skipValue(input, wireType)
            changed = true
            continue
        }

        val message = element?.let(::messageDescriptor)
        if (message != null && wireType == WIRE_LENGTH) {
            val nested = input.readByteArray(input.readLength())
            val rewritten = Buffer()
            val nestedChanged = try {
                walk(message, Buffer().write(nested), rewritten)
            } catch (_: IOException) {
                // A fork's bytes at this number aren't a message of ours: drop the field like any mismatched one
                changed = true
                continue
            }
            if (nestedChanged) {
                changed = true
                output.writeVarint(tag)
                output.writeVarint(rewritten.size)
                output.write(rewritten, rewritten.size)
            } else {
                output.writeVarint(tag)
                output.writeVarint(nested.size.toLong())
                output.write(nested)
            }
            continue
        }

        output.writeVarint(tag)
        copyValue(input, output, wireType)
    }
    return changed
}

@OptIn(ExperimentalSerializationApi::class)
private fun elementsByNumber(descriptor: SerialDescriptor): Map<Int, SerialDescriptor> {
    if (descriptor.kind != StructureKind.CLASS || descriptor.isInline) return emptyMap()
    val result = HashMap<Int, SerialDescriptor>()
    for (index in 0 until descriptor.elementsCount) {
        val annotations = descriptor.getElementAnnotations(index)
        // An explicit encoding (fixed, signed) changes the wire type, so leave those fields alone
        if (annotations.any { it is ProtoType }) continue
        val number = annotations.filterIsInstance<ProtoNumber>().firstOrNull()?.number ?: (index + 1)
        result[number] = descriptor.getElementDescriptor(index)
    }
    return result
}

/** The wire types a value of [descriptor] can arrive in, or null when any is acceptable. */
@OptIn(ExperimentalSerializationApi::class)
private fun expectedWireTypes(descriptor: SerialDescriptor): Set<Int>? {
    if (descriptor.isInline) return null
    return when (descriptor.kind) {
        PrimitiveKind.BOOLEAN, PrimitiveKind.BYTE, PrimitiveKind.SHORT, PrimitiveKind.INT, PrimitiveKind.LONG,
        PrimitiveKind.CHAR, SerialKind.ENUM,
        -> setOf(WIRE_VARINT)
        PrimitiveKind.FLOAT -> setOf(WIRE_FIXED32)
        PrimitiveKind.DOUBLE -> setOf(WIRE_FIXED64)
        PrimitiveKind.STRING -> setOf(WIRE_LENGTH)
        StructureKind.CLASS, StructureKind.OBJECT, StructureKind.MAP, PolymorphicKind.SEALED,
        PolymorphicKind.OPEN,
        -> setOf(WIRE_LENGTH)
        StructureKind.LIST -> {
            // Repeated scalars arrive one per tag or packed in one length-delimited run
            val element = expectedWireTypes(descriptor.getElementDescriptor(0)) ?: return null
            if (WIRE_LENGTH in element) element else element + WIRE_LENGTH
        }
        else -> null
    }
}

/** The message a length-delimited value of [descriptor] holds, when it can be walked. */
@OptIn(ExperimentalSerializationApi::class)
private fun messageDescriptor(descriptor: SerialDescriptor): SerialDescriptor? {
    val target = if (descriptor.kind == StructureKind.LIST) descriptor.getElementDescriptor(0) else descriptor
    return target.takeIf { it.kind == StructureKind.CLASS && !it.isInline }
}

private fun skipValue(input: BufferedSource, wireType: Int) {
    when (wireType) {
        WIRE_VARINT -> input.readVarint()
        WIRE_FIXED64 -> input.skip(8)
        WIRE_LENGTH -> input.skip(input.readLength())
        WIRE_FIXED32 -> input.skip(4)
        else -> throw IOException("Unsupported wire type $wireType")
    }
}

private fun copyValue(input: BufferedSource, output: BufferedSink, wireType: Int) {
    when (wireType) {
        WIRE_VARINT -> output.writeVarint(input.readVarint())
        WIRE_FIXED64 -> output.write(input, 8)
        WIRE_LENGTH -> {
            val length = input.readLength()
            output.writeVarint(length)
            output.write(input, length)
        }
        WIRE_FIXED32 -> output.write(input, 4)
        else -> throw IOException("Unsupported wire type $wireType")
    }
}
