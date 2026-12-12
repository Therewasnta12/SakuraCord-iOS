import CGatewayReceiver
import Foundation

/// Decodes DTOs straight from the flat buffer Rust parses a JSON payload into (layout in `lib.rs`), with no
/// `JSONValue` tree and no per-value type probing. Containers are located by offset and skipped by their
/// recorded size, so a DTO only pays for the keys it reads.
enum FlatBufferDecoder {
    /// Nil when Rust declines the payload (malformed, or an integer a double cannot hold); the caller then
    /// decodes with `JSONDecoder`, which stays the authority on those.
    static func decode<Value: Decodable>(_ type: Value.Type, json data: Data) throws -> Value? {
        var out: UnsafeMutablePointer<UInt8>?
        var count = 0
        let status = data.withUnsafeBytes { gw_parse($0.bindMemory(to: UInt8.self).baseAddress, $0.count, &out, &count) }
        guard status == 0, let out else { return nil }
        defer { gw_free(out, count) }
        return try Value(from: FlatDecoder(buffer: FlatBuffer(base: UnsafeRawBufferPointer(start: out, count: count)), offset: 0))
    }
}

/// The flat buffer `gw_parse` / `gw_etf_parse` produce, with the offset arithmetic every reader shares.
struct FlatBuffer {
    let base: UnsafeRawBufferPointer

    func length(at offset: Int) -> Int {
        Int(base.loadUnaligned(fromByteOffset: offset, as: UInt32.self).littleEndian)
    }

    /// The offset just past the value at `offset`.
    func end(of offset: Int) -> Int {
        switch base[offset] {
        case 3: offset + 9
        case 4: offset + 5 + length(at: offset + 1)
        case 5, 6: offset + 9 + length(at: offset + 5)
        default: offset + 1
        }
    }
}

private struct FlatDecoder: Decoder {
    let buffer: FlatBuffer
    let offset: Int
    var codingPath: [any CodingKey] { [] }
    var userInfo: [CodingUserInfoKey: Any] { [:] }

    func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        guard buffer.base[offset] == 6 else { throw mismatch([String: JSONValue].self, buffer, offset) }
        return KeyedDecodingContainer(FlatKeyedContainer<Key>(buffer: buffer, offset: offset))
    }

    func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
        guard buffer.base[offset] == 5 else { throw mismatch([JSONValue].self, buffer, offset) }
        return FlatUnkeyedContainer(buffer: buffer, count: buffer.length(at: offset + 1), next: offset + 9)
    }

    func singleValueContainer() throws -> any SingleValueDecodingContainer {
        FlatValue(buffer: buffer, offset: offset)
    }
}

/// The value at an offset: what a single-value container, and every primitive read of the other two, decodes.
private struct FlatValue: SingleValueDecodingContainer {
    let buffer: FlatBuffer
    let offset: Int
    var codingPath: [any CodingKey] { [] }

    func decodeNil() -> Bool { buffer.base[offset] == 0 }

    func decode(_ type: Bool.Type) throws -> Bool {
        let tag = buffer.base[offset]
        guard tag == 1 || tag == 2 else { throw mismatch(type, buffer, offset) }
        return tag == 2
    }

    func decode(_ type: String.Type) throws -> String {
        guard buffer.base[offset] == 4 else { throw mismatch(type, buffer, offset) }
        let start = offset + 5
        return String(decoding: UnsafeRawBufferPointer(rebasing: buffer.base[start ..< start + buffer.length(at: offset + 1)]), as: UTF8.self)
    }

    func decode(_ type: Double.Type) throws -> Double {
        guard buffer.base[offset] == 3 else { throw mismatch(type, buffer, offset) }
        return Double(bitPattern: buffer.base.loadUnaligned(fromByteOffset: offset + 1, as: UInt64.self).littleEndian)
    }

    func decode(_ type: Float.Type) throws -> Float {
        let number = try decode(Double.self)
        guard number >= -Double(Float.greatestFiniteMagnitude), number <= Double(Float.greatestFiniteMagnitude) else {
            throw mismatch(type, buffer, offset)
        }
        return Float(number)
    }

