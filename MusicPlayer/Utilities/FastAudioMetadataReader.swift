import Foundation

/// Single embedded metadata tag entry harvested for on-demand inspection in File Info.
nonisolated public struct AudioMetadataTagItem: Sendable, Equatable, Hashable, Identifiable {
    public var id: String { "\(rawKey)|\(label)|\(value)" }
    public let rawKey: String
    public let label: String
    public let value: String

    public init(rawKey: String, label: String, value: String) {
        self.rawKey = rawKey
        self.label = label
        self.value = value
    }
}

/// Fast in-memory parsed audio metadata container.
nonisolated public struct ParsedAudioMetadata: Sendable {
    // Display title of the song
    public var title: String?
    // Primary performing artist
    public var artist: String?
    // Author credit
    public var author: String?
    // Composer credit
    public var composer: String?
    // Conductor / performer / remixer credit
    public var performer: String?
    // Embedded comment / description text
    public var comment: String?
    // Track subtitle
    public var subtitle: String?
    // Content grouping / work name
    public var grouping: String?
    // Album or release title
    public var album: String?
    // Album-level artist credit for compilations
    public var albumArtist: String?
    // Musical genre classification
    public var genre: String?
    // Release year
    public var year: Int?
    // Position of the track on its disc
    public var trackNumber: Int?
    // Total track count on the album
    public var totalTracks: Int?
    // Disc index for multi-disc sets
    public var discNumber: Int?
    // Total disc count on the release
    public var discTotal: Int?
    // Total audio duration in seconds
    public var duration: TimeInterval = 0
    public var artworkData: Data?
    public var sampleRate: Double = 44100.0
    public var channelCount: Int = 2
    public var bitRate: Double = 0
    public var formatDescription: String = ""
    public var lyrics: String?
    // Release-type tags (MusicBrainz RELEASETYPE / MUSICBRAINZ_ALBUMTYPE values; may hold several)
    public var releaseTypeTags: [String] = []
    // ALBUMVERSION tag
    public var albumVersionTag: String?
    // Compilation flag (Vorbis COMPILATION, ID3 TCMP, MP4 cpil)
    public var compilationTag: Bool?
    // True when the file carries an embedded tag container (ID3, MP4 meta/ilst, Vorbis comment, RIFF INFO, etc.)
    public var hasEmbeddedMetadataContainer: Bool = false
    // True when compressed/encrypted/oversized metadata requires AVURLAsset fallback
    public var needsAVAssetFallback: Bool = false
    // Internal priority flags so authoritative tags (e.g. TALB/©alb/ALBUM) always beat fallback tags
    fileprivate var sawPrimaryTitle: Bool = false
    fileprivate var sawPrimaryArtist: Bool = false
    fileprivate var sawPrimaryAlbum: Bool = false
    fileprivate var sawPrimaryAlbumArtist: Bool = false
    // All additional non-noise text tags extracted when includeAllTags is enabled
    public var additionalTags: [AudioMetadataTagItem] = []

    /// Classifier input built from the release-type tags, or nil when the file carries none.
    public var releaseTypeInfo: ReleaseTypeInfo? {
        ReleaseTypeInfo.from(rawTypes: releaseTypeTags, isCompilation: compilationTag, version: albumVersionTag, source: "localTag")
    }

    /// Records a readable tag entry when on-demand full tag harvesting is active, skipping internal binary/noise tags.
    public mutating func recordAdditionalTag(rawKey: String, label: String, value: String?, includeAllTags: Bool) {
        guard includeAllTags, let v = value?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return }
        let cleanKey = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let upperKey = cleanKey.uppercased()
        if upperKey == "ITUNNORM" || upperKey == "ITUNSMPB" || upperKey == "ITUNPGAP" || upperKey == "ITUNMOVI"
            || upperKey.hasPrefix("ITUNES_CDDB") || upperKey == "PRIV" || upperKey == "GEOB"
            || upperKey == "UFID" || upperKey == "MCDI" || upperKey == "APIC" || upperKey == "PIC"
            || upperKey == "COVR" || upperKey == "METADATA_BLOCK_PICTURE" || upperKey == "COVERART" {
            return
        }
        if !additionalTags.contains(where: { $0.label.caseInsensitiveCompare(label) == .orderedSame && $0.value == v }) {
            additionalTags.append(AudioMetadataTagItem(rawKey: cleanKey, label: label, value: v))
        }
    }

    // Initialize with configured properties
    public init() {}
}

