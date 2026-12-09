import Foundation
import SakuraCordModels

/// PreloadedUserSettings `favorites` (field 15): `map<fixed64, FavoriteChannel> favorite_channels = 1`,
/// where FavoriteChannel is `nickname = 1`, `type = 2` (1 a channel, 2 a category), `position = 3`, `parent_id = 4`.
extension DiscordSettingsProto {
    static func favoritesSettings(in preloaded: Data) -> Data? {
        var reader = ProtoReader(data: preloaded)
        var favorites: Data?
        while let field = reader.readRawField() {
            if field.field == 15, field.wireType == 2 { favorites = field.payload }
        }
        return favorites
    }

    static func favoriteChannels(from favorites: Data) -> [FavoriteChannel] {
        var result: [FavoriteChannel] = []
        var reader = ProtoReader(data: favorites)
        while let field = reader.readRawField() {
            guard field.field == 1, field.wireType == 2, let entry = field.payload,
                  let (key, value) = favoriteMapEntry(entry) else { continue }
            var favorite = FavoriteChannel(id: ChannelID(rawValue: key))
            var valueReader = ProtoReader(data: value)
            while let valueField = valueReader.readRawField() {
                switch (valueField.field, valueField.wireType) {
                case (1, 2): favorite.nickname = valueField.payload.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                case (2, 0): favorite.isCategory = valueField.varint == 2
                case (3, 0): favorite.position = Int(valueField.varint ?? 0)
                default: break
                }
            }
            result.append(favorite)
        }
        return result.sorted { $0.position < $1.position }
    }

    /// settings-proto/1 replaces the whole Favorites message, so every other entry and field is kept byte for byte.
    static func updatingFavorite(_ channelID: ChannelID, isFavorite: Bool, in current: Data) -> Data {
        var result = Data()
        var lastPosition: UInt64 = 0
        var reader = ProtoReader(data: current)
        while let field = reader.readRawField() {
            if field.field == 1, field.wireType == 2, let entry = field.payload,
               let (key, value) = favoriteMapEntry(entry) {
                if key == channelID.rawValue { continue }
                var valueReader = ProtoReader(data: value)
                while let valueField = valueReader.readRawField() {
                    if valueField.field == 3, valueField.wireType == 0 { lastPosition = max(lastPosition, valueField.varint ?? 0) }
                }
            }
            result.append(field.raw)
        }
        guard isFavorite else { return result }
        // type 1 is FAVORITE_CHANNEL_TYPE_REFERENCE_ORIGINAL, a channel shown under its own name.
        let value = protoVarintField(2, 1) + protoVarintField(3, lastPosition + 1)
        var entry = Data([0x09]) // field 1, fixed64
        withUnsafeBytes(of: channelID.rawValue.littleEndian) { entry.append(contentsOf: $0) }
        entry.append(protoLengthDelimitedField(2, value))
        result.append(protoLengthDelimitedField(1, entry))
        return result
    }

    private static func favoriteMapEntry(_ entry: Data) -> (UInt64, Data)? {
        var key: UInt64?
        var value = Data()
        var reader = ProtoReader(data: entry)
        while let field = reader.readRawField() {
            if field.field == 1, field.wireType == 1, field.raw.count >= 9 {
                key = field.raw.suffix(8).reversed().reduce(0) { $0 << 8 | UInt64($1) }
            } else if field.field == 2, field.wireType == 2 {
                value = field.payload ?? Data()
            }
        }
        return key.map { ($0, value) }
    }
}