    func decode(_ type: Int.Type) throws -> Int { try integer(type) }
    func decode(_ type: Int8.Type) throws -> Int8 { try integer(type) }
    func decode(_ type: Int16.Type) throws -> Int16 { try integer(type) }
    func decode(_ type: Int32.Type) throws -> Int32 { try integer(type) }
    func decode(_ type: Int64.Type) throws -> Int64 { try integer(type) }
    func decode(_ type: UInt.Type) throws -> UInt { try integer(type) }
    func decode(_ type: UInt8.Type) throws -> UInt8 { try integer(type) }
    func decode(_ type: UInt16.Type) throws -> UInt16 { try integer(type) }
    func decode(_ type: UInt32.Type) throws -> UInt32 { try integer(type) }
    func decode(_ type: UInt64.Type) throws -> UInt64 { try integer(type) }

    func decode<Value: Decodable>(_ type: Value.Type) throws -> Value {
        if type == JSONValue.self {
            var reader = RustGatewayParser.Reader(base: buffer.base, offset: offset)
            if let value = reader.value() as? Value { return value }
        }
        return try Value(from: FlatDecoder(buffer: buffer, offset: offset))
    }

    private func integer<Value: FixedWidthInteger>(_ type: Value.Type) throws -> Value {
        guard buffer.base[offset] == 3 else { throw mismatch(type, buffer, offset) }
        let number = Double(bitPattern: buffer.base.loadUnaligned(fromByteOffset: offset + 1, as: UInt64.self).littleEndian)
        guard number.isFinite, number.rounded(.towardZero) == number, let result = Value(exactly: number) else {
            throw mismatch(type, buffer, offset)
        }
        return result
    }
}

private struct FlatKeyedContainer<Key: CodingKey>: KeyedDecodingContainerProtocol {
    let buffer: FlatBuffer
    let offset: Int
    var codingPath: [any CodingKey] { [] }

    var allKeys: [Key] {
        var keys: [Key] = []
        var cursor = offset + 9
        for _ in 0 ..< buffer.length(at: offset + 1) {
            let length = buffer.length(at: cursor)
            let name = String(decoding: UnsafeRawBufferPointer(rebasing: buffer.base[cursor + 4 ..< cursor + 4 + length]), as: UTF8.self)
            if let key = Key(stringValue: name) { keys.append(key) }
            cursor = buffer.end(of: cursor + 4 + length)
        }
        return keys
    }

    /// The offset of the value under `key`: a scan over the object's fields, comparing key bytes without building strings.
    private func valueOffset(_ key: Key) -> Int? {
        var name = key.stringValue
        return name.withUTF8 { needle in
            var cursor = offset + 9
            for _ in 0 ..< buffer.length(at: offset + 1) {
                let length = buffer.length(at: cursor)
                let value = cursor + 4 + length
                if length == needle.count, memcmp(buffer.base.baseAddress! + cursor + 4, needle.baseAddress!, length) == 0 { return value }
                cursor = buffer.end(of: value)
            }
            return nil
        }
    }

    private func required(_ key: Key) throws -> FlatValue {
        guard let value = valueOffset(key) else {
            throw DecodingError.keyNotFound(key, .init(codingPath: [], debugDescription: "No value associated with key \(key.stringValue)."))
        }
        return FlatValue(buffer: buffer, offset: value)
    }

    /// The value under `key`, or nil when it is absent or null.
    private func present(_ key: Key) -> FlatValue? {
        guard let value = valueOffset(key), buffer.base[value] != 0 else { return nil }
        return FlatValue(buffer: buffer, offset: value)
    }

    func contains(_ key: Key) -> Bool { valueOffset(key) != nil }

    func decodeNil(forKey key: Key) throws -> Bool { try required(key).decodeNil() }