/// Ultra-high-speed pure Swift in-process binary metadata reader.
/// Directly reads and decodes ID3v2, ISO-BMFF (M4A/MP4), Vorbis Comment (FLAC), and RIFF (WAV) tags
/// in under 0.2ms per file with zero CoreMedia XPC roundtrips or mediaserverd contention.
nonisolated public struct FastAudioMetadataReader: Sendable {

    /// Reads metadata directly from file binary headers without spawning AVURLAsset or IPC daemons.
    public static func readMetadata(from fileURL: URL) -> ParsedAudioMetadata? {
        readMetadata(for: fileURL)
    }

    /// Reads metadata directly from file binary headers without spawning AVURLAsset or IPC daemons.
    public static func readMetadata(for fileURL: URL, knownFileSize: Int64? = nil, includeAllTags: Bool = false) -> ParsedAudioMetadata? {
        // Ensure preconditions are met before proceeding
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        // Cleanup upon exiting scope
        defer { try? handle.close() }

        var fileSize: Int64 = knownFileSize ?? 0
        if fileSize <= 0 {
            if let end = try? handle.seekToEnd() {
                fileSize = Int64(end)
                try? handle.seek(toOffset: 0)
            }
        }
        if fileSize <= 0 {
            if let attr = try? FileManager.default.attributesOfItem(atPath: fileURL.path) {
                fileSize = (attr[.size] as? NSNumber)?.int64Value ?? 0
            }
        }

        // Ensure preconditions are met before proceeding
        guard fileSize > 12 else { return nil }

        // Ext
        let ext = fileURL.pathExtension.lowercased()

        switch ext {
        case "mp3":
            return readMP3(handle: handle, fileSize: fileSize, includeAllTags: includeAllTags)
        case "aac":
            let peek = (try? handle.read(upToCount: 8)) ?? Data()
            try? handle.seek(toOffset: 0)
            let isID3 = peek.count >= 3 && peek[0] == 0x49 && peek[1] == 0x44 && peek[2] == 0x33
            let isADTS = peek.count >= 2 && peek[0] == 0xFF && (peek[1] & 0xF6) == 0xF0
            if isID3 || isADTS {
                var meta = readMP3(handle: handle, fileSize: fileSize, includeAllTags: includeAllTags)
                meta?.formatDescription = "AAC (ADTS)"
                return meta
            } else {
                return readM4A(handle: handle, fileSize: fileSize, includeAllTags: includeAllTags)
            }
        case "m4a", "mp4", "m4b", "m4p", "alac":
            return readM4A(handle: handle, fileSize: fileSize, includeAllTags: includeAllTags)
        case "flac":
            return readFLAC(handle: handle, fileSize: fileSize, includeAllTags: includeAllTags)
        case "wav", "wave":
            return readWAV(handle: handle, fileSize: fileSize, includeAllTags: includeAllTags)
        case "aiff", "aif", "aifc":
            return readAIFF(handle: handle, fileSize: fileSize, includeAllTags: includeAllTags)
        case "ogg", "oga", "opus":
            return readOgg(handle: handle, fileSize: fileSize, isOpus: ext == "opus", includeAllTags: includeAllTags)
        default:
            return nil
        }
    }

    // MARK: - Normalized Custom Tag Allowlists

    private static let albumTagAllowlist: Set<String> = [
        "ALBUM", "ALBUMTITLE", "ALBUMNAME", "RECORD", "COLLECTION"
    ]
    private static let albumArtistTagAllowlist: Set<String> = [
        "ALBUMARTIST", "ALBUMARTISTS", "BAND", "ENSEMBLE", "TPE2", "AART"
    ]
    private static let artistTagAllowlist: Set<String> = [
        "ARTIST", "ARTISTS", "ARTISTNAME", "LEADARTIST", "PRIMARYARTIST"
    ]
    private static let titleTagAllowlist: Set<String> = [
        "TITLE", "TRACKTITLE", "NAME"
    ]
    private static let yearTagAllowlist: Set<String> = [
        "YEAR", "DATE", "RELEASEDATE", "ORIGINALYEAR", "ORIGINALDATE"
    ]

    private static func normalizeCustomTagKey(_ key: String) -> String {
        String(key.uppercased().unicodeScalars.filter { $0 != " " && $0 != "_" && $0 != "-" && $0 != "/" }.map(Character.init))
    }

    // MARK: - MP3 ID3v2.2 / ID3v2.3 / ID3v2.4, APEv2 & ID3v1 Binary Decoder

    private static let id3v1Genres: [String] = [
        "Blues", "Classic Rock", "Country", "Dance", "Disco", "Funk", "Grunge", "Hip-Hop", "Jazz", "Metal",
        "New Age", "Oldies", "Other", "Pop", "R&B", "Rap", "Reggae", "Rock", "Techno", "Industrial",
        "Alternative", "Ska", "Death Metal", "Pranks", "Soundtrack", "Euro-Techno", "Ambient", "Trip-Hop", "Vocal", "Jazz+Funk",
        "Fusion", "Trance", "Classical", "Instrumental", "Acid", "House", "Game", "Sound Clip", "Gospel", "Noise",
        "Alt. Rock", "Bass", "Soul", "Punk", "Space", "Meditative", "Instrumental Pop", "Instrumental Rock", "Ethnic", "Gothic",
        "Darkwave", "Techno-Industrial", "Electronic", "Pop-Folk", "Eurodance", "Dream", "Southern Rock", "Comedy", "Cult", "Gangsta",
        "Top 40", "Christian Rap", "Pop/Funk", "Jungle", "Native American", "Cabaret", "New Wave", "Psychedelic", "Rave", "Showtunes",
        "Trailer", "Lo-Fi", "Tribal", "Acid Punk", "Acid Jazz", "Polka", "Retro", "Musical", "Rock & Roll", "Hard Rock"
    ]

    private static func deunsynchronize(_ data: Data) -> Data {
        guard data.count >= 2 else { return data }
        var out = Data()
        out.reserveCapacity(data.count)
        var i = 0
        while i < data.count {
            let b = data[i]
            out.append(b)
            if b == 0xFF && i + 1 < data.count && data[i + 1] == 0x00 {
                i += 2
            } else {
                i += 1
            }
        }
        return out
    }

    private static func isValidID3v2FrameID(_ bytes: Data, at index: Int) -> Bool {
        guard index >= 0, index + 4 <= bytes.count else { return false }
        for offset in 0..<4 {
            let b = bytes[index + offset]
            let isUpperAlpha = (b >= 0x41 && b <= 0x5A)
            let isDigit = (b >= 0x30 && b <= 0x39)
            if !isUpperAlpha && !isDigit {
                return false
            }
        }
        return true
    }

    private static func isValidID3JumpEnd(_ bytes: Data, nextOffset: Int) -> Bool {
        if nextOffset == bytes.count { return true }
        guard nextOffset < bytes.count else { return false }
        if bytes[nextOffset] == 0 { return true }
        return isValidID3v2FrameID(bytes, at: nextOffset)
    }

    /// Shared ID3v2.2 / v2.3 / v2.4 parser used by MP3, WAV, AIFF, FLAC, and ADTS AAC.
    private static func parseID3v2Tag(
        data: Data,
        versionMajor: UInt8,
        flags: UInt8,
        meta: inout ParsedAudioMetadata,
        includeAllTags: Bool
    ) {
        meta.hasEmbeddedMetadataContainer = true
        guard !data.isEmpty else { return }

        let tagUnsync = (flags & 0x80) != 0
        let isExtendedHeader = (flags & 0x40) != 0
        let tagBytes = (versionMajor <= 3 && tagUnsync) ? deunsynchronize(data) : data

        var offset = 0
        if isExtendedHeader && tagBytes.count >= 4 {
            if versionMajor == 3 {
                let extSize = (Int(tagBytes[0]) << 24) | (Int(tagBytes[1]) << 16) | (Int(tagBytes[2]) << 8) | Int(tagBytes[3])
                if extSize >= 0 && 4 + extSize <= tagBytes.count {
                    offset = 4 + extSize
                }
            } else if versionMajor >= 4 {
                let extSize = (Int(tagBytes[0] & 0x7F) << 21) |
                              (Int(tagBytes[1] & 0x7F) << 14) |
                              (Int(tagBytes[2] & 0x7F) << 7) |
                              Int(tagBytes[3] & 0x7F)
                if extSize >= 6 && extSize <= tagBytes.count {
                    offset = extSize
                }
            }
        }

        if versionMajor == 2 {
            while offset + 6 <= tagBytes.count {
                guard tagBytes[offset] != 0 else { break }
                let frameID = String(decoding: tagBytes[offset..<offset+3], as: UTF8.self)
                let frameSize = (Int(tagBytes[offset+3]) << 16) |
                                (Int(tagBytes[offset+4]) << 8) |
                                Int(tagBytes[offset+5])
                offset += 6
                if frameSize == 0 { continue }
                guard frameSize > 0, offset + frameSize <= tagBytes.count else { break }
                let framePayload = tagBytes.subdata(in: offset..<(offset + frameSize))
                offset += frameSize
                parseID3Frame(id: frameID, payload: framePayload, meta: &meta, includeAllTags: includeAllTags)
            }
        } else {
            while offset + 10 <= tagBytes.count {
                guard tagBytes[offset] != 0 else { break }
                let frameID = String(decoding: tagBytes[offset..<offset+4], as: UTF8.self)

                let frameSize: Int
                if versionMajor >= 4 {
                    let b4 = tagBytes[offset+4]
                    let b5 = tagBytes[offset+5]
                    let b6 = tagBytes[offset+6]
                    let b7 = tagBytes[offset+7]
                    let syncSize = (Int(b4 & 0x7F) << 21) |
                                   (Int(b5 & 0x7F) << 14) |
                                   (Int(b6 & 0x7F) << 7) |
                                   Int(b7 & 0x7F)
                    let rawSize = (Int(b4) << 24) |
                                  (Int(b5) << 16) |
                                  (Int(b6) << 8) |
                                  Int(b7)
                    if ((b4 | b5 | b6 | b7) & 0x80) != 0 {
                        frameSize = rawSize
                    } else if syncSize != rawSize {
                        let syncValid = (offset + 10 + syncSize <= tagBytes.count) && isValidID3JumpEnd(tagBytes, nextOffset: offset + 10 + syncSize)
                        let rawValid = (offset + 10 + rawSize <= tagBytes.count) && isValidID3JumpEnd(tagBytes, nextOffset: offset + 10 + rawSize)
                        frameSize = (!syncValid && rawValid) ? rawSize : syncSize
                    } else {
                        frameSize = syncSize
                    }
                } else {
                    frameSize = (Int(tagBytes[offset+4]) << 24) |
                                (Int(tagBytes[offset+5]) << 16) |
                                (Int(tagBytes[offset+6]) << 8) |
                                Int(tagBytes[offset+7])
                }

                let formatFlags = tagBytes[offset + 9]
                offset += 10
                if frameSize == 0 { continue }
                guard frameSize > 0, offset + frameSize <= tagBytes.count else { break }

                var framePayload = tagBytes.subdata(in: offset..<(offset + frameSize))
                offset += frameSize

                if versionMajor >= 4 {
                    if (formatFlags & 0x08) != 0 || (formatFlags & 0x04) != 0 {
                        meta.needsAVAssetFallback = true
                        continue
                    }
                    if (formatFlags & 0x40) != 0 {
                        guard framePayload.count > 1 else { continue }
                        framePayload = framePayload.subdata(in: 1..<framePayload.count)
                    }
                    if (formatFlags & 0x01) != 0 {
                        guard framePayload.count > 4 else { continue }
                        framePayload = framePayload.subdata(in: 4..<framePayload.count)
                    }
                    if (formatFlags & 0x02) != 0 || tagUnsync {
                        framePayload = deunsynchronize(framePayload)
                    }
                } else if versionMajor == 3 {
                    if (formatFlags & 0x80) != 0 || (formatFlags & 0x40) != 0 {
                        meta.needsAVAssetFallback = true
                        continue
                    }
                    if (formatFlags & 0x20) != 0 {
                        guard framePayload.count > 1 else { continue }
                        framePayload = framePayload.subdata(in: 1..<framePayload.count)
                    }
                }

                parseID3Frame(id: frameID, payload: framePayload, meta: &meta, includeAllTags: includeAllTags)
            }
        }
    }

    // Read mp3
    private static func readMP3(handle: FileHandle, fileSize: Int64, includeAllTags: Bool) -> ParsedAudioMetadata? {
        // Ensure preconditions are met before proceeding
        guard let headerData = try? handle.read(upToCount: 10), headerData.count == 10 else { return nil }

        // Meta
        var meta = ParsedAudioMetadata()
        meta.formatDescription = "MPEG Layer 3 (MP3)"
        meta.sampleRate = 44100.0
        meta.channelCount = 2

        // Id3 tag size
        var id3TagSize: Int = 0
        var hasID3v2 = false
        var hasID3v2FooterFlag = false

        // Check for "ID3" magic bytes
        if headerData[0] == 0x49 && headerData[1] == 0x44 && headerData[2] == 0x33 {
            hasID3v2 = true
            let versionMajor = headerData[3] // 2 = v2.2, 3 = v2.3, 4 = v2.4
            let flags = headerData[5]
            hasID3v2FooterFlag = versionMajor >= 4 && (flags & 0x10) != 0

            // 4-byte synchsafe integer size
            id3TagSize = (Int(headerData[6] & 0x7F) << 21) |
                         (Int(headerData[7] & 0x7F) << 14) |
                         (Int(headerData[8] & 0x7F) << 7) |
                         Int(headerData[9] & 0x7F)

            // Read the full ID3 tag data into memory (bounded to 16 MB max for safety)
            let readSize = min(id3TagSize, 16 * 1024 * 1024)
            if readSize > 0, let tagData = try? handle.read(upToCount: readSize), !tagData.isEmpty {
                parseID3v2Tag(data: tagData, versionMajor: versionMajor, flags: flags, meta: &meta, includeAllTags: includeAllTags)
            }
        }

        // Seek to start of MPEG audio frames for duration/bitrate estimation
        let footerBytes = hasID3v2FooterFlag ? 10 : 0
        let mpegStartOffset: UInt64 = hasID3v2 ? UInt64(max(0, 10 + id3TagSize + footerBytes)) : 0
        let audioDataBytes = max(0, fileSize - Int64(mpegStartOffset))
        if Int64(mpegStartOffset) + 4 <= fileSize {
            try? handle.seek(toOffset: mpegStartOffset)
            if let mpegHeader = try? handle.read(upToCount: 4), mpegHeader.count == 4 {
                if mpegHeader[0] == 0xFF && (mpegHeader[1] & 0xE0) == 0xE0 {
                    let layer = (mpegHeader[1] >> 1) & 0x03
                    let bitrateIndex = Int((mpegHeader[2] >> 4) & 0x0F)
                    let sampleRateIndex = Int((mpegHeader[2] >> 2) & 0x03)

                    let bitrates = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0]
                    let sampleRates = [44100.0, 48000.0, 32000.0, 44100.0]

                    if layer == 1 && bitrateIndex < bitrates.count && sampleRateIndex < sampleRates.count {
                        let kbps = bitrates[bitrateIndex]
                        if kbps > 0 {
                            meta.bitRate = Double(kbps * 1000)
                            meta.sampleRate = sampleRates[sampleRateIndex]
                            meta.duration = Double(audioDataBytes * 8) / meta.bitRate
                        }
                    }
                }
            }
        }

        if meta.duration <= 0 && audioDataBytes > 0 {
            meta.bitRate = 256_000
            meta.duration = Double(audioDataBytes * 8) / 256_000.0
        }

        // Check for ID3v1 presence so trailing ID3v2.4 ("3DI") and APEv2 ("APETAGEX") footers know the end offset
        var hasID3v1 = false
        if fileSize >= 128 {
            try? handle.seek(toOffset: UInt64(fileSize - 128))
            if let v1Magic = try? handle.read(upToCount: 3), v1Magic.count == 3,
               v1Magic[0] == 0x54 && v1Magic[1] == 0x41 && v1Magic[2] == 0x47 {
                hasID3v1 = true
            }
        }
        let trailingOffset: Int64 = fileSize - (hasID3v1 ? 128 : 0)

        // Trailing ID3v2.4 footer ("3DI") fallback when header ID3v2 is absent or missing core fields
        var id3v2FooterTagBytes: Int64 = 0
        if trailingOffset >= 10 && (!hasID3v2 || meta.album == nil || meta.artist == nil || meta.title == nil) {
            try? handle.seek(toOffset: UInt64(trailingOffset - 10))
            if let footer3DI = try? handle.read(upToCount: 10), footer3DI.count == 10,
               footer3DI[0] == 0x33 && footer3DI[1] == 0x44 && footer3DI[2] == 0x49 {
                let versionMajor = footer3DI[3]
                let flags = footer3DI[5]
                let tagSize = (Int(footer3DI[6] & 0x7F) << 21) |
                              (Int(footer3DI[7] & 0x7F) << 14) |
                              (Int(footer3DI[8] & 0x7F) << 7) |
                              Int(footer3DI[9] & 0x7F)
                if tagSize > 0 && tagSize <= 16 * 1024 * 1024 && trailingOffset >= Int64(tagSize + 10) {
                    id3v2FooterTagBytes = Int64(tagSize + 20)
                    try? handle.seek(toOffset: UInt64(trailingOffset - 10 - Int64(tagSize)))
                    if let body = try? handle.read(upToCount: tagSize), !body.isEmpty {
                        parseID3v2Tag(data: body, versionMajor: versionMajor, flags: flags, meta: &meta, includeAllTags: includeAllTags)
                    }
                }
            }
        }

        // Trailing APEv2 tag ("APETAGEX") fallback
        let apeSearchEnd = trailingOffset - id3v2FooterTagBytes
        if apeSearchEnd >= 32 && (!hasID3v2 || meta.album == nil || meta.artist == nil || meta.title == nil) {
            parseAPEv2Footer(handle: handle, tagEndOffset: apeSearchEnd, into: &meta, includeAllTags: includeAllTags)
        }

        // ID3v1 / ID3v1.1 footer fallback whenever any core field is missing
        if hasID3v1 && (!hasID3v2 || meta.title == nil || meta.artist == nil || meta.album == nil || meta.year == nil || meta.trackNumber == nil || meta.genre == nil) {
            parseID3v1Footer(handle: handle, fileSize: fileSize, into: &meta, includeAllTags: includeAllTags)
        }

        if meta.artist == nil {
            meta.artist = meta.author ?? meta.performer
        }

        return meta
    }

    /// Parses trailing APEv2 footer + items (used by mp3gain / foobar2000 / MusicBee).
    private static func parseAPEv2Footer(handle: FileHandle, tagEndOffset: Int64, into meta: inout ParsedAudioMetadata, includeAllTags: Bool) {
        guard tagEndOffset >= 32 else { return }
        try? handle.seek(toOffset: UInt64(tagEndOffset - 32))
        guard let footer = try? handle.read(upToCount: 32), footer.count == 32 else { return }
        // "APETAGEX"
        guard footer[0] == 0x41 && footer[1] == 0x50 && footer[2] == 0x45 && footer[3] == 0x54 &&
              footer[4] == 0x41 && footer[5] == 0x47 && footer[6] == 0x45 && footer[7] == 0x58 else { return }

        let tagSize = Int(UInt32(footer[12]) | (UInt32(footer[13]) << 8) | (UInt32(footer[14]) << 16) | (UInt32(footer[15]) << 24))
        let itemCount = Int(UInt32(footer[16]) | (UInt32(footer[17]) << 8) | (UInt32(footer[18]) << 16) | (UInt32(footer[19]) << 24))
        guard tagSize >= 32, tagSize <= 16 * 1024 * 1024, itemCount > 0, itemCount <= 500 else { return }
        let itemsByteCount = tagSize - 32
        guard tagEndOffset >= Int64(tagSize) else { return }

        try? handle.seek(toOffset: UInt64(tagEndOffset - Int64(tagSize)))
        guard let itemsData = try? handle.read(upToCount: itemsByteCount), itemsData.count == itemsByteCount else { return }
        meta.hasEmbeddedMetadataContainer = true

        var ptr = 0
        for _ in 0..<itemCount {
            guard ptr + 8 <= itemsData.count else { break }
            let valLen = Int(UInt32(itemsData[ptr]) | (UInt32(itemsData[ptr+1]) << 8) | (UInt32(itemsData[ptr+2]) << 16) | (UInt32(itemsData[ptr+3]) << 24))
            let itemFlags = UInt32(itemsData[ptr+4]) | (UInt32(itemsData[ptr+5]) << 8) | (UInt32(itemsData[ptr+6]) << 16) | (UInt32(itemsData[ptr+7]) << 24)
            ptr += 8

            guard let nullIdx = itemsData[ptr..<itemsData.count].firstIndex(of: 0) else { break }
            let rawKey = String(decoding: itemsData[ptr..<nullIdx], as: UTF8.self)
            ptr = nullIdx + 1
            guard valLen >= 0, ptr + valLen <= itemsData.count else { break }
            let valData = itemsData.subdata(in: ptr..<(ptr + valLen))
            ptr += valLen

            // Only UTF-8 text items ((flags & 0x06) == 0)
            guard (itemFlags & 0x06) == 0,
                  let rawStr = String(data: valData, encoding: .utf8) else { continue }
            let parts = rawStr.split(separator: "\0").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            guard let firstVal = parts.first, !firstVal.isEmpty else { continue }
            let joinedVal = parts.joined(separator: ", ")

            let normKey = normalizeCustomTagKey(rawKey)
            let label = rawKey.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().replacingOccurrences(of: "_", with: " ")
            if captureReleaseTag(key: rawKey, value: firstVal, meta: &meta) {
                meta.recordAdditionalTag(rawKey: "APE:\(rawKey)", label: label, value: firstVal, includeAllTags: includeAllTags)
                continue
            }
            if titleTagAllowlist.contains(normKey) {
                if !meta.sawPrimaryTitle { meta.title = firstVal; meta.sawPrimaryTitle = true }
            } else if artistTagAllowlist.contains(normKey) {
                if !meta.sawPrimaryArtist { meta.artist = joinedVal; meta.sawPrimaryArtist = true }
            } else if albumTagAllowlist.contains(normKey) {
                if !meta.sawPrimaryAlbum { meta.album = firstVal; meta.sawPrimaryAlbum = true }
            } else if albumArtistTagAllowlist.contains(normKey) {
                if !meta.sawPrimaryAlbumArtist { meta.albumArtist = joinedVal; meta.sawPrimaryAlbumArtist = true }
            } else if yearTagAllowlist.contains(normKey) {
                if meta.year == nil, let y = MetadataSanitizer.extract4DigitYear(from: firstVal) { meta.year = y }
            } else if normKey == "TRACK" || normKey == "TRACKNUMBER" {
                let split = firstVal.split(separator: "/")
                if meta.trackNumber == nil, let f = split.first, let n = Int(f.trimmingCharacters(in: .whitespaces)), n > 0 { meta.trackNumber = n }
                if meta.totalTracks == nil, split.count > 1, let t = Int(split[1].trimmingCharacters(in: .whitespaces)), t > 0 { meta.totalTracks = t }
            } else if normKey == "DISC" || normKey == "DISCNUMBER" {
                let split = firstVal.split(separator: "/")
                if meta.discNumber == nil, let f = split.first, let n = Int(f.trimmingCharacters(in: .whitespaces)), n > 0 { meta.discNumber = n }
                if meta.discTotal == nil, split.count > 1, let t = Int(split[1].trimmingCharacters(in: .whitespaces)), t > 0 { meta.discTotal = t }
            } else if normKey == "GENRE" {
                if meta.genre == nil { meta.genre = firstVal }
            } else if normKey == "COMPOSER" || normKey == "WRITER" {
                if meta.composer == nil { meta.composer = joinedVal }
            } else {
                meta.recordAdditionalTag(rawKey: "APE:\(rawKey)", label: label, value: firstVal, includeAllTags: includeAllTags)
            }
        }
    }

    /// Parses trailing 128-byte ID3v1 / ID3v1.1 footer for legacy MP3 files.
    private static func parseID3v1Footer(handle: FileHandle, fileSize: Int64, into meta: inout ParsedAudioMetadata, includeAllTags: Bool) {
        guard fileSize >= 128 else { return }
        try? handle.seek(toOffset: UInt64(fileSize - 128))
        guard let footer = try? handle.read(upToCount: 128), footer.count == 128 else { return }
        guard footer[0] == 0x54 && footer[1] == 0x41 && footer[2] == 0x47 else { return } // "TAG"
        meta.hasEmbeddedMetadataContainer = true

        func decodeV1Field(_ range: Range<Int>) -> String? {
            let sub = footer.subdata(in: range)
            let end = sub.firstIndex(of: 0) ?? sub.count
            guard end > 0 else { return nil }
            let slice = sub.subdata(in: 0..<end)
            let s = (String(data: slice, encoding: .utf8) ?? String(data: slice, encoding: .isoLatin1))?
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
            return s?.isEmpty == false ? s : nil
        }

        if meta.title == nil, let t = decodeV1Field(3..<33) { meta.title = t }
        if meta.artist == nil, let a = decodeV1Field(33..<63) { meta.artist = a }
        if meta.album == nil, let alb = decodeV1Field(63..<93) { meta.album = alb }
        if meta.year == nil, let yrStr = decodeV1Field(93..<97), let y = MetadataSanitizer.extract4DigitYear(from: yrStr) {
            meta.year = y
        }

        // ID3v1.1: byte 125 == 0 and byte 126 != 0 means track number is in byte 126
        let commentEnd = (footer[125] == 0 && footer[126] != 0) ? 125 : 127
        if footer[125] == 0 && footer[126] != 0 && meta.trackNumber == nil {
            meta.trackNumber = Int(footer[126])
        }
        if let comm = decodeV1Field(97..<commentEnd) {
            if meta.comment == nil { meta.comment = comm }
            meta.recordAdditionalTag(rawKey: "ID3v1:COMMENT", label: "COMMENT", value: comm, includeAllTags: includeAllTags)
        }
        if meta.genre == nil {
            let genreIdx = Int(footer[127])
            if genreIdx > 0 && genreIdx < id3v1Genres.count {
                meta.genre = id3v1Genres[genreIdx]
            }
        }
    }

    // Parse id3 frame
    private static func parseID3Frame(id: String, payload: Data, meta: inout ParsedAudioMetadata, includeAllTags: Bool) {
        // Ensure preconditions are met before proceeding
        guard !payload.isEmpty else { return }

        switch id {
        case "TIT2", "TT2": // Title
            if !meta.sawPrimaryTitle, let str = decodeID3String(payload) {
                meta.title = str
                meta.sawPrimaryTitle = true
            }
        case "TIT1", "TT1": // Grouping / Content Group
            let val = decodeID3String(payload)
            if meta.grouping == nil { meta.grouping = val }
            meta.recordAdditionalTag(rawKey: id, label: "GROUPING", value: val, includeAllTags: includeAllTags)
        case "TIT3", "TT3": // Subtitle
            let val = decodeID3String(payload)
            if meta.subtitle == nil { meta.subtitle = val }
            meta.recordAdditionalTag(rawKey: id, label: "SUBTITLE", value: val, includeAllTags: includeAllTags)
        case "TPE1", "TP1": // Lead Artist
            if !meta.sawPrimaryArtist, let str = decodeID3String(payload, joinSeparator: ", ") {
                meta.artist = str
                meta.sawPrimaryArtist = true
            }
        case "TCOM", "TCM": // Composer
            if let str = decodeID3String(payload, joinSeparator: ", ") {
                if meta.composer == nil { meta.composer = str }
                meta.recordAdditionalTag(rawKey: id, label: "COMPOSER", value: str, includeAllTags: includeAllTags)
            }
        case "TPE3", "TP3": // Conductor / Performer
            let val = decodeID3String(payload, joinSeparator: ", ")
            if meta.performer == nil { meta.performer = val }
            if !meta.sawPrimaryArtist && meta.artist == nil { meta.artist = val }
            meta.recordAdditionalTag(rawKey: id, label: "CONDUCTOR", value: val, includeAllTags: includeAllTags)
        case "TPE4", "TP4": // Remixer / Interpreted by
            let val = decodeID3String(payload, joinSeparator: ", ")
            if meta.performer == nil { meta.performer = val }
            if !meta.sawPrimaryArtist && meta.artist == nil { meta.artist = val }
            meta.recordAdditionalTag(rawKey: id, label: "REMIXER", value: val, includeAllTags: includeAllTags)
        case "AUTH", "AUT", "IAUT": // Author tag
            let str = decodeID3String(payload)
            if meta.author == nil { meta.author = str }
        case "TALB", "TAL": // Album
            if !meta.sawPrimaryAlbum, let str = decodeID3String(payload) {
                meta.album = str
                meta.sawPrimaryAlbum = true
            }
        case "TOAL", "TOT": // Original Album
            let val = decodeID3String(payload)
            if !meta.sawPrimaryAlbum && meta.album == nil { meta.album = val }
            meta.recordAdditionalTag(rawKey: id, label: "ORIGINAL ALBUM", value: val, includeAllTags: includeAllTags)
        case "TOPE", "TOA": // Original Artist
            meta.recordAdditionalTag(rawKey: id, label: "ORIGINAL ARTIST", value: decodeID3String(payload), includeAllTags: includeAllTags)
        case "TPE2", "TP2", "aART": // Album Artist
            if !meta.sawPrimaryAlbumArtist, let str = decodeID3String(payload, joinSeparator: ", ") {
                meta.albumArtist = str
                meta.sawPrimaryAlbumArtist = true
            }
        case "TSOA": // Album Sort Order
            let val = decodeID3String(payload)
            if !meta.sawPrimaryAlbum && meta.album == nil { meta.album = val }
            meta.recordAdditionalTag(rawKey: id, label: "ALBUM SORT", value: val, includeAllTags: includeAllTags)
        case "TSO2": // Album Artist Sort Order
            let val = decodeID3String(payload)
            if !meta.sawPrimaryAlbumArtist && meta.albumArtist == nil { meta.albumArtist = val }
            meta.recordAdditionalTag(rawKey: id, label: "ALBUM ARTIST SORT", value: val, includeAllTags: includeAllTags)
        case "TSOP", "TSOT": // Artist / Title Sort Order
            meta.recordAdditionalTag(rawKey: id, label: id == "TSOP" ? "ARTIST SORT" : "TITLE SORT", value: decodeID3String(payload), includeAllTags: includeAllTags)
        case "TYER", "TYE", "TDRC", "TDRL", "TDAT", "TRDA": // Year / Release Date
            if let str = decodeID3String(payload), let y = MetadataSanitizer.extract4DigitYear(from: str) {
                meta.year = y
            }
        case "TDOR", "TORY", "TOR": // Original Release Year / Date
            if let str = decodeID3String(payload) {
                meta.recordAdditionalTag(rawKey: id, label: "ORIGINAL YEAR", value: str, includeAllTags: includeAllTags)
            }
        case "TRCK", "TRK": // Track Number
            if let str = decodeID3String(payload) {
                let parts = str.split(separator: "/")
                if let first = parts.first, let num = Int(first.trimmingCharacters(in: .whitespaces)), num > 0 {
                    meta.trackNumber = num
                }
                if parts.count > 1, let tot = Int(parts[1].trimmingCharacters(in: .whitespaces)), tot > 0 {
                    meta.totalTracks = tot
                }
            }
        case "TPOS", "TPA": // Disc Number / Total Discs
            if let str = decodeID3String(payload) {
                let parts = str.split(separator: "/")
                if let first = parts.first, let num = Int(first.trimmingCharacters(in: .whitespaces)), num > 0 {
                    meta.discNumber = num
                }
                if parts.count > 1, let tot = Int(parts[1].trimmingCharacters(in: .whitespaces)), tot > 0 {
                    meta.discTotal = tot
                }
            }
        case "TCON", "TCO": // Genre
            if meta.genre == nil { meta.genre = decodeID3String(payload) }
        case "TLEN", "TLE": // Length in milliseconds
            if let str = decodeID3String(payload), let ms = Double(str.trimmingCharacters(in: .whitespacesAndNewlines)), ms > 0 {
                meta.duration = ms / 1000.0
            }
        case "TBPM", "TBP":
            meta.recordAdditionalTag(rawKey: id, label: "BPM", value: decodeID3String(payload), includeAllTags: includeAllTags)
        case "TKEY", "TKE":
            meta.recordAdditionalTag(rawKey: id, label: "INITIAL KEY", value: decodeID3String(payload), includeAllTags: includeAllTags)
        case "TSRC", "TRC":
            meta.recordAdditionalTag(rawKey: id, label: "ISRC", value: decodeID3String(payload), includeAllTags: includeAllTags)
        case "TPUB", "TPB":
            meta.recordAdditionalTag(rawKey: id, label: "PUBLISHER", value: decodeID3String(payload), includeAllTags: includeAllTags)
        case "TCOP", "TCR":
            meta.recordAdditionalTag(rawKey: id, label: "COPYRIGHT", value: decodeID3String(payload), includeAllTags: includeAllTags)
        case "TENC", "TEN", "TSSE", "TSS":
            meta.recordAdditionalTag(rawKey: id, label: "ENCODER", value: decodeID3String(payload), includeAllTags: includeAllTags)
        case "TLAN", "TLA":
            meta.recordAdditionalTag(rawKey: id, label: "LANGUAGE", value: decodeID3String(payload), includeAllTags: includeAllTags)
        case "TMOO":
            meta.recordAdditionalTag(rawKey: id, label: "MOOD", value: decodeID3String(payload), includeAllTags: includeAllTags)
        case "TMED", "TMT":
            meta.recordAdditionalTag(rawKey: id, label: "MEDIA TYPE", value: decodeID3String(payload), includeAllTags: includeAllTags)
        case "USLT", "ULT": // Unsynchronized Lyrics
            if meta.lyrics == nil {
                meta.lyrics = decodeUSLTFrame(payload)
            }
        case "SYLT", "SLT": // Synchronized Lyrics
            if meta.lyrics == nil {
                meta.lyrics = decodeUSLTFrame(payload) ?? decodeID3String(payload)
            }
        case "COMM", "COM": // Comments (skipping iTunes internal blobs, detecting lyrics or recording comment)
            if let (desc, text) = decodeCOMMFrame(payload), !text.isEmpty {
                let descUpper = desc.uppercased()
                if descUpper == "ITUNNORM" || descUpper == "ITUNSMPB" || descUpper == "ITUNPGAP" || descUpper.hasPrefix("ITUNES_CDDB") {
                    break
                }
                if descUpper.contains("LYRIC") || descUpper.contains("TEXT") || descUpper.contains("WORDS") {
                    if meta.lyrics == nil { meta.lyrics = text }
                } else if text.count > 60 && (text.contains("\n") || text.contains("\r") || text.contains("[0")) {
                    if meta.lyrics == nil { meta.lyrics = text }
                    if meta.comment == nil { meta.comment = text }
                    meta.recordAdditionalTag(rawKey: id, label: "COMMENT", value: text, includeAllTags: includeAllTags)
                } else {
                    if meta.comment == nil { meta.comment = text }
                    let label = desc.isEmpty ? "COMMENT" : "COMMENT (\(descUpper))"
                    meta.recordAdditionalTag(rawKey: id, label: label, value: text, includeAllTags: includeAllTags)
                }
            }
        case "APIC", "PIC": // Attached Picture (Artwork)
            if meta.artworkData == nil {
                meta.artworkData = extractImageData(from: payload)
            }
        case "TCMP", "TCP": // iTunes compilation flag
            if let s = decodeID3String(payload)?.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0"))) {
                meta.compilationTag = (s == "1")
                meta.recordAdditionalTag(rawKey: id, label: "COMPILATION", value: s == "1" ? "Yes" : "No", includeAllTags: includeAllTags)
            }
        case "TXXX", "TXX": // User-defined text frame (e.g. ALBUM, ARTIST, YEAR, LYRICS)
            if let (desc, val) = decodeTXXXFrame(payload), !val.isEmpty {
                let descUpper = desc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                let normDesc = normalizeCustomTagKey(desc)
                let label = descUpper.isEmpty ? "CUSTOM TAG" : descUpper.replacingOccurrences(of: "_", with: " ")
                if captureReleaseTag(key: desc, value: val, meta: &meta) {
                    meta.recordAdditionalTag(rawKey: "TXXX:\(desc)", label: label, value: val, includeAllTags: includeAllTags)
                    break
                }
                if normDesc == "COMPOSER" || normDesc == "WRITER" {
                    if meta.composer == nil { meta.composer = val }
                } else if normDesc == "PERFORMER" || normDesc == "CONDUCTOR" {
                    if meta.performer == nil { meta.performer = val }
                } else if normDesc == "COMMENT" || normDesc == "DESCRIPTION" {
                    if meta.comment == nil { meta.comment = val }
                    meta.recordAdditionalTag(rawKey: "TXXX:\(desc)", label: descUpper, value: val, includeAllTags: includeAllTags)
                } else if normDesc == "DISCTOTAL" || normDesc == "TOTALDISCS" {
                    if meta.discTotal == nil, let n = Int(val), n > 0 { meta.discTotal = n }
                } else if normDesc == "TRACKTOTAL" || normDesc == "TOTALTRACKS" {
                    if meta.totalTracks == nil, let n = Int(val), n > 0 { meta.totalTracks = n }
                } else if !descUpper.contains("REPLAYGAIN") && !descUpper.contains("MUSICBRAINZ") {
                    if descUpper.contains("LYRIC") || descUpper.contains("UNSYNCED") || descUpper.contains("SYNCED") || descUpper.contains("WORDS") {
                        if meta.lyrics == nil { meta.lyrics = val }
                    } else if albumArtistTagAllowlist.contains(normDesc) && !meta.sawPrimaryAlbumArtist && meta.albumArtist == nil {
                        meta.albumArtist = val
                    } else if albumTagAllowlist.contains(normDesc) && !meta.sawPrimaryAlbum && meta.album == nil {
                        meta.album = val
                    } else if normDesc == "AUTHOR" || normDesc == "AUTHORS" {
                        if meta.author == nil { meta.author = val }
                    } else if artistTagAllowlist.contains(normDesc) && !meta.sawPrimaryArtist && meta.artist == nil {
                        meta.artist = val
                    } else if titleTagAllowlist.contains(normDesc) && !meta.sawPrimaryTitle && meta.title == nil {
                        meta.title = val
                    } else if yearTagAllowlist.contains(normDesc) && meta.year == nil {
                        if let y = MetadataSanitizer.extract4DigitYear(from: val) {
                            meta.year = y
                        }
                    } else if val.count > 60 && (val.contains("\n") || val.contains("\r") || val.contains("[0")) && meta.lyrics == nil {
                        meta.lyrics = val
                    } else {
                        meta.recordAdditionalTag(rawKey: "TXXX:\(desc)", label: label, value: val, includeAllTags: includeAllTags)
                    }
                } else {
                    meta.recordAdditionalTag(rawKey: "TXXX:\(desc)", label: label, value: val, includeAllTags: includeAllTags)
                }
            }
        default:
            let idUpper = id.uppercased()
            if (idUpper.contains("LYR") || idUpper.contains("USLT") || idUpper.contains("SYLT")) && meta.lyrics == nil {
                meta.lyrics = decodeUSLTFrame(payload) ?? decodeID3String(payload)
            }
            if idUpper.hasPrefix("T"), let str = decodeID3String(payload) {
                if meta.lyrics == nil && str.count > 60 && (str.contains("\n") || str.contains("\r") || str.contains("[0")) {
                    meta.lyrics = str
                } else {
                    meta.recordAdditionalTag(rawKey: idUpper, label: idUpper, value: str, includeAllTags: includeAllTags)
                }
            }
        }
    }

    /// Decodes USLT (Unsynchronized lyrics/text) ID3v2 frames.
    private static func decodeUSLTFrame(_ data: Data) -> String? {
        guard data.count >= 5 else { return nil }
        let encoding = data[0]
        // Bytes 1..3 are 3-byte language code (e.g. "eng", "XXX")
        let content = data.subdata(in: 4..<data.count)

        if encoding == 1 || encoding == 2 {
            // UTF-16: find double-null terminator for content descriptor
            var splitIndex: Int?
            var i = 0
            while i + 1 < content.count {
                if content[i] == 0 && content[i+1] == 0 {
                    splitIndex = i
                    break
                }
                i += 2
            }
            if let split = splitIndex {
                let lyricsData = content.subdata(in: (split + 2)..<content.count)
                let text = (String(data: lyricsData, encoding: .utf16) ??
                            String(data: lyricsData, encoding: .utf16LittleEndian) ??
                            String(data: lyricsData, encoding: .utf16BigEndian))?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let text = text, !text.isEmpty { return text }
            }
            return (String(data: content, encoding: .utf16) ??
                    String(data: content, encoding: .utf16LittleEndian) ??
                    String(data: content, encoding: .utf16BigEndian))?.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            // UTF-8 or ISO-8859-1: find single-null terminator
            if let split = content.firstIndex(of: 0) {
                let lyricsData = content.subdata(in: (split + 1)..<content.count)
                let enc: String.Encoding = encoding == 3 ? .utf8 : .isoLatin1
                let text = (String(data: lyricsData, encoding: enc) ??
                            String(data: lyricsData, encoding: .utf8) ??
                            String(data: lyricsData, encoding: .isoLatin1))?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let text = text, !text.isEmpty { return text }
            }
            let enc: String.Encoding = encoding == 3 ? .utf8 : .isoLatin1
            return (String(data: content, encoding: enc) ??
                    String(data: content, encoding: .utf8) ??
                    String(data: content, encoding: .isoLatin1))?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// Decodes COMM (Comments) ID3v2 frames.
    private static func decodeCOMMFrame(_ data: Data) -> (description: String, text: String)? {
        guard data.count >= 5 else { return nil }
        let encoding = data[0]
        let content = data.subdata(in: 4..<data.count)

        if encoding == 1 || encoding == 2 {
            var splitIndex: Int?
            var i = 0
            while i + 1 < content.count {
                if content[i] == 0 && content[i+1] == 0 {
                    splitIndex = i
                    break
                }
                i += 2
            }
            if let split = splitIndex {
                let descData = content.subdata(in: 0..<split)
                let textData = content.subdata(in: (split + 2)..<content.count)
                let desc = (String(data: descData, encoding: .utf16) ?? String(data: descData, encoding: .utf16BigEndian))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let text = (String(data: textData, encoding: .utf16) ?? String(data: textData, encoding: .utf16BigEndian))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return (desc, text)
            }
        } else {
            if let split = content.firstIndex(of: 0) {
                let descData = content.subdata(in: 0..<split)
                let textData = content.subdata(in: (split + 1)..<content.count)
                let enc: String.Encoding = encoding == 3 ? .utf8 : .isoLatin1
                let desc = (String(data: descData, encoding: enc) ?? String(data: descData, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let text = (String(data: textData, encoding: enc) ?? String(data: textData, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return (desc, text)
            }
        }
        return nil
    }

    /// Captures release-type tags by normalized key (uppercased, spaces/underscores/slashes removed). Returns true when consumed,
    /// so these keys are never misread as the album name by the generic "ALBUM"-contains fallbacks.
    static func captureReleaseTag(key: String, value: String, meta: inout ParsedAudioMetadata) -> Bool {
        let k = String(key.uppercased().unicodeScalars.filter { $0 != " " && $0 != "_" && $0 != "/" && $0 != "-" }.map(Character.init))
        let v = value.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
        switch k {
        case "RELEASETYPE", "MUSICBRAINZALBUMTYPE":
            if !v.isEmpty { meta.releaseTypeTags.append(v) }
            return true
        case "RELEASESTATUS", "MUSICBRAINZALBUMSTATUS":
            return true
        case "ALBUMVERSION":
            if meta.albumVersionTag == nil, !v.isEmpty { meta.albumVersionTag = v }
            return true
        case "COMPILATION":
            meta.compilationTag = (v == "1" || v.lowercased() == "true" || v.lowercased() == "yes")
            return true
        default:
            return false
        }
    }

    /// Decodes user-defined TXXX text frames (description + value).
    private static func decodeTXXXFrame(_ data: Data) -> (description: String, value: String)? {
        // Ensure preconditions are met before proceeding
        guard data.count > 2 else { return nil }
        // Encoding
        let encoding = data[0]
        // Content
        let content = data.subdata(in: 1..<data.count)

        if encoding == 1 || encoding == 2 {
            // UTF-16: find double-null terminator 0x00, 0x00
            var splitIndex: Int?
            // I
            var i = 0
            while i + 1 < content.count {
                if content[i] == 0 && content[i+1] == 0 {
                    splitIndex = i
                    break
                }
                i += 2
            }
            if let split = splitIndex {
                // Desc data
                let descData = content.subdata(in: 0..<split)
                // Val data
                let valData = content.subdata(in: (split + 2)..<content.count)
                // Desc
                let desc = (String(data: descData, encoding: .utf16) ?? String(data: descData, encoding: .utf16BigEndian))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                // Val
                let val = (String(data: valData, encoding: .utf16) ?? String(data: valData, encoding: .utf16BigEndian))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return (desc, val)
            }
        } else {
            // UTF-8 or ISO-8859-1: find single-null terminator 0x00
            if let split = content.firstIndex(of: 0) {
                // Desc data
                let descData = content.subdata(in: 0..<split)
                // Val data
                let valData = content.subdata(in: (split + 1)..<content.count)
                // Enc
                let enc: String.Encoding = encoding == 3 ? .utf8 : .isoLatin1
                // Desc
                let desc = (String(data: descData, encoding: enc) ?? String(data: descData, encoding: .utf8) ?? String(data: descData, encoding: .isoLatin1))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                // Val
                let val = (String(data: valData, encoding: enc) ?? String(data: valData, encoding: .utf8) ?? String(data: valData, encoding: .isoLatin1))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return (desc, val)
            }
        }
        return nil
    }

    /// Extracts raw JPEG/PNG image data from metadata payloads by inspecting standard file magic numbers.
    private static func extractImageData(from payload: Data) -> Data? {
        // Ensure preconditions are met before proceeding
        guard payload.count > 16 else { return nil }

        // 1. Direct search for JPEG magic header (0xFF, 0xD8, 0xFF)
        for i in 0..<(payload.count - 3) {
            if payload[i] == 0xFF && payload[i+1] == 0xD8 && payload[i+2] == 0xFF {
                return payload.subdata(in: i..<payload.count)
            }
        }

        // 2. Direct search for PNG magic header (0x89, 0x50, 0x4E, 0x47)
        for i in 0..<(payload.count - 4) {
            if payload[i] == 0x89 && payload[i+1] == 0x50 && payload[i+2] == 0x4E && payload[i+3] == 0x47 {
                return payload.subdata(in: i..<payload.count)
            }
        }

        // 3. Fallback standard ID3 offset skip
        let encoding = payload[0]
        // Ptr
        var ptr = 1
        while ptr < payload.count && payload[ptr] != 0 { ptr += 1 }
        ptr += 1 // skip MIME
        if ptr < payload.count { ptr += 1 } // skip pic type
        if encoding == 1 || encoding == 2 {
            while ptr + 1 < payload.count && (payload[ptr] != 0 || payload[ptr+1] != 0) { ptr += 2 }
            ptr += 2
        } else {
            while ptr < payload.count && payload[ptr] != 0 { ptr += 1 }
            ptr += 1
        }
        if ptr < payload.count && payload.count - ptr > 16 {
            return payload.subdata(in: ptr..<payload.count)
        }
        return nil
    }

    // Decode id3 string (supports ID3v2.4 null-separated multi-value strings)
    private static func decodeID3String(_ data: Data, joinSeparator: String? = nil) -> String? {
        // Ensure preconditions are met before proceeding
        guard !data.isEmpty else { return nil }
        if data.count == 1 { return nil }

        // Encoding
        let encoding = data[0]
        // Content
        let content = data.subdata(in: 1..<data.count)

        var result: String?
        switch encoding {
        case 0: // ISO-8859-1
            result = String(data: content, encoding: .isoLatin1) ?? String(data: content, encoding: .utf8)
        case 1: // UTF-16 with BOM
            result = String(data: content, encoding: .utf16) ?? String(data: content, encoding: .utf16LittleEndian) ?? String(data: content, encoding: .utf16BigEndian) ?? String(data: content, encoding: .utf8)
        case 2: // UTF-16BE
            result = String(data: content, encoding: .utf16BigEndian) ?? String(data: content, encoding: .utf16)
        case 3: // UTF-8
            result = String(data: content, encoding: .utf8) ?? String(data: content, encoding: .isoLatin1)
        default:
            result = String(data: data, encoding: .utf8) ??
                     String(data: data, encoding: .isoLatin1) ??
                     String(data: content, encoding: .utf8) ??
                     String(data: content, encoding: .isoLatin1)
        }

        if result == nil {
            result = String(data: content, encoding: .utf8) ?? String(data: data, encoding: .utf8) ?? String(data: content, encoding: .isoLatin1)
        }

        guard let raw = result else { return nil }
        let trimSet = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0"))
        let clean = raw.trimmingCharacters(in: trimSet)
        guard !clean.isEmpty else { return nil }
        if clean.contains("\0") {
            let parts = clean.split(separator: "\0").map {
                String($0).trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter { !$0.isEmpty }
            if let sep = joinSeparator {
                var unique: [String] = []
                for part in parts where !unique.contains(where: { $0.caseInsensitiveCompare(part) == .orderedSame }) {
                    unique.append(part)
                }
                return unique.isEmpty ? nil : unique.joined(separator: sep)
            }
            return parts.first
        }
        return clean
    }

    // MARK: - M4A / MP4 / AAC ISO-BMFF & QuickTime Binary Atom Parser

    // Read m4a
    private static func readM4A(handle: FileHandle, fileSize: Int64, includeAllTags: Bool) -> ParsedAudioMetadata? {
        // Meta
        var meta = ParsedAudioMetadata()
        meta.formatDescription = "AAC (MPEG-4)"
        meta.sampleRate = 44100.0
        meta.channelCount = 2

        // File offset
        var fileOffset: UInt64 = 0

        while fileOffset + 8 <= UInt64(fileSize) {
            try? handle.seek(toOffset: fileOffset)
            // Ensure preconditions are met before proceeding
            guard let header = try? handle.read(upToCount: 8), header.count == 8 else { break }

            // Box size
            var boxSize = (UInt64(header[0]) << 24) | (UInt64(header[1]) << 16) | (UInt64(header[2]) << 8) | UInt64(header[3])
            // Box type
            let boxType = String(decoding: header[4..<8], as: UTF8.self)
            var headerSize: UInt64 = 8

            if boxSize == 1 {
                // 64-bit extended box size
                guard let extHeader = try? handle.read(upToCount: 8), extHeader.count == 8 else { break }
                boxSize = (UInt64(extHeader[0]) << 56) | (UInt64(extHeader[1]) << 48) | (UInt64(extHeader[2]) << 40) | (UInt64(extHeader[3]) << 32) |
                          (UInt64(extHeader[4]) << 24) | (UInt64(extHeader[5]) << 16) | (UInt64(extHeader[6]) << 8) | UInt64(extHeader[7])
                headerSize = 16
            } else if boxSize == 0 {
                boxSize = UInt64(fileSize) - fileOffset
            }

            // Ensure preconditions are met before proceeding
            guard boxSize >= headerSize else { break }
            let payloadSize = boxSize - headerSize

            if boxType == "moov" || boxType == "meta" {
                if payloadSize > 32 * 1024 * 1024 {
                    meta.needsAVAssetFallback = true
                }
                let readSize = Int(min(payloadSize, 32 * 1024 * 1024))
                if readSize > 0, let boxData = try? handle.read(upToCount: readSize) {
                    if boxType == "moov" {
                        parseMoovAtom(data: boxData, meta: &meta, includeAllTags: includeAllTags)
                    } else {
                        parseMetaBox(data: boxData, meta: &meta, includeAllTags: includeAllTags)
                    }
                }
                if meta.album != nil && meta.title != nil && meta.artist != nil {
                    break
                }
            }

            fileOffset += boxSize
        }

        if meta.duration > 0 && fileSize > 0 {
            meta.bitRate = Double(fileSize * 8) / meta.duration
        }

        if meta.artist == nil {
            meta.artist = meta.author ?? meta.performer
        }

        return meta
    }

    private static func readBoxHeader(in data: Data, at offset: Int) -> (size: Int, type: String, headerLen: Int)? {
        guard offset + 8 <= data.count else { return nil }
        let rawSize = (UInt64(data[offset]) << 24) | (UInt64(data[offset+1]) << 16) | (UInt64(data[offset+2]) << 8) | UInt64(data[offset+3])
        let boxType = String(data: data.subdata(in: (offset + 4)..<(offset + 8)), encoding: .isoLatin1)
            ?? String(decoding: data[(offset + 4)..<(offset + 8)], as: UTF8.self)

        var size64 = rawSize
        var headerLen = 8
        if rawSize == 1 {
            guard offset + 16 <= data.count else { return nil }
            size64 = (UInt64(data[offset+8]) << 56) | (UInt64(data[offset+9]) << 48) | (UInt64(data[offset+10]) << 40) | (UInt64(data[offset+11]) << 32) |
                     (UInt64(data[offset+12]) << 24) | (UInt64(data[offset+13]) << 16) | (UInt64(data[offset+14]) << 8) | UInt64(data[offset+15])
            headerLen = 16
        } else if rawSize == 0 {
            size64 = UInt64(data.count - offset)
        }

        guard size64 >= UInt64(headerLen), size64 <= UInt64(data.count - offset) else { return nil }
        return (Int(size64), boxType, headerLen)
    }

    // Parse moov atom
    private static func parseMoovAtom(data: Data, meta: inout ParsedAudioMetadata, includeAllTags: Bool) {
        var offset = 0

        while let box = readBoxHeader(in: data, at: offset) {
            let payloadStart = offset + box.headerLen
            let boxEnd = offset + box.size

            if box.type == "mvhd" {
                if payloadStart + 1 <= boxEnd {
                    let version = data[payloadStart]
                    if version == 0 && payloadStart + 20 <= boxEnd {
                        let timescale = (UInt32(data[payloadStart+12]) << 24) | (UInt32(data[payloadStart+13]) << 16) | (UInt32(data[payloadStart+14]) << 8) | UInt32(data[payloadStart+15])
                        let duration = (UInt32(data[payloadStart+16]) << 24) | (UInt32(data[payloadStart+17]) << 16) | (UInt32(data[payloadStart+18]) << 8) | UInt32(data[payloadStart+19])
                        if timescale > 0 {
                            meta.duration = Double(duration) / Double(timescale)
                        }
                    } else if version == 1 && payloadStart + 32 <= boxEnd {
                        let timescale = (UInt32(data[payloadStart+20]) << 24) | (UInt32(data[payloadStart+21]) << 16) | (UInt32(data[payloadStart+22]) << 8) | UInt32(data[payloadStart+23])
                        let duration = (UInt64(data[payloadStart+24]) << 56) | (UInt64(data[payloadStart+25]) << 48) | (UInt64(data[payloadStart+26]) << 40) | (UInt64(data[payloadStart+27]) << 32) |
                                       (UInt64(data[payloadStart+28]) << 24) | (UInt64(data[payloadStart+29]) << 16) | (UInt64(data[payloadStart+30]) << 8) | UInt64(data[payloadStart+31])
                        if timescale > 0 {
                            meta.duration = Double(duration) / Double(timescale)
                        }
                    }
                }
            } else if box.type == "udta" {
                let subData = data.subdata(in: payloadStart..<boxEnd)
                parseUdtaAtom(data: subData, meta: &meta, includeAllTags: includeAllTags)
            } else if box.type == "trak" {
                let subData = data.subdata(in: payloadStart..<boxEnd)
                parseMoovAtom(data: subData, meta: &meta, includeAllTags: includeAllTags)
            } else if box.type == "meta" {
                let subData = data.subdata(in: payloadStart..<boxEnd)
                parseMetaBox(data: subData, meta: &meta, includeAllTags: includeAllTags)
            } else if box.type == "ilst" {
                let ilstData = data.subdata(in: payloadStart..<boxEnd)
                parseIlstAtom(data: ilstData, mdtaKeys: [], meta: &meta, includeAllTags: includeAllTags)
            }

            offset = boxEnd
        }
    }

    private static let knownMetaChildTypes: Set<String> = [
        "hdlr", "keys", "ilst", "mhdr", "dinf", "pitm", "iinf", "free", "skip", "iloc", "idat"
    ]

    private static func isValidMetaChildAt(_ data: Data, offset: Int) -> Bool {
        guard let box = readBoxHeader(in: data, at: offset) else { return false }
        return knownMetaChildTypes.contains(box.type)
    }

    /// Parses an ISO-BMFF FullBox `meta` (4-byte ver/flags) OR QuickTime `meta` (0-byte header), including `keys` + `ilst`.
    private static func parseMetaBox(data: Data, meta: inout ParsedAudioMetadata, includeAllTags: Bool) {
        meta.hasEmbeddedMetadataContainer = true
        guard data.count >= 8 else { return }

        var startOffset = 0
        let startsWithZeroVerFlags = data[0] == 0 && data[1] == 0 && data[2] == 0 && data[3] == 0
        if startsWithZeroVerFlags && isValidMetaChildAt(data, offset: 4) {
            startOffset = 4
        } else if isValidMetaChildAt(data, offset: 0) {
            startOffset = 0
        } else if data.count >= 12 {
            startOffset = 4
        }

        var mdtaKeys: [String] = []
        var pendingIlstSlices: [Data] = []
        var offset = startOffset

        while let box = readBoxHeader(in: data, at: offset) {
            let payloadStart = offset + box.headerLen
            let boxEnd = offset + box.size
            let subData = data.subdata(in: payloadStart..<boxEnd)

            if box.type == "keys" {
                mdtaKeys = parseMdtaKeys(data: subData)
            } else if box.type == "ilst" {
                pendingIlstSlices.append(subData)
            } else if box.type == "meta" {
                parseMetaBox(data: subData, meta: &meta, includeAllTags: includeAllTags)
            } else if box.type == "udta" {
                parseUdtaAtom(data: subData, meta: &meta, includeAllTags: includeAllTags)
            }

            offset = boxEnd
        }

        for ilstData in pendingIlstSlices {
            parseIlstAtom(data: ilstData, mdtaKeys: mdtaKeys, meta: &meta, includeAllTags: includeAllTags)
        }
    }

    /// Parses QuickTime `mdta` `keys` atom into 0-based array (referenced 1-based by `ilst`).
    private static func parseMdtaKeys(data: Data) -> [String] {
        guard data.count >= 8 else { return [] }
        let entryCount = Int((UInt32(data[4]) << 24) | (UInt32(data[5]) << 16) | (UInt32(data[6]) << 8) | UInt32(data[7]))
        guard entryCount > 0, entryCount <= 1000 else { return [] }

        var keys: [String] = []
        keys.reserveCapacity(entryCount)
        var offset = 8
        for _ in 0..<entryCount {
            guard offset + 8 <= data.count else { break }
            let keySize = Int((UInt32(data[offset]) << 24) | (UInt32(data[offset+1]) << 16) | (UInt32(data[offset+2]) << 8) | UInt32(data[offset+3]))
            guard keySize >= 8, offset + keySize <= data.count else { break }
            let keyNameData = data.subdata(in: (offset + 8)..<(offset + keySize))
            let keyName = String(data: keyNameData, encoding: .utf8) ?? String(decoding: keyNameData, as: UTF8.self)
            keys.append(keyName.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0"))))
            offset += keySize
        }
        return keys
    }

    /// Parses `udta` atoms, supporting nested `meta`/`ilst` as well as direct QuickTime `©xxx` and 3GPP text boxes.
    private static func parseUdtaAtom(data: Data, meta: inout ParsedAudioMetadata, includeAllTags: Bool) {
        var offset = 0
        while let box = readBoxHeader(in: data, at: offset) {
            let payloadStart = offset + box.headerLen
            let boxEnd = offset + box.size
            let subData = data.subdata(in: payloadStart..<boxEnd)

            switch box.type {
            case "meta":
                parseMetaBox(data: subData, meta: &meta, includeAllTags: includeAllTags)
            case "ilst":
                parseIlstAtom(data: subData, mdtaKeys: [], meta: &meta, includeAllTags: includeAllTags)
            case "©nam", "©ART", "©alb", "©day", "©gen", "©wrt", "©cmt", "©lyr", "aART":
                meta.hasEmbeddedMetadataContainer = true
                if let str = decodeQuickTimeUdtaText(subData) {
                    switch box.type {
                    case "©nam":
                        if !meta.sawPrimaryTitle { meta.title = str; meta.sawPrimaryTitle = true }
                    case "©ART":
                        if !meta.sawPrimaryArtist { meta.artist = str; meta.sawPrimaryArtist = true }
                    case "©alb":
                        if !meta.sawPrimaryAlbum { meta.album = str; meta.sawPrimaryAlbum = true }
                    case "aART":
                        if !meta.sawPrimaryAlbumArtist { meta.albumArtist = str; meta.sawPrimaryAlbumArtist = true }
                    case "©day":
                        if meta.year == nil, let y = MetadataSanitizer.extract4DigitYear(from: str) { meta.year = y }
                    case "©gen":
                        if meta.genre == nil { meta.genre = str }
                    case "©wrt":
                        if meta.composer == nil { meta.composer = str }
                    case "©cmt":
                        if meta.comment == nil { meta.comment = str }
                    case "©lyr":
                        if meta.lyrics == nil { meta.lyrics = str }
                    default:
                        break
                    }
                }
            case "titl", "albm", "perf", "auth", "gnre", "dscp", "yrrc":
                meta.hasEmbeddedMetadataContainer = true
                if box.type == "yrrc" && subData.count >= 6 {
                    let yr = (Int(subData[4]) << 8) | Int(subData[5])
                    if meta.year == nil && (1900...2099).contains(yr) { meta.year = yr }
                } else if subData.count > 6 {
                    let textSlice = subData.subdata(in: 6..<subData.count)
                    let trimSet = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0"))
                    if let raw = (String(data: textSlice, encoding: .utf8) ?? String(data: textSlice, encoding: .utf16) ?? String(data: textSlice, encoding: .isoLatin1)) {
                        let firstPart = raw.split(separator: "\0", maxSplits: 1).first.map(String.init) ?? raw
                        let str = firstPart.trimmingCharacters(in: trimSet)
                        if !str.isEmpty {
                            switch box.type {
                            case "titl": if !meta.sawPrimaryTitle { meta.title = str; meta.sawPrimaryTitle = true }
                            case "albm": if !meta.sawPrimaryAlbum { meta.album = str; meta.sawPrimaryAlbum = true }
                            case "perf": if !meta.sawPrimaryArtist { meta.artist = str; meta.sawPrimaryArtist = true }
                            case "auth": if meta.author == nil { meta.author = str }
                            case "gnre": if meta.genre == nil { meta.genre = str }
                            case "dscp": if meta.comment == nil { meta.comment = str }
                            default: break
                            }
                        }
                    }
                }
            default:
                break
            }

            offset = boxEnd
        }
    }

    private static func decodeQuickTimeUdtaText(_ data: Data) -> String? {
        guard !data.isEmpty else { return nil }
        let trimSet = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0"))
        if data.count >= 4 {
            let len = (Int(data[0]) << 8) | Int(data[1])
            if len > 0 && 4 + len <= data.count {
                let textData = data.subdata(in: 4..<(4 + len))
                if let s = (String(data: textData, encoding: .utf8) ?? String(data: textData, encoding: .isoLatin1) ?? String(data: textData, encoding: .utf16))?.trimmingCharacters(in: trimSet), !s.isEmpty {
                    return s
                }
            }
        }
        let s = (String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1))?.trimmingCharacters(in: trimSet)
        return s?.isEmpty == false ? s : nil
    }

    private static func decodeMP4DataText(_ content: Data, typeFlags: Int, allowImplicitZero: Bool) -> String? {
        guard !content.isEmpty else { return nil }
        let decoded: String?
        switch typeFlags {
        case 1, 4:
            decoded = String(data: content, encoding: .utf8) ?? String(data: content, encoding: .isoLatin1) ?? String(data: content, encoding: .utf16)
        case 2, 5:
            decoded = String(data: content, encoding: .utf16BigEndian) ?? String(data: content, encoding: .utf16) ?? String(data: content, encoding: .utf8)
        case 3:
            decoded = String(data: content, encoding: .shiftJIS) ?? String(data: content, encoding: .utf8) ?? String(data: content, encoding: .isoLatin1)
        case 0 where allowImplicitZero:
            decoded = String(data: content, encoding: .utf8) ?? String(data: content, encoding: .utf16BigEndian) ?? String(data: content, encoding: .isoLatin1)
        default:
            return nil
        }
        let trimSet = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0"))
        let cleaned = decoded?.trimmingCharacters(in: trimSet)
        return cleaned?.isEmpty == false ? cleaned : nil
    }

    private static let binaryIlstAtoms: Set<String> = ["trkn", "disk", "tmpo", "covr", "cpil", "gnre"]

    // Parse ilst atom
    private static func parseIlstAtom(data: Data, mdtaKeys: [String] = [], meta: inout ParsedAudioMetadata, includeAllTags: Bool) {
        meta.hasEmbeddedMetadataContainer = true
        var offset = 0

        while offset + 8 <= data.count {
            let itemSize = (Int(data[offset]) << 24) | (Int(data[offset+1]) << 16) | (Int(data[offset+2]) << 8) | Int(data[offset+3])
            guard itemSize >= 8, offset + itemSize <= data.count else { break }

            let rawTypeBytes = data.subdata(in: (offset + 4)..<(offset + 8))
            let mdtaIndex = Int((UInt32(rawTypeBytes[0]) << 24) | (UInt32(rawTypeBytes[1]) << 16) | (UInt32(rawTypeBytes[2]) << 8) | UInt32(rawTypeBytes[3]))
            let mdtaKeyName: String? = (!mdtaKeys.isEmpty && mdtaIndex >= 1 && mdtaIndex <= mdtaKeys.count) ? mdtaKeys[mdtaIndex - 1] : nil

            // Decode ISO-Latin-1 so leading 0xA9 bytes (e.g. "©nam", "©ART", "©alb", "©day", "©gen") match cleanly
            let itemType = String(data: rawTypeBytes, encoding: .isoLatin1) ?? String(decoding: rawTypeBytes, as: UTF8.self)
            let itemPayload = data.subdata(in: (offset + 8)..<(offset + itemSize))
            offset += itemSize

            if mdtaKeyName == nil && itemType == "----" {
                parseFreeformAtom(data: itemPayload, meta: &meta, includeAllTags: includeAllTags)
                continue
            }

            // Find all "data" atoms inside item payload
            var dataOffset = 0
            while dataOffset + 16 <= itemPayload.count {
                let dSize = (Int(itemPayload[dataOffset]) << 24) | (Int(itemPayload[dataOffset+1]) << 16) | (Int(itemPayload[dataOffset+2]) << 8) | Int(itemPayload[dataOffset+3])
                guard dSize >= 16, dataOffset + dSize <= itemPayload.count else { break }
                let dType = String(decoding: itemPayload[dataOffset+4..<dataOffset+8], as: UTF8.self)

                if dType == "data" {
                    let typeFlags = (Int(itemPayload[dataOffset+8]) << 24) | (Int(itemPayload[dataOffset+9]) << 16) | (Int(itemPayload[dataOffset+10]) << 8) | Int(itemPayload[dataOffset+11])
                    let content = itemPayload.subdata(in: (dataOffset + 16)..<(dataOffset + dSize))

                    if let mdtaKey = mdtaKeyName {
                        applyMdtaTag(key: mdtaKey, typeFlags: typeFlags, content: content, meta: &meta, includeAllTags: includeAllTags)
                        dataOffset += dSize
                        continue
                    }

                    if itemType == "cpil" {
                        let isComp = content.contains { $0 != 0 }
                        meta.compilationTag = isComp
                        meta.recordAdditionalTag(rawKey: itemType, label: "COMPILATION", value: isComp ? "Yes" : "No", includeAllTags: includeAllTags)
                        dataOffset += dSize
                        continue
                    }

                    let allowZeroText = !binaryIlstAtoms.contains(itemType.lowercased())
                    if let str = decodeMP4DataText(content, typeFlags: typeFlags, allowImplicitZero: allowZeroText) {
                        let lowerType = itemType.lowercased()
                        if itemType == "sonm" {
                            meta.recordAdditionalTag(rawKey: itemType, label: "TITLE SORT", value: str, includeAllTags: includeAllTags)
                        } else if itemType == "©nam" || lowerType == "titl" {
                            if !meta.sawPrimaryTitle {
                                meta.title = str
                                meta.sawPrimaryTitle = true
                            }
                        } else if itemType == "©ART" || lowerType == "art " {
                            if !meta.sawPrimaryArtist {
                                meta.artist = str
                                meta.sawPrimaryArtist = true
                            } else if let existing = meta.artist, !existing.localizedCaseInsensitiveContains(str) {
                                meta.artist = "\(existing), \(str)"
                            }
                        } else if lowerType == "soar" {
                            if !meta.sawPrimaryArtist && meta.artist == nil { meta.artist = str }
                            meta.recordAdditionalTag(rawKey: itemType, label: "ARTIST SORT", value: str, includeAllTags: includeAllTags)
                        } else if itemType == "©wrt" {
                            if meta.composer == nil { meta.composer = str }
                        } else if itemType == "©aut" || lowerType == "auth" {
                            if meta.author == nil { meta.author = str }
                        } else if itemType == "©alb" || lowerType == "alb " {
                            if !meta.sawPrimaryAlbum {
                                meta.album = str
                                meta.sawPrimaryAlbum = true
                            }
                        } else if lowerType == "soal" {
                            if !meta.sawPrimaryAlbum && meta.album == nil { meta.album = str }
                            meta.recordAdditionalTag(rawKey: itemType, label: "ALBUM SORT", value: str, includeAllTags: includeAllTags)
                        } else if itemType == "aART" || lowerType == "aart" {
                            if !meta.sawPrimaryAlbumArtist {
                                meta.albumArtist = str
                                meta.sawPrimaryAlbumArtist = true
                            } else if let existing = meta.albumArtist, !existing.localizedCaseInsensitiveContains(str) {
                                meta.albumArtist = "\(existing), \(str)"
                            }
                        } else if lowerType == "soaa" {
                            if !meta.sawPrimaryAlbumArtist && meta.albumArtist == nil { meta.albumArtist = str }
                            meta.recordAdditionalTag(rawKey: itemType, label: "ALBUM ARTIST SORT", value: str, includeAllTags: includeAllTags)
                        } else if itemType == "©gen" || lowerType == "gnre" {
                            if meta.genre == nil { meta.genre = str }
                        } else if itemType == "©lyr" {
                            if meta.lyrics == nil { meta.lyrics = str }
                        } else if itemType == "©day" {
                            if let y = MetadataSanitizer.extract4DigitYear(from: str) {
                                meta.year = y
                            }
                        } else if itemType == "©cmt" || itemType == "desc" {
                            let isDesc = (itemType == "desc")
                            if meta.comment == nil { meta.comment = str }
                            meta.recordAdditionalTag(rawKey: itemType, label: isDesc ? "DESCRIPTION" : "COMMENT", value: str, includeAllTags: includeAllTags)
                        } else if itemType == "©grp" {
                            if meta.grouping == nil { meta.grouping = str }
                            meta.recordAdditionalTag(rawKey: itemType, label: "GROUPING", value: str, includeAllTags: includeAllTags)
                        } else if itemType == "cprt" {
                            meta.recordAdditionalTag(rawKey: itemType, label: "COPYRIGHT", value: str, includeAllTags: includeAllTags)
                        } else if itemType == "©too" {
                            meta.recordAdditionalTag(rawKey: itemType, label: "ENCODER", value: str, includeAllTags: includeAllTags)
                        } else if itemType == "ldes" {
                            meta.recordAdditionalTag(rawKey: itemType, label: "LONG DESCRIPTION", value: str, includeAllTags: includeAllTags)
                        } else {
                            meta.recordAdditionalTag(rawKey: itemType, label: itemType.uppercased(), value: str, includeAllTags: includeAllTags)
                        }
                        if meta.lyrics == nil && str.count > 60 && (str.contains("\n") || str.contains("\r") || str.contains("[0")) {
                            meta.lyrics = str
                        }
                    } else if typeFlags == 0 || typeFlags == 21 {
                        // Raw binary / signed integer
                        if itemType == "trkn" && content.count >= 4 {
                            let track = (Int(content[2]) << 8) | Int(content[3])
                            if track > 0 { meta.trackNumber = track }
                            if content.count >= 6 {
                                let total = (Int(content[4]) << 8) | Int(content[5])
                                if total > 0 { meta.totalTracks = total }
                            }
                        } else if itemType == "disk" && content.count >= 4 {
                            let disc = (Int(content[2]) << 8) | Int(content[3])
                            if disc > 0 { meta.discNumber = disc }
                            if content.count >= 6 {
                                let totalDiscs = (Int(content[4]) << 8) | Int(content[5])
                                if totalDiscs > 0 { meta.discTotal = totalDiscs }
                            }
                        } else if itemType == "gnre" && content.count >= 2 {
                            let genreIndex = (Int(content[0]) << 8) | Int(content[1])
                            if genreIndex >= 1 && genreIndex <= id3v1Genres.count && meta.genre == nil {
                                meta.genre = id3v1Genres[genreIndex - 1]
                            }
                        } else if itemType == "tmpo" && content.count >= 2 {
                            var bpm = 0
                            for b in content.prefix(4) { bpm = (bpm << 8) | Int(b) }
                            if bpm > 0 {
                                meta.recordAdditionalTag(rawKey: itemType, label: "BPM", value: String(bpm), includeAllTags: includeAllTags)
                            }
                        } else if (itemType == "covr" || itemType.lowercased().contains("covr")) && meta.artworkData == nil {
                            meta.artworkData = extractImageData(from: content) ?? content
                        }
                    } else if typeFlags == 13 || typeFlags == 14 || itemType == "covr" || itemType.lowercased().contains("covr") {
                        // JPEG / PNG Artwork
                        if meta.artworkData == nil {
                            meta.artworkData = extractImageData(from: content) ?? content
                        }
                    }
                }
                dataOffset += dSize
            }
        }
    }

    private static func applyMdtaTag(key: String, typeFlags: Int, content: Data, meta: inout ParsedAudioMetadata, includeAllTags: Bool) {
        if typeFlags == 13 || typeFlags == 14 {
            if meta.artworkData == nil {
                meta.artworkData = extractImageData(from: content) ?? content
            }
            return
        }
        guard let str = decodeMP4DataText(content, typeFlags: typeFlags, allowImplicitZero: true) else { return }

        var shortKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["com.apple.quicktime.", "org.mp4ra.", "com.apple.itunes."] {
            if shortKey.lowercased().hasPrefix(prefix) {
                shortKey = String(shortKey.dropFirst(prefix.count))
                break
            }
        }
        let normKey = normalizeCustomTagKey(shortKey)
        let label = shortKey.uppercased().replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " ")

        if captureReleaseTag(key: shortKey, value: str, meta: &meta) {
            meta.recordAdditionalTag(rawKey: "mdta:\(key)", label: label, value: str, includeAllTags: includeAllTags)
            return
        }
        if titleTagAllowlist.contains(normKey) {
            if !meta.sawPrimaryTitle { meta.title = str; meta.sawPrimaryTitle = true }
        } else if artistTagAllowlist.contains(normKey) {
            if !meta.sawPrimaryArtist { meta.artist = str; meta.sawPrimaryArtist = true }
        } else if albumTagAllowlist.contains(normKey) {
            if !meta.sawPrimaryAlbum { meta.album = str; meta.sawPrimaryAlbum = true }
        } else if albumArtistTagAllowlist.contains(normKey) {
            if !meta.sawPrimaryAlbumArtist { meta.albumArtist = str; meta.sawPrimaryAlbumArtist = true }
        } else if normKey == "CREATIONDATE" || yearTagAllowlist.contains(normKey) {
            if meta.year == nil, let y = MetadataSanitizer.extract4DigitYear(from: str) { meta.year = y }
        } else if normKey == "GENRE" {
            if meta.genre == nil { meta.genre = str }
        } else if normKey == "AUTHOR" || normKey == "AUTHORS" {
            if meta.author == nil { meta.author = str }
        } else if normKey == "COMPOSER" || normKey == "WRITER" {
            if meta.composer == nil { meta.composer = str }
        } else if normKey == "PERFORMER" || normKey == "CONDUCTOR" {
            if meta.performer == nil { meta.performer = str }
        } else if normKey == "LYRICS" || normKey == "UNSYNCEDLYRICS" {
            if meta.lyrics == nil { meta.lyrics = str }
        } else if normKey == "COMMENT" || normKey == "DESCRIPTION" {
            if meta.comment == nil { meta.comment = str }
            meta.recordAdditionalTag(rawKey: "mdta:\(key)", label: label, value: str, includeAllTags: includeAllTags)
        } else {
            meta.recordAdditionalTag(rawKey: "mdta:\(key)", label: label, value: str, includeAllTags: includeAllTags)
        }
    }

    /// Decodes ISO-BMFF freeform "----" atoms (iTunes custom tags written by Picard, Mp3tag, TagLib).
    private static func parseFreeformAtom(data: Data, meta: inout ParsedAudioMetadata, includeAllTags: Bool) {
        var offset = 0
        var tagKey: String?
        var tagValues: [String] = []

        while offset + 8 <= data.count {
            let atomSize = (Int(data[offset]) << 24) | (Int(data[offset+1]) << 16) | (Int(data[offset+2]) << 8) | Int(data[offset+3])
            guard atomSize >= 8, offset + atomSize <= data.count else { break }
            let atomType = String(decoding: data[offset+4..<offset+8], as: UTF8.self)

            if atomType == "name" && atomSize > 12 {
                tagKey = String(data: data.subdata(in: (offset + 12)..<(offset + atomSize)), encoding: .utf8)?
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
                    .uppercased()
            } else if atomType == "data" && atomSize >= 16 {
                let typeFlags = (Int(data[offset+8]) << 24) | (Int(data[offset+9]) << 16) | (Int(data[offset+10]) << 8) | Int(data[offset+11])
                let content = data.subdata(in: (offset + 16)..<(offset + atomSize))
                if let val = decodeMP4DataText(content, typeFlags: typeFlags, allowImplicitZero: true), !val.isEmpty {
                    tagValues.append(val)
                }
            }
            offset += atomSize
        }

        if let key = tagKey, let val = tagValues.first, !val.isEmpty {
            let normKey = normalizeCustomTagKey(key)
            let joinedVal = tagValues.joined(separator: ", ")
            let label = key.replacingOccurrences(of: "_", with: " ")
            if captureReleaseTag(key: key, value: val, meta: &meta) {
                meta.recordAdditionalTag(rawKey: "----:\(key)", label: label, value: joinedVal, includeAllTags: includeAllTags)
                return
            }
            if normKey == "COMPOSER" || normKey == "WRITER" {
                if meta.composer == nil { meta.composer = joinedVal }
            } else if normKey == "CONDUCTOR" || normKey == "PERFORMER" {
                if meta.performer == nil { meta.performer = joinedVal }
                meta.recordAdditionalTag(rawKey: "----:\(key)", label: label, value: joinedVal, includeAllTags: includeAllTags)
            } else if normKey == "COMMENT" || normKey == "DESCRIPTION" {
                if meta.comment == nil { meta.comment = val }
                meta.recordAdditionalTag(rawKey: "----:\(key)", label: label, value: val, includeAllTags: includeAllTags)
            } else if normKey == "DISCTOTAL" || normKey == "TOTALDISCS" {
                if meta.discTotal == nil, let n = Int(val), n > 0 { meta.discTotal = n }
            } else if normKey == "TRACKTOTAL" || normKey == "TOTALTRACKS" {
                if meta.totalTracks == nil, let n = Int(val), n > 0 { meta.totalTracks = n }
            } else if !key.contains("REPLAYGAIN") && !key.contains("MUSICBRAINZ") {
                if (key.contains("LYRIC") || key.contains("UNSYNCED") || key.contains("SYNCED") || key.contains("WORDS") || normKey == "TEXT") && meta.lyrics == nil {
                    meta.lyrics = val
                } else if albumArtistTagAllowlist.contains(normKey) && !meta.sawPrimaryAlbumArtist && meta.albumArtist == nil {
                    meta.albumArtist = joinedVal
                } else if albumTagAllowlist.contains(normKey) && !meta.sawPrimaryAlbum && meta.album == nil {
                    meta.album = val
                } else if normKey == "AUTHOR" || normKey == "AUTHORS" {
                    if meta.author == nil { meta.author = val }
                } else if artistTagAllowlist.contains(normKey) && !meta.sawPrimaryArtist && meta.artist == nil {
                    meta.artist = joinedVal
                } else if titleTagAllowlist.contains(normKey) && !meta.sawPrimaryTitle && meta.title == nil {
                    meta.title = val
                } else if yearTagAllowlist.contains(normKey) && meta.year == nil {
                    if let y = MetadataSanitizer.extract4DigitYear(from: val) {
                        meta.year = y
                    }
                } else if meta.lyrics == nil && val.count > 60 && (val.contains("\n") || val.contains("\r") || val.contains("[0")) {
                    meta.lyrics = val
                } else {
                    meta.recordAdditionalTag(rawKey: "----:\(key)", label: label, value: joinedVal, includeAllTags: includeAllTags)
                }
            } else {
                meta.recordAdditionalTag(rawKey: "----:\(key)", label: label, value: joinedVal, includeAllTags: includeAllTags)
            }
        }
    }

    // MARK: - FLAC Binary Decoder (STREAMINFO & VORBIS_COMMENT)

    // Read flac
    private static func readFLAC(handle: FileHandle, fileSize: Int64, includeAllTags: Bool) -> ParsedAudioMetadata? {
        var meta = ParsedAudioMetadata()
        meta.formatDescription = "Free Lossless Audio (FLAC)"

        guard var magic = try? handle.read(upToCount: 4), magic.count == 4 else { return nil }

        // Optional leading ID3v2 tag before "fLaC"
        if magic[0] == 0x49 && magic[1] == 0x44 && magic[2] == 0x33 {
            try? handle.seek(toOffset: 0)
            guard let id3Header = try? handle.read(upToCount: 10), id3Header.count == 10 else { return nil }
            let versionMajor = id3Header[3]
            let flags = id3Header[5]
            let hasFooter = versionMajor >= 4 && (flags & 0x10) != 0
            let id3TagSize = (Int(id3Header[6] & 0x7F) << 21) |
                             (Int(id3Header[7] & 0x7F) << 14) |
                             (Int(id3Header[8] & 0x7F) << 7) |
                             Int(id3Header[9] & 0x7F)
            let readSize = min(id3TagSize, 16 * 1024 * 1024)
            if readSize > 0, let tagData = try? handle.read(upToCount: readSize), !tagData.isEmpty {
                parseID3v2Tag(data: tagData, versionMajor: versionMajor, flags: flags, meta: &meta, includeAllTags: includeAllTags)
            }
            let flacOffset = UInt64(10 + id3TagSize + (hasFooter ? 10 : 0))
            guard flacOffset + 4 <= UInt64(fileSize) else { return nil }
            try? handle.seek(toOffset: flacOffset)
            guard let nextMagic = try? handle.read(upToCount: 4), nextMagic.count == 4 else { return nil }
            magic = nextMagic
        }

        // Verify "fLaC" magic bytes
        guard magic[0] == 0x66 && magic[1] == 0x4C && magic[2] == 0x61 && magic[3] == 0x43 else { return nil }

        // Flag indicating if last block
        var isLastBlock = false
        while !isLastBlock {
            // Ensure preconditions are met before proceeding
            guard let blockHeader = try? handle.read(upToCount: 4), blockHeader.count == 4 else { break }
            isLastBlock = (blockHeader[0] & 0x80) != 0
            // Block type
            let blockType = Int(blockHeader[0] & 0x7F)
            // Block length
            let blockLength = (Int(blockHeader[1]) << 16) | (Int(blockHeader[2]) << 8) | Int(blockHeader[3])

            if blockLength == 0 {
                continue
            }

            let needsRead = (blockType == 0) || (blockType == 4) || (blockType == 6 && meta.artworkData == nil)
            if !needsRead || blockLength > 16 * 1024 * 1024 {
                if blockLength > 16 * 1024 * 1024 && blockType == 4 {
                    meta.needsAVAssetFallback = true
                }
                guard let curPos = try? handle.offset(), curPos + UInt64(blockLength) <= UInt64(fileSize) else { break }
                try? handle.seek(toOffset: curPos + UInt64(blockLength))
                continue
            }

            guard let blockData = try? handle.read(upToCount: blockLength), blockData.count == blockLength else { break }

            if blockType == 0 && blockLength >= 18 {
                // STREAMINFO
                let sr = (Int(blockData[10]) << 12) | (Int(blockData[11]) << 4) | (Int(blockData[12] >> 4) & 0x0F)
                let ch = Int((blockData[12] >> 1) & 0x07) + 1
                let totalSamples = (UInt64(blockData[13] & 0x0F) << 32) |
                                   (UInt64(blockData[14]) << 24) |
                                   (UInt64(blockData[15]) << 16) |
                                   (UInt64(blockData[16]) << 8) |
                                   UInt64(blockData[17])

                meta.sampleRate = Double(sr)
                meta.channelCount = ch
                if sr > 0 {
                    meta.duration = Double(totalSamples) / Double(sr)
                }
            } else if blockType == 4 {
                // VORBIS_COMMENT
                parseVorbisComment(data: blockData, meta: &meta, includeAllTags: includeAllTags)
            } else if blockType == 6 && meta.artworkData == nil && blockLength > 32 {
                // PICTURE
                meta.artworkData = parseFLACPictureBlock(data: blockData)
            }
        }

        if meta.duration > 0 && fileSize > 0 {
            meta.bitRate = Double(fileSize * 8) / meta.duration
        }

        if meta.artist == nil {
            meta.artist = meta.author ?? meta.performer
        }

        return meta
    }

    // MARK: - Ogg (Vorbis & Opus) Binary Decoder

    private static func readOgg(handle: FileHandle, fileSize: Int64, isOpus: Bool, includeAllTags: Bool) -> ParsedAudioMetadata? {
        try? handle.seek(toOffset: 0)
        guard var oggData = try? handle.read(upToCount: min(Int(fileSize), 256 * 1024)), oggData.count > 27 else {
            return nil
        }
        guard oggData[0] == 0x4F && oggData[1] == 0x67 && oggData[2] == 0x67 && oggData[3] == 0x53 else {
            return nil
        }

        var meta = ParsedAudioMetadata()
        meta.formatDescription = isOpus ? "Opus Audio" : "Ogg Vorbis"
        meta.sampleRate = isOpus ? 48000.0 : 44100.0
        meta.channelCount = 2

        var offset = 0
        var bitstreamSerial: UInt32 = 0
        var foundComments = false
        var sampleRateForDuration: Double = meta.sampleRate

        while offset + 27 <= oggData.count {
            guard oggData[offset] == 0x4F && oggData[offset+1] == 0x67 &&
                  oggData[offset+2] == 0x67 && oggData[offset+3] == 0x53 else {
                offset += 1
                continue
            }

            let segCount = Int(oggData[offset + 26])
            guard offset + 27 + segCount <= oggData.count else { break }

            let pageSerial = UInt32(oggData[offset + 14]) |
                             (UInt32(oggData[offset + 15]) << 8) |
                             (UInt32(oggData[offset + 16]) << 16) |
                             (UInt32(oggData[offset + 17]) << 24)

            var bodyLen = 0
            var hasShortSegment = false
            for i in 0..<segCount {
                let seg = Int(oggData[offset + 27 + i])
                bodyLen += seg
                if seg < 255 { hasShortSegment = true }
            }

            let bodyStart = offset + 27 + segCount
            guard bodyStart + bodyLen <= oggData.count else { break }

            let bodyData = oggData.subdata(in: bodyStart..<(bodyStart + bodyLen))

            if bitstreamSerial == 0 {
                bitstreamSerial = pageSerial
            }

            // Identification header
            if bodyData.count >= 8 {
                if !isOpus && bodyData.count >= 16 && bodyData[0] == 0x01 &&
                   bodyData[1] == 0x76 && bodyData[2] == 0x6F && bodyData[3] == 0x72 &&
                   bodyData[4] == 0x62 && bodyData[5] == 0x69 && bodyData[6] == 0x73 {
                    let ch = Int(bodyData[11])
                    let sr = UInt32(bodyData[12]) | (UInt32(bodyData[13]) << 8) |
                             (UInt32(bodyData[14]) << 16) | (UInt32(bodyData[15]) << 24)
                    if sr > 0 {
                        meta.sampleRate = Double(sr)
                        sampleRateForDuration = Double(sr)
                    }
                    if ch > 0 { meta.channelCount = ch }
                } else if isOpus && bodyData.count >= 19 &&
                          bodyData[0] == 0x4F && bodyData[1] == 0x70 && bodyData[2] == 0x75 && bodyData[3] == 0x73 &&
                          bodyData[4] == 0x48 && bodyData[5] == 0x65 && bodyData[6] == 0x61 && bodyData[7] == 0x64 {
                    let ch = Int(bodyData[9])
                    let inputRate = UInt32(bodyData[12]) | (UInt32(bodyData[13]) << 8) |
                                   (UInt32(bodyData[14]) << 16) | (UInt32(bodyData[15]) << 24)
                    meta.sampleRate = inputRate > 0 ? Double(inputRate) : 48000.0
                    meta.channelCount = ch > 0 ? ch : 2
                    sampleRateForDuration = 48000.0
                }
            }

            // Comment header (with multi-page continuation assembly for large comments/artwork)
            var nextPageOffset = bodyStart + bodyLen
            if !foundComments && bodyData.count >= 7 {
                let isVorbisComment = bodyData[0] == 0x03 && bodyData[1] == 0x76 && bodyData[2] == 0x6F &&
                                      bodyData[3] == 0x72 && bodyData[4] == 0x62 && bodyData[5] == 0x69 && bodyData[6] == 0x73
                let isOpusComment = bodyData.count >= 8 &&
                                    bodyData[0] == 0x4F && bodyData[1] == 0x70 && bodyData[2] == 0x75 && bodyData[3] == 0x73 &&
                                    bodyData[4] == 0x54 && bodyData[5] == 0x61 && bodyData[6] == 0x67 && bodyData[7] == 0x73

                if isVorbisComment || isOpusComment {
                    let headerSkip = isVorbisComment ? 7 : 8
                    var packetData = bodyData
                    var packetContinues = segCount > 0 && !hasShortSegment

                    while packetContinues {
                        if nextPageOffset + 27 > oggData.count, fileSize > Int64(oggData.count), oggData.count < 16 * 1024 * 1024 {
                            try? handle.seek(toOffset: 0)
                            if let expanded = try? handle.read(upToCount: min(Int(fileSize), 16 * 1024 * 1024)), expanded.count > oggData.count {
                                oggData = expanded
                            } else {
                                break
                            }
                        }
                        guard nextPageOffset + 27 <= oggData.count,
                              oggData[nextPageOffset] == 0x4F, oggData[nextPageOffset+1] == 0x67,
                              oggData[nextPageOffset+2] == 0x67, oggData[nextPageOffset+3] == 0x53 else {
                            break
                        }
                        let nextHeaderFlags = oggData[nextPageOffset + 5]
                        guard (nextHeaderFlags & 0x01) != 0 else { break }
                        let nextSerial = UInt32(oggData[nextPageOffset + 14]) |
                                         (UInt32(oggData[nextPageOffset + 15]) << 8) |
                                         (UInt32(oggData[nextPageOffset + 16]) << 16) |
                                         (UInt32(oggData[nextPageOffset + 17]) << 24)
                        guard nextSerial == pageSerial else { break }
                        let nextSegCount = Int(oggData[nextPageOffset + 26])
                        guard nextPageOffset + 27 + nextSegCount <= oggData.count else { break }

                        var nextBodyLen = 0
                        var nextShortSeg = false
                        for i in 0..<nextSegCount {
                            let seg = Int(oggData[nextPageOffset + 27 + i])
                            nextBodyLen += seg
                            if seg < 255 { nextShortSeg = true }
                        }
                        let nextBodyStart = nextPageOffset + 27 + nextSegCount
                        if nextBodyStart + nextBodyLen > oggData.count, fileSize > Int64(oggData.count), oggData.count < 16 * 1024 * 1024 {
                            try? handle.seek(toOffset: 0)
                            if let expanded = try? handle.read(upToCount: min(Int(fileSize), 16 * 1024 * 1024)), expanded.count > oggData.count {
                                oggData = expanded
                            } else {
                                break
                            }
                        }
                        guard nextBodyStart + nextBodyLen <= oggData.count else { break }
                        guard packetData.count + nextBodyLen <= 16 * 1024 * 1024 else { break }

                        packetData.append(oggData[nextBodyStart..<(nextBodyStart + nextBodyLen)])
                        nextPageOffset = nextBodyStart + nextBodyLen
                        packetContinues = nextSegCount > 0 && !nextShortSeg
                    }

                    if packetData.count > headerSkip {
                        let commentPayload = packetData.subdata(in: headerSkip..<packetData.count)
                        parseVorbisComment(data: commentPayload, meta: &meta, includeAllTags: includeAllTags)
                    }
                    foundComments = true
                }
            }

            offset = nextPageOffset
        }

        // Fast duration calculation from final Ogg page granule position
        let tailSize = min(Int(fileSize), 65536)
        let tailOffset = UInt64(fileSize - Int64(tailSize))
        try? handle.seek(toOffset: tailOffset)
        if let tailData = try? handle.read(upToCount: tailSize), tailData.count >= 27 {
            var search = tailData.count - 27
            while search >= 0 {
                if tailData[search] == 0x4F && tailData[search+1] == 0x67 &&
                   tailData[search+2] == 0x67 && tailData[search+3] == 0x53 {
                    let pageSerial = UInt32(tailData[search + 14]) |
                                     (UInt32(tailData[search + 15]) << 8) |
                                     (UInt32(tailData[search + 16]) << 16) |
                                     (UInt32(tailData[search + 17]) << 24)

                    if bitstreamSerial == 0 || pageSerial == bitstreamSerial {
                        let granule = UInt64(tailData[search + 6]) |
                                      (UInt64(tailData[search + 7]) << 8) |
                                      (UInt64(tailData[search + 8]) << 16) |
                                      (UInt64(tailData[search + 9]) << 24) |
                                      (UInt64(tailData[search + 10]) << 32) |
                                      (UInt64(tailData[search + 11]) << 40) |
                                      (UInt64(tailData[search + 12]) << 48) |
                                      (UInt64(tailData[search + 13]) << 56)

                        if granule != UInt64.max && granule > 0 && sampleRateForDuration > 0 {
                            meta.duration = Double(granule) / sampleRateForDuration
                            break
                        }
                    }
                }
                search -= 1
            }
        }

        if meta.duration > 0 && fileSize > 0 {
            meta.bitRate = Double(fileSize * 8) / meta.duration
        }

        if meta.artist == nil {
            meta.artist = meta.author ?? meta.performer
        }

        return meta
    }

    /// Parses a FLAC / Ogg PICTURE metadata block structure and extracts embedded image bytes.
    private static func parseFLACPictureBlock(data: Data) -> Data? {
        guard data.count > 32 else { return nil }
        var ptr = 4 // Skip picture type (BE 32-bit int)
        guard ptr + 4 <= data.count else { return nil }
        let mimeLen = (Int(data[ptr]) << 24) | (Int(data[ptr+1]) << 16) | (Int(data[ptr+2]) << 8) | Int(data[ptr+3])
        ptr += 4 + mimeLen
        guard ptr + 4 <= data.count else { return nil }
        let descLen = (Int(data[ptr]) << 24) | (Int(data[ptr+1]) << 16) | (Int(data[ptr+2]) << 8) | Int(data[ptr+3])
        ptr += 4 + descLen + 16 // Skip description + width(4) + height(4) + depth(4) + colors(4)
        guard ptr + 4 <= data.count else { return nil }
        let dataLen = (Int(data[ptr]) << 24) | (Int(data[ptr+1]) << 16) | (Int(data[ptr+2]) << 8) | Int(data[ptr+3])
        ptr += 4
        guard ptr + dataLen <= data.count else { return nil }
        let imgData = data.subdata(in: ptr..<(ptr + dataLen))
        return extractImageData(from: imgData) ?? imgData
    }

    // Parse vorbis comment
    private static func parseVorbisComment(data: Data, meta: inout ParsedAudioMetadata, includeAllTags: Bool) {
        // Ensure preconditions are met before proceeding
        guard data.count > 8 else { return }
        meta.hasEmbeddedMetadataContainer = true
        // Ptr
        var ptr = 0

        // Skip vendor string
        let vendorLen = Int(UInt32(data[ptr]) | (UInt32(data[ptr+1]) << 8) | (UInt32(data[ptr+2]) << 16) | (UInt32(data[ptr+3]) << 24))
        ptr += 4 + vendorLen
        // Ensure preconditions are met before proceeding
        guard ptr + 4 <= data.count else { return }

        // Comment count
        let commentCount = Int(UInt32(data[ptr]) | (UInt32(data[ptr+1]) << 8) | (UInt32(data[ptr+2]) << 16) | (UInt32(data[ptr+3]) << 24))
        ptr += 4

        for _ in 0..<min(commentCount, 500) {
            // Ensure preconditions are met before proceeding
            guard ptr + 4 <= data.count else { break }
            // Len
            let len = Int(UInt32(data[ptr]) | (UInt32(data[ptr+1]) << 8) | (UInt32(data[ptr+2]) << 16) | (UInt32(data[ptr+3]) << 24))
            ptr += 4
            guard ptr + len <= data.count else { break }
            if len == 0 { continue }

            if let entry = String(data: data.subdata(in: ptr..<(ptr + len)), encoding: .utf8) {
                let parts = entry.split(separator: "=", maxSplits: 1)
                if parts.count == 2 {
                    let key = parts[0].trimmingCharacters(in: .whitespaces).uppercased()
                    let normKey = normalizeCustomTagKey(key)
                    let val = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    let label = key.replacingOccurrences(of: "_", with: " ")

                    if !val.isEmpty {
                        switch key {
                        case "TITLE", "TRACKTITLE", "TRACK_TITLE":
                            if !meta.sawPrimaryTitle {
                                meta.title = val
                                meta.sawPrimaryTitle = true
                            }
                        case "NAME":
                            if !meta.sawPrimaryTitle && meta.title == nil { meta.title = val }
                        case "SUBTITLE", "VERSION":
                            if meta.subtitle == nil { meta.subtitle = val }
                            meta.recordAdditionalTag(rawKey: key, label: label, value: val, includeAllTags: includeAllTags)
                        case "GROUPING", "CONTENTGROUP", "WORK":
                            if meta.grouping == nil { meta.grouping = val }
                            meta.recordAdditionalTag(rawKey: key, label: label, value: val, includeAllTags: includeAllTags)
                        case "AUTHOR", "AUTHORS", "AUTHORNAME", "AUTHOR_NAME":
                            if meta.author == nil { meta.author = val }
                        case "COMPOSER", "WRITER":
                            if meta.composer == nil { meta.composer = val }
                        case "CONDUCTOR":
                            if meta.performer == nil { meta.performer = val }
                            meta.recordAdditionalTag(rawKey: key, label: label, value: val, includeAllTags: includeAllTags)
                        case "PERFORMER":
                            if meta.performer == nil { meta.performer = val }
                            meta.recordAdditionalTag(rawKey: key, label: label, value: val, includeAllTags: includeAllTags)
                        case "ARTIST", "ARTISTS":
                            if !meta.sawPrimaryArtist {
                                meta.artist = val
                                meta.sawPrimaryArtist = true
                            } else if let existing = meta.artist, !existing.localizedCaseInsensitiveContains(val) {
                                meta.artist = "\(existing), \(val)"
                            }
                        case "ARTISTNAME", "ARTIST_NAME":
                            if !meta.sawPrimaryArtist && meta.artist == nil {
                                meta.artist = val
                            }
                        case "ALBUM", "ALBUMTITLE", "ALBUM_TITLE", "ALBUMNAME", "ALBUM_NAME":
                            if !meta.sawPrimaryAlbum {
                                meta.album = val
                                meta.sawPrimaryAlbum = true
                            }
                        case "RECORD", "COLLECTION":
                            if !meta.sawPrimaryAlbum && meta.album == nil { meta.album = val }
                        case "ALBUMARTIST", "ALBUM ARTIST", "ALBUM_ARTIST", "ALBUMARTISTS", "ALBUM ARTISTS", "ALBUM_ARTISTS":
                            if !meta.sawPrimaryAlbumArtist {
                                meta.albumArtist = val
                                meta.sawPrimaryAlbumArtist = true
                            } else if let existing = meta.albumArtist, !existing.localizedCaseInsensitiveContains(val) {
                                meta.albumArtist = "\(existing), \(val)"
                            }
                        case "BAND", "ENSEMBLE":
                            if !meta.sawPrimaryAlbumArtist && meta.albumArtist == nil { meta.albumArtist = val }
                        case "GENRE", "STYLE":
                            if meta.genre == nil { meta.genre = val }
                        case "LYRICS", "UNSYNCEDLYRICS", "UNSYNCED LYRICS", "UNSYNCED_LYRICS", "SYNCEDLYRICS", "SYNCED_LYRICS", "LYRIC", "TEXT", "WORDS":
                            if meta.lyrics == nil { meta.lyrics = val }
                        case "COMMENT", "COMMENTS", "DESCRIPTION":
                            if meta.comment == nil { meta.comment = val }
                            meta.recordAdditionalTag(rawKey: key, label: label, value: val, includeAllTags: includeAllTags)
                        case "DATE", "YEAR", "RELEASEDATE", "RELEASE_DATE":
                            if let y = MetadataSanitizer.extract4DigitYear(from: val) {
                                meta.year = y
                            }
                        case "ORIGINALDATE", "ORIGINAL_DATE", "ORIGINALYEAR", "ORIGINAL_YEAR":
                            if meta.year == nil, let y = MetadataSanitizer.extract4DigitYear(from: val) {
                                meta.year = y
                            }
                            meta.recordAdditionalTag(rawKey: key, label: label, value: val, includeAllTags: includeAllTags)
                        case "TRACKNUMBER", "TRACK":
                            let numParts = val.split(separator: "/")
                            if let first = numParts.first, let num = Int(first.trimmingCharacters(in: .whitespaces)), num > 0 {
                                meta.trackNumber = num
                            }
                            if numParts.count > 1, let tot = Int(numParts[1].trimmingCharacters(in: .whitespaces)), tot > 0 {
                                meta.totalTracks = tot
                            }
                        case "TRACKTOTAL", "TOTALTRACKS":
                            if let tot = Int(val.trimmingCharacters(in: .whitespaces)), tot > 0 {
                                meta.totalTracks = tot
                            }
                        case "DISCNUMBER", "DISC":
                            let numParts = val.split(separator: "/")
                            if let first = numParts.first, let num = Int(first.trimmingCharacters(in: .whitespaces)), num > 0 {
                                meta.discNumber = num
                            }
                            if numParts.count > 1, let tot = Int(numParts[1].trimmingCharacters(in: .whitespaces)), tot > 0 {
                                meta.discTotal = tot
                            }
                        case "DISCTOTAL", "TOTALDISCS":
                            if let tot = Int(val.trimmingCharacters(in: .whitespaces)), tot > 0 {
                                meta.discTotal = tot
                            }
                        case "COVERART", "COVER_ART":
                            if meta.artworkData == nil, let artData = Data(base64Encoded: val, options: .ignoreUnknownCharacters) {
                                meta.artworkData = extractImageData(from: artData) ?? artData
                            }
                        case "METADATA_BLOCK_PICTURE":
                            if meta.artworkData == nil, let picBlock = Data(base64Encoded: val, options: .ignoreUnknownCharacters) {
                                meta.artworkData = parseFLACPictureBlock(data: picBlock)
                            }
                        default:
                            if captureReleaseTag(key: key, value: val, meta: &meta) {
                                meta.recordAdditionalTag(rawKey: key, label: label, value: val, includeAllTags: includeAllTags)
                                break
                            }
                            if !key.contains("REPLAYGAIN") && !key.contains("MUSICBRAINZ") && !key.contains("SORT") {
                                if (key.contains("LYRIC") || normKey == "TEXT" || (val.count > 60 && (val.contains("\n") || val.contains("\r") || val.contains("[0")))) && meta.lyrics == nil {
                                    meta.lyrics = val
                                } else if albumArtistTagAllowlist.contains(normKey) && !meta.sawPrimaryAlbumArtist && meta.albumArtist == nil {
                                    meta.albumArtist = val
                                } else if albumTagAllowlist.contains(normKey) && !meta.sawPrimaryAlbum && meta.album == nil {
                                    meta.album = val
                                } else if normKey == "AUTHOR" || normKey == "AUTHORS" {
                                    if meta.author == nil { meta.author = val }
                                } else if artistTagAllowlist.contains(normKey) && !meta.sawPrimaryArtist && meta.artist == nil {
                                    meta.artist = val
                                } else if titleTagAllowlist.contains(normKey) && !meta.sawPrimaryTitle && meta.title == nil {
                                    meta.title = val
                                } else if yearTagAllowlist.contains(normKey) && meta.year == nil {
                                    if let y = MetadataSanitizer.extract4DigitYear(from: val) { meta.year = y }
                                } else {
                                    meta.recordAdditionalTag(rawKey: key, label: label, value: val, includeAllTags: includeAllTags)
                                }
                            } else {
                                meta.recordAdditionalTag(rawKey: key, label: label, value: val, includeAllTags: includeAllTags)
                            }
                        }
                    }
                }
            }

            ptr += len
        }
    }

    private static func parseEmbeddedID3Chunk(_ id3Data: Data, meta: inout ParsedAudioMetadata, includeAllTags: Bool) {
        guard id3Data.count >= 10 else { return }
        if id3Data[0] == 0x49 && id3Data[1] == 0x44 && id3Data[2] == 0x33 {
            let versionMajor = id3Data[3]
            let flags = id3Data[5]
            let tagSize = (Int(id3Data[6] & 0x7F) << 21) |
                          (Int(id3Data[7] & 0x7F) << 14) |
                          (Int(id3Data[8] & 0x7F) << 7) |
                          Int(id3Data[9] & 0x7F)
            let bodyEnd = min(id3Data.count, 10 + tagSize)
            if bodyEnd > 10 {
                parseID3v2Tag(data: id3Data.subdata(in: 10..<bodyEnd), versionMajor: versionMajor, flags: flags, meta: &meta, includeAllTags: includeAllTags)
            }
        } else {
            parseID3v2Tag(data: id3Data, versionMajor: 3, flags: 0, meta: &meta, includeAllTags: includeAllTags)
        }
    }

    // MARK: - WAV / RIFF Binary Decoder

    // Read wav
    private static func readWAV(handle: FileHandle, fileSize: Int64, includeAllTags: Bool) -> ParsedAudioMetadata? {
        // Ensure preconditions are met before proceeding
        guard let header = try? handle.read(upToCount: 12), header.count == 12 else { return nil }
        let isRIFF = header[0] == 0x52 && header[1] == 0x49 && header[2] == 0x46 && header[3] == 0x46
        let isRF64 = header[0] == 0x52 && header[1] == 0x46 && header[2] == 0x36 && header[3] == 0x34
        guard (isRIFF || isRF64),
              header[8] == 0x57 && header[9] == 0x41 && header[10] == 0x56 && header[11] == 0x45 // WAVE
        else { return nil }

        // Meta
        var meta = ParsedAudioMetadata()
        meta.formatDescription = "Linear PCM (WAV)"

        // Offset
        var offset: UInt64 = 12
        var byteRate: UInt32 = 0
        var dataSize: UInt64 = 0
        var rf64DataSize: UInt64 = 0

        while offset + 8 <= UInt64(fileSize) {
            try? handle.seek(toOffset: offset)
            guard let chunkHeader = try? handle.read(upToCount: 8), chunkHeader.count == 8 else { break }
            let chunkID = String(decoding: chunkHeader[0..<4], as: UTF8.self)
            let rawChunkSize = UInt32(chunkHeader[4]) | (UInt32(chunkHeader[5]) << 8) | (UInt32(chunkHeader[6]) << 16) | (UInt32(chunkHeader[7]) << 24)
            var effectiveChunkSize = UInt64(rawChunkSize)

            if chunkID == "ds64" && rawChunkSize >= 28 {
                if let ds64Data = try? handle.read(upToCount: 24), ds64Data.count == 24 {
                    rf64DataSize = UInt64(ds64Data[8]) | (UInt64(ds64Data[9]) << 8) | (UInt64(ds64Data[10]) << 16) | (UInt64(ds64Data[11]) << 24) |
                                   (UInt64(ds64Data[12]) << 32) | (UInt64(ds64Data[13]) << 40) | (UInt64(ds64Data[14]) << 48) | (UInt64(ds64Data[15]) << 56)
                }
            } else if chunkID == "fmt " && rawChunkSize >= 16 {
                if let fmtData = try? handle.read(upToCount: 16), fmtData.count == 16 {
                    let channels = Int(UInt16(fmtData[2]) | (UInt16(fmtData[3]) << 8))
                    let sr = UInt32(fmtData[4]) | (UInt32(fmtData[5]) << 8) | (UInt32(fmtData[6]) << 16) | (UInt32(fmtData[7]) << 24)
                    byteRate = UInt32(fmtData[8]) | (UInt32(fmtData[9]) << 8) | (UInt32(fmtData[10]) << 16) | (UInt32(fmtData[11]) << 24)
                    meta.sampleRate = Double(sr)
                    meta.channelCount = channels
                }
            } else if chunkID == "data" {
                if rawChunkSize == 0xFFFF_FFFF && rf64DataSize > 0 {
                    effectiveChunkSize = rf64DataSize
                    dataSize = rf64DataSize
                } else {
                    dataSize = UInt64(rawChunkSize)
                }
            } else if (chunkID == "id3 " || chunkID == "ID3 ") && rawChunkSize > 0 {
                if rawChunkSize > 16 * 1024 * 1024 {
                    meta.needsAVAssetFallback = true
                }
                if let id3Data = try? handle.read(upToCount: min(Int(rawChunkSize), 16 * 1024 * 1024)), id3Data.count >= 10 {
                    parseEmbeddedID3Chunk(id3Data, meta: &meta, includeAllTags: includeAllTags)
                }
            } else if chunkID == "LIST" && rawChunkSize >= 4 {
                if let listData = try? handle.read(upToCount: min(Int(rawChunkSize), 1024 * 1024)), listData.count >= 4 {
                    let listType = String(decoding: listData[0..<4], as: UTF8.self)
                    if listType == "INFO" {
                        parseWAVInfoChunk(data: listData.subdata(in: 4..<listData.count), meta: &meta, includeAllTags: includeAllTags)
                    }
                }
            }

            offset += 8 + effectiveChunkSize
            if effectiveChunkSize % 2 != 0 { offset += 1 }
        }

        if byteRate > 0 && dataSize > 0 {
            meta.duration = Double(dataSize) / Double(byteRate)
            meta.bitRate = Double(byteRate * 8)
        }

        if meta.artist == nil {
            meta.artist = meta.author ?? meta.performer
        }

        return meta
    }

    // Parse wav info chunk
    private static func parseWAVInfoChunk(data: Data, meta: inout ParsedAudioMetadata, includeAllTags: Bool) {
        meta.hasEmbeddedMetadataContainer = true
        var offset = 0
        while offset + 8 <= data.count {
            let chunkID = String(decoding: data[offset..<offset+4], as: UTF8.self)
            let chunkSize = Int(UInt32(data[offset+4]) | (UInt32(data[offset+5]) << 8) | (UInt32(data[offset+6]) << 16) | (UInt32(data[offset+7]) << 24))
            offset += 8
            guard chunkSize > 0, offset + chunkSize <= data.count else { break }
            let payload = data.subdata(in: offset..<(offset + chunkSize))
            offset += chunkSize
            if chunkSize % 2 != 0 { offset += 1 }

            if let str = (String(data: payload, encoding: .utf8) ?? String(data: payload, encoding: .isoLatin1))?.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0"))), !str.isEmpty {
                switch chunkID {
                case "INAM", "TITL":
                    if !meta.sawPrimaryTitle && meta.title == nil { meta.title = str }
                case "AUTH", "IAUT":
                    if meta.author == nil { meta.author = str }
                case "IART":
                    if !meta.sawPrimaryArtist && meta.artist == nil { meta.artist = str }
                case "IAAR", "AART", "TPE2":
                    if !meta.sawPrimaryAlbumArtist && meta.albumArtist == nil { meta.albumArtist = str }
                case "ICMS", "ICOM":
                    if meta.composer == nil { meta.composer = str }
                case "IPRD", "IALB", "ALBM":
                    if !meta.sawPrimaryAlbum && meta.album == nil { meta.album = str }
                case "IGNR", "GENR":
                    if meta.genre == nil { meta.genre = str }
                case "ICRD", "YEAR", "DATE":
                    if meta.year == nil, let y = MetadataSanitizer.extract4DigitYear(from: str) {
                        meta.year = y
                    }
                case "IPRT", "ITRK", "TRCK":
                    let parts = str.split(separator: "/")
                    if meta.trackNumber == nil, let first = parts.first, let num = Int(first.trimmingCharacters(in: .whitespaces)), num > 0 { meta.trackNumber = num }
                    if meta.totalTracks == nil, parts.count > 1, let tot = Int(parts[1].trimmingCharacters(in: .whitespaces)), tot > 0 { meta.totalTracks = tot }
                case "IDSC", "DISC":
                    let parts = str.split(separator: "/")
                    if meta.discNumber == nil, let first = parts.first, let num = Int(first.trimmingCharacters(in: .whitespaces)), num > 0 { meta.discNumber = num }
                    if meta.discTotal == nil, parts.count > 1, let tot = Int(parts[1].trimmingCharacters(in: .whitespaces)), tot > 0 { meta.discTotal = tot }
                case "ICMT":
                    if meta.comment == nil { meta.comment = str }
                    meta.recordAdditionalTag(rawKey: chunkID, label: "COMMENT", value: str, includeAllTags: includeAllTags)
                case "ICOP":
                    meta.recordAdditionalTag(rawKey: chunkID, label: "COPYRIGHT", value: str, includeAllTags: includeAllTags)
                case "ISFT":
                    meta.recordAdditionalTag(rawKey: chunkID, label: "ENCODER", value: str, includeAllTags: includeAllTags)
                default:
                    meta.recordAdditionalTag(rawKey: chunkID, label: chunkID.uppercased(), value: str, includeAllTags: includeAllTags)
                }
            }
        }
    }

    // MARK: - AIFF / AIFC Binary Decoder

    // Read aiff
    private static func readAIFF(handle: FileHandle, fileSize: Int64, includeAllTags: Bool) -> ParsedAudioMetadata? {
        // Ensure preconditions are met before proceeding
        guard let header = try? handle.read(upToCount: 12), header.count == 12 else { return nil }
        // Ensure preconditions are met before proceeding
        guard header[0] == 0x46 && header[1] == 0x4F && header[2] == 0x52 && header[3] == 0x4D && // FORM
              header[8] == 0x41 && header[9] == 0x49 && header[10] == 0x46 && (header[11] == 0x46 || header[11] == 0x43) // AIFF or AIFC
        else { return nil }

        // Meta
        var meta = ParsedAudioMetadata()
        meta.formatDescription = header[11] == 0x43 ? "Audio Interchange File Format (AIFC)" : "Audio Interchange File Format (AIFF)"

        // Offset
        var offset: UInt64 = 12

        while offset + 8 <= UInt64(fileSize) {
            try? handle.seek(toOffset: offset)
            guard let chunkHeader = try? handle.read(upToCount: 8), chunkHeader.count == 8 else { break }
            let chunkID = String(decoding: chunkHeader[0..<4], as: UTF8.self)
            let chunkSize = UInt64((UInt32(chunkHeader[4]) << 24) | (UInt32(chunkHeader[5]) << 16) | (UInt32(chunkHeader[6]) << 8) | UInt32(chunkHeader[7]))
            guard offset + 8 + chunkSize <= UInt64(fileSize) else { break }

            if chunkID == "COMM" && chunkSize >= 18 {
                if let commData = try? handle.read(upToCount: 18), commData.count == 18 {
                    let channels = Int((UInt16(commData[0]) << 8) | UInt16(commData[1]))
                    let numSampleFrames = (UInt32(commData[2]) << 24) | (UInt32(commData[3]) << 16) | (UInt32(commData[4]) << 8) | UInt32(commData[5])
                    let sampleSize = Int((UInt16(commData[6]) << 8) | UInt16(commData[7]))

                    let exponent = Int(((UInt16(commData[8]) & 0x7F) << 8) | UInt16(commData[9])) - 16383
                    let mantissa = (UInt64(commData[10]) << 56) | (UInt64(commData[11]) << 48) | (UInt64(commData[12]) << 40) | (UInt64(commData[13]) << 32) | (UInt64(commData[14]) << 24) | (UInt64(commData[15]) << 16) | (UInt64(commData[16]) << 8) | UInt64(commData[17])
                    var sr: Double = 44100.0
                    if exponent >= 0 && exponent <= 30 {
                        sr = Double(mantissa >> (63 - exponent))
                    }
                    if sr <= 0 { sr = 44100.0 }

                    meta.sampleRate = sr
                    meta.channelCount = max(1, channels)
                    if sr > 0 {
                        meta.duration = Double(numSampleFrames) / sr
                    }
                    if meta.duration > 0 && sampleSize > 0 && channels > 0 {
                        meta.bitRate = sr * Double(sampleSize * channels)
                    }
                }
            } else if (chunkID == "ID3 " || chunkID == "id3 ") && chunkSize > 0 {
                if chunkSize > 16 * 1024 * 1024 {
                    meta.needsAVAssetFallback = true
                }
                if let id3Data = try? handle.read(upToCount: Int(min(chunkSize, 16 * 1024 * 1024))), id3Data.count >= 10 {
                    parseEmbeddedID3Chunk(id3Data, meta: &meta, includeAllTags: includeAllTags)
                }
            } else if (chunkID == "NAME" || chunkID == "AUTH" || chunkID == "(c) " || chunkID == "ANNO") && chunkSize > 0 {
                if let strData = try? handle.read(upToCount: Int(min(chunkSize, 4096))),
                   let text = (String(data: strData, encoding: .utf8) ?? String(data: strData, encoding: .isoLatin1))?.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0"))), !text.isEmpty {
                    switch chunkID {
                    case "NAME":
                        if meta.title == nil { meta.title = text }
                    case "AUTH":
                        if meta.author == nil { meta.author = text }
                    case "(c) ":
                        meta.recordAdditionalTag(rawKey: chunkID, label: "COPYRIGHT", value: text, includeAllTags: includeAllTags)
                    case "ANNO":
                        if meta.comment == nil { meta.comment = text }
                        meta.recordAdditionalTag(rawKey: chunkID, label: "COMMENT", value: text, includeAllTags: includeAllTags)
                    default:
                        break
                    }
                }
            }

            offset += 8 + chunkSize
            if chunkSize % 2 != 0 { offset += 1 }
        }

        if meta.artist == nil {
            meta.artist = meta.author ?? meta.performer
        }

        return meta
    }
}
