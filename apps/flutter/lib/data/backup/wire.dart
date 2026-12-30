/// Just enough protobuf for `.tachibk` backups, written the way kotlinx.serialization's `ProtoBuf`
/// writes them (docs/media-backup-format.md): varints for integers and booleans (negative numbers
/// sign-extended to 10 bytes), fixed32 for `Float`, fixed64 for `Double`, length-delimited strings
/// and messages, and repeated fields one entry per tag (never packed). Readers also accept packed
/// varint runs, and skip unknown fields, so backups from J2K, Mihon, Aniyomi and other forks read.
///
/// This wraps package:protobuf's `CodedBufferReader` / `CodedBufferWriter`. Tags are read with
/// `readUint32` rather than `readTag`, because Tachiyomi's old source list (top-level 100) and old
/// history (manga 102) use field number 0, which `readTag` rejects.
library;

import 'dart:typed_data';

import 'package:protobuf/protobuf.dart';

/// A backup that can't be read: truncated, an unknown wire type, or not protobuf at all.
class BackupFormatException implements Exception {
  const BackupFormatException(this.reason);

  final String reason;

  @override
  String toString() => 'BackupFormatException: $reason';
}

/// Wire types (the low three bits of a tag).
abstract final class WireType {
  static const varint = 0;
  static const fixed64 = 1;
  static const lengthDelimited = 2;
  static const fixed32 = 5;
}

/// Reads one message field by field: call [next] until it returns false, switch on [field], then
/// read the value with one of the typed readers (or [skip] it). A value whose wire type doesn't
/// fit the reader reads as that type's zero, as the iOS and desktop decoders do.
class ProtoReader {
  ProtoReader(List<int> bytes) : _reader = CodedBufferReader(bytes);

  final CodedBufferReader _reader;
  int _tag = 0;
  bool _consumed = true;

  /// The field number of the current field.
  int get field => _tag >> 3;

  /// The wire type of the current field.
  int get wireType => _tag & 7;

  /// Moves to the next field; skips the current one if it wasn't read.
  bool next() {
    if (!_consumed) skip();
    if (_reader.isAtEnd()) return false;
    _tag = _guard(_reader.readUint32);
    _consumed = false;
    final type = wireType;
    if (type != WireType.varint &&
        type != WireType.fixed64 &&
        type != WireType.lengthDelimited &&
        type != WireType.fixed32) {
      throw BackupFormatException('unsupported wire type $type');
    }
    return true;
  }

  /// Skips the current field's value.
  void skip() {
    if (_consumed) return;
    _consumed = true;
    _guard(() => _reader.skipField(_tag));
  }

  /// Any integer (int32, int64, enum ordinal), as a 64-bit Dart int.
  int readInt() {
    _consumed = true;
    return _guard(() {
      switch (wireType) {
        case WireType.varint:
          return _reader.readInt64().toInt();
        case WireType.fixed64:
          return _reader.readSfixed64().toInt();
        case WireType.fixed32:
          return _reader.readFixed32();
        default:
          _reader.skipField(_tag);
          return 0;
      }
    });
  }

  bool readBool() => readInt() != 0;

  /// A zigzag varint (`sint64`).
  int readSint64() {
    if (wireType != WireType.varint) return readInt();
    _consumed = true;
    return _guard(() => _reader.readSint64().toInt());
  }

  /// A `Float` (fixed32).
  double readFloat() {
    _consumed = true;
    return _guard(() {
      if (wireType == WireType.fixed32) return _reader.readFloat();
      _reader.skipField(_tag);
      return 0.0;
    });
  }

  /// A `Double` (fixed64); a fixed32 float is widened.
  double readDouble() {
    _consumed = true;
    return _guard(() {
      switch (wireType) {
        case WireType.fixed64:
          return _reader.readDouble();
        case WireType.fixed32:
          return _reader.readFloat();
        default:
          _reader.skipField(_tag);
          return 0.0;
      }
    });
  }

  /// A UTF-8 string (malformed bytes become U+FFFD).
  String readString() {
    if (wireType != WireType.lengthDelimited) {
      skip();
      return '';
    }
    _consumed = true;
    return _guard(_reader.readString);
  }

  /// The raw bytes of a length-delimited field, such as a nested message.
  Uint8List readBytes() {
    if (wireType != WireType.lengthDelimited) {
      skip();
      return Uint8List(0);
    }
    _consumed = true;
    return _guard(_reader.readBytes);
  }

  /// A repeated integer field: one value per tag, or a packed run of varints.
  List<int> readPackedInts() {
    if (wireType != WireType.lengthDelimited) return [readInt()];
    final run = ProtoReader._run(readBytes());
    final values = <int>[];
    while (!run._reader.isAtEnd()) {
      values.add(_guard(() => run._reader.readInt64().toInt()));
    }
    return values;
  }

  ProtoReader._run(Uint8List bytes) : _reader = CodedBufferReader(bytes);

  static T _guard<T>(T Function() read) {
    try {
      return read();
    } on InvalidProtocolBufferException catch (error) {
      throw BackupFormatException(error.message);
    } on RangeError {
      throw const BackupFormatException('truncated field');
    }
  }
}

/// Writes one message. Every `write*` method leaves out the default value (0, false, empty)
/// unless `always` is set, as kotlinx does for fields that have a default; fields declared
/// without a default in the Kotlin models are written with `always: true`.
class ProtoWriter {
  final CodedBufferWriter _writer = CodedBufferWriter();

  /// Any integer, as a sign-extended varint (kotlinx's default integer encoding).
  void writeInt(int field, int value, {bool always = false}) {
    if (!always && value == 0) return;
    // INT32 is written through `Int64(value)`, which takes any 64-bit Dart int.
    _writer.writeField(field, PbFieldType.O3, value);
  }

  void writeBool(int field, bool value, {bool always = false}) {
    if (!always && !value) return;
    _writer.writeField(field, PbFieldType.OB, value);
  }

  /// A zigzag varint (`sint64`).
  void writeSint64(int field, int value, {bool always = false}) {
    if (!always && value == 0) return;
    // The zigzag bit pattern as a 64-bit int, written as an unsigned varint.
    _writer.writeField(field, PbFieldType.O3, (value << 1) ^ (value >> 63));
  }

  /// A `Float` (fixed32); 0 is left out unless [always].
  void writeFloat(int field, double value, {bool always = false}) {
    if (!always && value == 0) return;
    _writer.writeField(field, PbFieldType.OF, value);
  }

  /// A `Double` (fixed64).
  void writeDouble(int field, double value, {bool always = false}) {
    if (!always && value == 0) return;
    _writer.writeField(field, PbFieldType.OD, value);
  }

  /// A string; null is never written, empty only with [always].
  void writeString(int field, String? value, {bool always = false}) {
    if (value == null || (!always && value.isEmpty)) return;
    _writer.writeField(field, PbFieldType.OS, value);
  }

  /// A length-delimited field: a nested message's bytes.
  void writeBytes(int field, List<int> value) {
    _writer.writeField(
      field,
      PbFieldType.OY,
      value is Uint8List ? value : Uint8List.fromList(value),
    );
  }

  /// A nested message built by [build].
  void writeMessage(int field, void Function(ProtoWriter message) build) {
    final nested = ProtoWriter();
    build(nested);
    writeBytes(field, nested.toBytes());
  }

  Uint8List toBytes() => _writer.toBuffer();
}

/// Builds a message's bytes with [build].
Uint8List encodeMessage(void Function(ProtoWriter writer) build) {
  final writer = ProtoWriter();
  build(writer);
  return writer.toBytes();
}