    func decode(_ type: Bool.Type, forKey key: Key) throws -> Bool { try required(key).decode(type) }
    func decode(_ type: String.Type, forKey key: Key) throws -> String { try required(key).decode(type) }
    func decode(_ type: Double.Type, forKey key: Key) throws -> Double { try required(key).decode(type) }
    func decode(_ type: Float.Type, forKey key: Key) throws -> Float { try required(key).decode(type) }
    func decode(_ type: Int.Type, forKey key: Key) throws -> Int { try required(key).decode(type) }
    func decode(_ type: Int8.Type, forKey key: Key) throws -> Int8 { try required(key).decode(type) }
    func decode(_ type: Int16.Type, forKey key: Key) throws -> Int16 { try required(key).decode(type) }
    func decode(_ type: Int32.Type, forKey key: Key) throws -> Int32 { try required(key).decode(type) }
    func decode(_ type: Int64.Type, forKey key: Key) throws -> Int64 { try required(key).decode(type) }
    func decode(_ type: UInt.Type, forKey key: Key) throws -> UInt { try required(key).decode(type) }
    func decode(_ type: UInt8.Type, forKey key: Key) throws -> UInt8 { try required(key).decode(type) }
    func decode(_ type: UInt16.Type, forKey key: Key) throws -> UInt16 { try required(key).decode(type) }
    func decode(_ type: UInt32.Type, forKey key: Key) throws -> UInt32 { try required(key).decode(type) }
    func decode(_ type: UInt64.Type, forKey key: Key) throws -> UInt64 { try required(key).decode(type) }
    func decode<Value: Decodable>(_ type: Value.Type, forKey key: Key) throws -> Value { try required(key).decode(type) }

    // One scan per optional field instead of the default's contains + decodeNil + decode.
    func decodeIfPresent(_ type: Bool.Type, forKey key: Key) throws -> Bool? { try present(key)?.decode(type) }
    func decodeIfPresent(_ type: String.Type, forKey key: Key) throws -> String? { try present(key)?.decode(type) }
    func decodeIfPresent(_ type: Double.Type, forKey key: Key) throws -> Double? { try present(key)?.decode(type) }
    func decodeIfPresent(_ type: Float.Type, forKey key: Key) throws -> Float? { try present(key)?.decode(type) }
    func decodeIfPresent(_ type: Int.Type, forKey key: Key) throws -> Int? { try present(key)?.decode(type) }
    func decodeIfPresent(_ type: Int8.Type, forKey key: Key) throws -> Int8? { try present(key)?.decode(type) }
    func decodeIfPresent(_ type: Int16.Type, forKey key: Key) throws -> Int16? { try present(key)?.decode(type) }
    func decodeIfPresent(_ type: Int32.Type, forKey key: Key) throws -> Int32? { try present(key)?.decode(type) }
    func decodeIfPresent(_ type: Int64.Type, forKey key: Key) throws -> Int64? { try present(key)?.decode(type) }
    func decodeIfPresent(_ type: UInt.Type, forKey key: Key) throws -> UInt? { try present(key)?.decode(type) }
    func decodeIfPresent(_ type: UInt8.Type, forKey key: Key) throws -> UInt8? { try present(key)?.decode(type) }
    func decodeIfPresent(_ type: UInt16.Type, forKey key: Key) throws -> UInt16? { try present(key)?.decode(type) }
    func decodeIfPresent(_ type: UInt32.Type, forKey key: Key) throws -> UInt32? { try present(key)?.decode(type) }
    func decodeIfPresent(_ type: UInt64.Type, forKey key: Key) throws -> UInt64? { try present(key)?.decode(type) }
    func decodeIfPresent<Value: Decodable>(_ type: Value.Type, forKey key: Key) throws -> Value? { try present(key)?.decode(type) }

    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) throws -> KeyedDecodingContainer<NestedKey> {
        try FlatDecoder(buffer: buffer, offset: required(key).offset).container(keyedBy: type)
    }

    func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer {
        try FlatDecoder(buffer: buffer, offset: required(key).offset).unkeyedContainer()
    }

    func superDecoder() throws -> any Decoder { FlatDecoder(buffer: buffer, offset: offset) }

    func superDecoder(forKey key: Key) throws -> any Decoder {
        try FlatDecoder(buffer: buffer, offset: required(key).offset)
    }
}

private struct FlatUnkeyedContainer: UnkeyedDecodingContainer {
    let buffer: FlatBuffer
    let count: Int?
    var next: Int
    var currentIndex = 0
    var codingPath: [any CodingKey] { [] }
    var isAtEnd: Bool { currentIndex >= (count ?? 0) }

    init(buffer: FlatBuffer, count: Int, next: Int) {
        self.buffer = buffer
        self.count = count
        self.next = next
    }

    /// The value at the cursor, and moves past it only when `body` succeeds, so a failed element can still be skipped.
    private mutating func take<Result>(_ body: (FlatValue) throws -> Result) throws -> Result {
        guard !isAtEnd else {
            throw DecodingError.valueNotFound(JSONValue.self, .init(codingPath: [], debugDescription: "Unkeyed container is at end."))
        }
        let result = try body(FlatValue(buffer: buffer, offset: next))
        next = buffer.end(of: next)
        currentIndex += 1
        return result
    }

    mutating func decodeNil() throws -> Bool {
        guard !isAtEnd else {
            throw DecodingError.valueNotFound(JSONValue.self, .init(codingPath: [], debugDescription: "Unkeyed container is at end."))
        }
        guard buffer.base[next] == 0 else { return false }
        next += 1
        currentIndex += 1
        return true
    }

    mutating func decode(_ type: Bool.Type) throws -> Bool { try take { try $0.decode(type) } }
    mutating func decode(_ type: String.Type) throws -> String { try take { try $0.decode(type) } }
    mutating func decode(_ type: Double.Type) throws -> Double { try take { try $0.decode(type) } }
    mutating func decode(_ type: Float.Type) throws -> Float { try take { try $0.decode(type) } }
    mutating func decode(_ type: Int.Type) throws -> Int { try take { try $0.decode(type) } }
    mutating func decode(_ type: Int8.Type) throws -> Int8 { try take { try $0.decode(type) } }
    mutating func decode(_ type: Int16.Type) throws -> Int16 { try take { try $0.decode(type) } }
    mutating func decode(_ type: Int32.Type) throws -> Int32 { try take { try $0.decode(type) } }
    mutating func decode(_ type: Int64.Type) throws -> Int64 { try take { try $0.decode(type) } }
    mutating func decode(_ type: UInt.Type) throws -> UInt { try take { try $0.decode(type) } }
    mutating func decode(_ type: UInt8.Type) throws -> UInt8 { try take { try $0.decode(type) } }
    mutating func decode(_ type: UInt16.Type) throws -> UInt16 { try take { try $0.decode(type) } }
    mutating func decode(_ type: UInt32.Type) throws -> UInt32 { try take { try $0.decode(type) } }
    mutating func decode(_ type: UInt64.Type) throws -> UInt64 { try take { try $0.decode(type) } }
    mutating func decode<Value: Decodable>(_ type: Value.Type) throws -> Value { try take { try $0.decode(type) } }

    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) throws -> KeyedDecodingContainer<NestedKey> {
        try take { try FlatDecoder(buffer: $0.buffer, offset: $0.offset).container(keyedBy: type) }
    }

    mutating func nestedUnkeyedContainer() throws -> any UnkeyedDecodingContainer {
        try take { try FlatDecoder(buffer: $0.buffer, offset: $0.offset).unkeyedContainer() }
    }

    mutating func superDecoder() throws -> any Decoder {
        try take { FlatDecoder(buffer: $0.buffer, offset: $0.offset) }
    }
}

private func mismatch(_ type: Any.Type, _ buffer: FlatBuffer, _ offset: Int) -> DecodingError {
    let found = switch buffer.base[offset] {
    case 0: "null"
    case 1, 2: "a boolean"
    case 3: "a number"
    case 4: "a string"
    case 5: "an array"
    default: "an object"
    }
    return .typeMismatch(type, .init(codingPath: [], debugDescription: "Expected \(type), but found \(found)."))
}
