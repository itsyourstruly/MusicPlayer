import SwiftUI

// MARK: - AppTheme

/// Available overall application themes customizing backgrounds, surfaces, text, and accents.
public enum AppTheme: String, CaseIterable, Identifiable, Codable, Sendable {
    // Dark option
    case dark
    // Gray option
    case gray
    // Blue option
    case blue
    // Green option
    case green
    // Orange option
    case orange
    // Red option
    case red
    // Purple option
    case purple
    // Teal option
    case teal

    // Unique track identifier
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .dark: return "DARK"
        case .gray: return "GRAY"
        case .blue: return "BLUE"
        case .green: return "GREEN"
        case .orange: return "ORANGE"
        case .red: return "RED"
        case .purple: return "PURPLE"
        case .teal: return "TEAL"
        }
    }

    // Accent drives interactive controls, progress bars, and highlighted text.
    public var accentColor: Color {
        switch self {
        case .dark: return Color(red: 0.95, green: 0.95, blue: 0.96)
        case .gray: return Color(red: 0.50, green: 0.65, blue: 0.85)
        case .blue: return Color(red: 0.25, green: 0.60, blue: 1.00)
        case .green: return Color(red: 0.25, green: 0.85, blue: 0.55)
        case .orange: return Color(red: 0.98, green: 0.60, blue: 0.20)
        case .red: return Color(red: 0.95, green: 0.30, blue: 0.45)
        case .purple: return Color(red: 0.75, green: 0.45, blue: 0.98)
        case .teal: return Color(red: 0.20, green: 0.82, blue: 0.80)
        }
    }

    // Deepest layer — used for full-screen backgrounds and modal backdrops.
    public var backgroundColor: Color {
        switch self {
        case .dark: return Color(red: 0.04, green: 0.04, blue: 0.05)
        case .gray: return Color(red: 0.08, green: 0.09, blue: 0.11)
        case .blue: return Color(red: 0.05, green: 0.07, blue: 0.14)
        case .green: return Color(red: 0.04, green: 0.09, blue: 0.06)
        case .orange: return Color(red: 0.09, green: 0.06, blue: 0.04)
        case .red: return Color(red: 0.10, green: 0.04, blue: 0.06)
        case .purple: return Color(red: 0.08, green: 0.04, blue: 0.12)
        case .teal: return Color(red: 0.04, green: 0.08, blue: 0.09)
        }
    }

    // Card/sheet surfaces sit one step above the background.
    public var secondaryBackgroundColor: Color {
        switch self {
        case .dark: return Color(red: 0.12, green: 0.12, blue: 0.14)
        case .gray: return Color(red: 0.14, green: 0.16, blue: 0.19)
        case .blue: return Color(red: 0.09, green: 0.13, blue: 0.24)
        case .green: return Color(red: 0.08, green: 0.16, blue: 0.11)
        case .orange: return Color(red: 0.16, green: 0.11, blue: 0.07)
        case .red: return Color(red: 0.18, green: 0.08, blue: 0.11)
        case .purple: return Color(red: 0.15, green: 0.08, blue: 0.22)
        case .teal: return Color(red: 0.08, green: 0.15, blue: 0.17)
        }
    }

    // Third elevation — inset controls, selected rows, pressed states.
    public var tertiaryBackgroundColor: Color {
        switch self {
        case .dark: return Color(red: 0.18, green: 0.18, blue: 0.20)
        case .gray: return Color(red: 0.20, green: 0.22, blue: 0.26)
        case .blue: return Color(red: 0.14, green: 0.20, blue: 0.34)
        case .green: return Color(red: 0.12, green: 0.24, blue: 0.17)
        case .orange: return Color(red: 0.24, green: 0.17, blue: 0.11)
        case .red: return Color(red: 0.26, green: 0.12, blue: 0.16)
        case .purple: return Color(red: 0.22, green: 0.12, blue: 0.32)
        case .teal: return Color(red: 0.12, green: 0.22, blue: 0.25)
        }
    }

    public var primaryTextColor: Color {
        switch self {
        case .dark: return Color(red: 0.98, green: 0.98, blue: 0.99)
        case .gray: return Color(red: 0.96, green: 0.97, blue: 0.99)
        case .blue: return Color(red: 0.94, green: 0.97, blue: 1.00)
        case .green: return Color(red: 0.94, green: 0.99, blue: 0.96)
        case .orange: return Color(red: 1.00, green: 0.97, blue: 0.94)
        case .red: return Color(red: 1.00, green: 0.95, blue: 0.96)
        case .purple: return Color(red: 0.98, green: 0.95, blue: 1.00)
        case .teal: return Color(red: 0.94, green: 0.99, blue: 1.00)
        }
    }

    // Used for subtitles, metadata labels, and secondary UI copy.
    public var secondaryTextColor: Color {
        switch self {
        case .dark: return Color(red: 0.65, green: 0.65, blue: 0.68)
        case .gray: return Color(red: 0.62, green: 0.68, blue: 0.76)
        case .blue: return Color(red: 0.58, green: 0.68, blue: 0.82)
        case .green: return Color(red: 0.58, green: 0.78, blue: 0.68)
        case .orange: return Color(red: 0.80, green: 0.68, blue: 0.58)
        case .red: return Color(red: 0.82, green: 0.62, blue: 0.68)
        case .purple: return Color(red: 0.75, green: 0.64, blue: 0.85)
        case .teal: return Color(red: 0.58, green: 0.76, blue: 0.80)
        }
    }

    // Thin horizontal rules and list dividers.
    public var separatorColor: Color {
        switch self {
        case .dark: return Color(red: 0.22, green: 0.22, blue: 0.25)
        case .gray: return Color(red: 0.24, green: 0.28, blue: 0.34)
        case .blue: return Color(red: 0.18, green: 0.25, blue: 0.40)
        case .green: return Color(red: 0.16, green: 0.30, blue: 0.22)
        case .orange: return Color(red: 0.32, green: 0.22, blue: 0.15)
        case .red: return Color(red: 0.35, green: 0.16, blue: 0.22)
        case .purple: return Color(red: 0.30, green: 0.18, blue: 0.42)
        case .teal: return Color(red: 0.16, green: 0.28, blue: 0.32)
        }
    }

    // Slightly lighter than `backgroundColor` — used when the player background style is set to `solid`.
    public var solidPlayerBackground: Color {
        switch self {
        case .dark: return Color(red: 0.08, green: 0.08, blue: 0.10)
        case .gray: return Color(red: 0.10, green: 0.12, blue: 0.15)
        case .blue: return Color(red: 0.07, green: 0.10, blue: 0.18)
        case .green: return Color(red: 0.06, green: 0.12, blue: 0.09)
        case .orange: return Color(red: 0.12, green: 0.08, blue: 0.05)
        case .red: return Color(red: 0.13, green: 0.06, blue: 0.08)
        case .purple: return Color(red: 0.11, green: 0.06, blue: 0.16)
        case .teal: return Color(red: 0.06, green: 0.11, blue: 0.13)
        }
    }

    /// Backwards compatibility accessor for color
    public var color: Color {
        accentColor
    }
}

/// Backwards compatibility alias for AccentTheme
public typealias AccentTheme = AppTheme

// MARK: - PlayerBackgroundStyle

/// Available background styling modes for the audio player cards.
public enum PlayerBackgroundStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    // Album color option
    case albumColor
    // Album blur option
    case albumBlur
    // Solid option
    case solid

    // Unique track identifier
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .albumColor: return "ALBUM COLOR"
        case .albumBlur: return "ALBUM BLUR"
        case .solid: return "SOLID"
        }
    }

    public var descriptionText: String {
        switch self {
        case .albumColor: return "Extracts dynamic dominant color tone from artwork."
        case .albumBlur: return "Renders a blurred version of the album cover artwork."
        case .solid: return "Uses the active theme's solid background color."
        }
    }
}

// MARK: - LibraryScanMethod

/// Available library scanning and organization modes.
public enum LibraryScanMethod: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Method 1 (Default): Standard ID3 tag organization (Artist > Album > Track)
    case id3Tags = "ID3_TAGS"
    /// Method 2: Filesystem-based organization (Parent Folder (Artist) > Subfolder (Album) > Files (Tracks))
    case folderHierarchy = "FOLDER_HIERARCHY"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .id3Tags: return "STANDARD ID3 TAGS"
        case .folderHierarchy: return "FOLDER HIERARCHY"
        }
    }

    public var descriptionText: String {
        switch self {
        case .id3Tags: return "ORGANIZES USING EMBEDDED AUDIO TAGS. IDEAL FOR WELL-TAGGED FILES."
        case .folderHierarchy: return "ORGANIZES USING FOLDER & FILE NAMES (ARTIST/ALBUM/TRACK). BEST FOR ICLOUD AND UNTAGGED LIBRARIES."
        }
    }

    public static var metadata: LibraryScanMethod { .id3Tags }
    public static var folder: LibraryScanMethod { .folderHierarchy }
}

// MARK: - FolderHierarchyLayout

/// How FOLDER mode interprets a local source's folder nesting (relative to the linked root).
public enum FolderHierarchyLayout: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Decides per path: 2+ folder levels => ARTIST/ALBUM, 1 level => ALBUM (with "Artist - Album" split).
    case auto = "AUTO"
    /// Artist folder > Album folder > tracks.
    case artistAlbumTrack = "ARTIST_ALBUM_TRACK"
    /// Album folder > tracks (artist only from an "Artist - Album" folder name).
    case albumTrack = "ALBUM_TRACK"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "AUTO"
        case .artistAlbumTrack: return "ARTIST/ALBUM/TRACK"
        case .albumTrack: return "ALBUM/TRACK"
        }
    }
}

// MARK: - LinkedFolder

/// Represents an external music directory linked by the user.
public struct LinkedFolder: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var path: String?
    public var bookmarkData: Data?
    public var isExcludedFromTagEnrichment: Bool
    public var dateAdded: Date

    public nonisolated init(
        id: UUID = UUID(),
        name: String,
        path: String? = nil,
        bookmarkData: Data? = nil,
        isExcludedFromTagEnrichment: Bool = false,
        dateAdded: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.path = path
        self.bookmarkData = bookmarkData
        self.isExcludedFromTagEnrichment = isExcludedFromTagEnrichment
        self.dateAdded = dateAdded
    }
}

// MARK: - Home page sections (iOS)

/// Ordered, toggleable blocks on the Home page.
public enum HomeSectionID: String, CaseIterable, Identifiable, Codable, Sendable {
    case shuffleSearch
    case pins
    case latestPlays
    case artists
    case albums
    case playlists
    case tracks

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .shuffleSearch: return "SHUFFLE TARGET/SEARCH LIBRARY"
        case .pins: return "PINS"
        case .latestPlays: return "LATEST PLAYS"
        case .artists: return "ARTISTS"
        case .albums: return "ALBUMS"
        case .playlists: return "PLAYLISTS"
        case .tracks: return "TRACKS"
        }
    }

    public static let defaultOrder: [HomeSectionID] = [
        .shuffleSearch, .pins, .latestPlays, .artists, .albums, .playlists, .tracks
    ]

    /// Sections that ship enabled. Artists/Albums/Playlists/Tracks start off.
    public static let defaultEnabled: Set<HomeSectionID> = [.shuffleSearch, .pins, .latestPlays]
}

public struct HomeSectionPreference: Codable, Sendable, Identifiable, Equatable {
    public var id: HomeSectionID
    public var isEnabled: Bool

    public init(id: HomeSectionID, isEnabled: Bool) {
        self.id = id
        self.isEnabled = isEnabled
    }

    public static func defaults() -> [HomeSectionPreference] {
        HomeSectionID.defaultOrder.map {
            HomeSectionPreference(id: $0, isEnabled: HomeSectionID.defaultEnabled.contains($0))
        }
    }

    /// Keeps saved order/toggles, appends any newly introduced section ids with their default enabled state.
    public static func normalized(_ stored: [HomeSectionPreference]?) -> [HomeSectionPreference] {
        let fallback = defaults()
        guard let stored, !stored.isEmpty else { return fallback }
        var seen = Set<HomeSectionID>()
        var result: [HomeSectionPreference] = []
        for item in stored where seen.insert(item.id).inserted {
            result.append(item)
        }
        for item in fallback where !seen.contains(item.id) {
            result.append(item)
        }
        return result
    }
}

// MARK: - Album merges

/// Single release info within a merged album group, preserving its artwork and release year.
public struct MergedAlbumRelease: Codable, Sendable, Equatable, Identifiable {
    public var albumID: String
    public var artworkKey: String?
    public var year: Int?

    public var id: String { albumID }

    public init(albumID: String, artworkKey: String?, year: Int?) {
        self.albumID = albumID
        self.artworkKey = artworkKey
        self.year = year
    }
}

/// One user merge: `primaryID` keeps identity; `memberIDs` lists every album id in the group (including primary).
public struct AlbumMergeGroup: Codable, Sendable, Equatable, Identifiable {
    public var primaryID: String
    public var memberIDs: [String]
    public var preferredArtworkKey: String?
    public var availableArtworkKeys: [String]
    public var preferredYear: Int?
    public var memberReleases: [MergedAlbumRelease]

    public var id: String { primaryID }

    public init(
        primaryID: String,
        memberIDs: [String],
        preferredArtworkKey: String? = nil,
        availableArtworkKeys: [String] = [],
        preferredYear: Int? = nil,
        memberReleases: [MergedAlbumRelease] = []
    ) {
        self.primaryID = primaryID
        let unique = Array(Set(memberIDs + [primaryID]))
        self.memberIDs = unique.sorted()
        self.preferredArtworkKey = preferredArtworkKey
        self.availableArtworkKeys = availableArtworkKeys
        self.preferredYear = preferredYear
        self.memberReleases = memberReleases
    }

    private enum CodingKeys: String, CodingKey {
        case primaryID, memberIDs, preferredArtworkKey, availableArtworkKeys, preferredYear, memberReleases
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.primaryID = try container.decode(String.self, forKey: .primaryID)
        self.memberIDs = try container.decode([String].self, forKey: .memberIDs)
        self.preferredArtworkKey = try container.decodeIfPresent(String.self, forKey: .preferredArtworkKey)
        self.availableArtworkKeys = try container.decodeIfPresent([String].self, forKey: .availableArtworkKeys) ?? []
        self.preferredYear = try container.decodeIfPresent(Int.self, forKey: .preferredYear)
        self.memberReleases = try container.decodeIfPresent([MergedAlbumRelease].self, forKey: .memberReleases) ?? []
    }

    public static func suggestionKey(albumIDs: [String]) -> String {
        Array(Set(albumIDs)).sorted().joined(separator: "\u{1E}")
    }
}

/// How album merge suggestions behave when opening an album page.
public enum AlbumMergeMode: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case manually = "MANUALLY"
    case automatically = "AUTOMATICALLY"

    public var id: String { rawValue }
}

// MARK: - AppSettings

/// User preferences and persistent application configuration.
public struct AppSettings: Codable, Sendable {
    public typealias LibraryScanMethod = MusicPlayer.LibraryScanMethod
    public var appTheme: AppTheme
    public var defaultLibraryCategory: LibraryCategory
    public var playerBackgroundStyle: PlayerBackgroundStyle
    /// Album detail page backdrop (iOS). Independent of the fullscreen player setting; default SOLID.
    public var albumPageBackgroundStyle: PlayerBackgroundStyle
    /// Home page section order + on/off (iOS). Artists/Albums/Playlists/Tracks default off.
    public var homeSections: [HomeSectionPreference]
    /// Library / Home shared sort (persisted across launches).
    public var artistSortOption: ArtistSortOption
    public var isArtistSortReversed: Bool
    public var albumSortOption: AlbumSortOption
    public var isAlbumSortReversed: Bool
    public var playlistSortOption: PlaylistSortOption
    public var isPlaylistSortReversed: Bool
    public var trackSortOption: TrackSortOption
    public var isTrackSortReversed: Bool
    public var libraryScanMethod: LibraryScanMethod
    /// Folder nesting layout used by FOLDER mode for local sources.
    public var folderHierarchyLayout: FolderHierarchyLayout
    public var autoPlayNext: Bool
    public var rememberPlaybackPosition: Bool
    // Minimum track length (in minutes) required to save and remember playback position
    public var rememberPlaybackPositionMinMinutes: Double
    public var showAudioSpecsInPlayer: Bool
    // When enabled, replaces the waveform scrubber with a full-length rectangular progress bar and square playhead
    public var useProgressBar: Bool
    // Enables smooth audio crossfade between consecutive tracks
    public var isCrossfadeEnabled: Bool
    // Length of the crossfade transition in seconds
    public var crossfadeDuration: Double
    public var lastScanDate: Date?
    public var linkedFolderName: String?
    public var linkedFolders: [LinkedFolder]
    public var totalScannedFiles: Int

    public var autoHideDuplicates: Bool
    public var autoEnrichMissingArtwork: Bool
    public var writeMetadataToAudioFiles: Bool
    // Whether selecting a song maintains the active queue context
    public var playTrackInCurrentQueue: Bool
    // Play tap action immediately inserts song next in queue
    public var tapToPlayNext: Bool
    public var customShuffleTarget: ShuffleTarget
    public var joinedArtists: [String]
    // Enables micro-fade when skipping tracks to prevent audio pops
    public var smoothSkippingEnabled: Bool
    // Persistent user preference for lyrics mode display
    public var isLyricsViewPreferred: Bool
    public var removedTrackPaths: Set<String>
    // System-wide tactile haptic feedback toggle (off by default)
    public var isHapticsEnabled: Bool
    // Offline: show only on-device tracks and send nothing to connected servers (off by default)
    public var isOfflineModeEnabled: Bool
    // Set of album IDs manually designated as collaborative albums
    public var manualCollaborativeAlbumIDs: Set<String>
    // Preserved default album artists for tracks before being made collaborative, keyed by track UUID string
    public var originalAlbumArtistsByTrackID: [String: String]
    // Set of folder UUIDs disabled for display in Library tabs
    public var disabledFolderIDs: Set<UUID>
    // When enabled, fullscreen album artwork has rounded corners; when disabled, artwork is a non-rounded square
    public var isArtworkRounded: Bool
    // When enabled, the fullscreen player shows symbol icons instead of text labels for its controls
    public var usePlayerIcons: Bool
    // Track ID hashing scheme version (1 = legacy full path hash, 2 = stable relative path v2)
    public var trackIDSchemeVersion: Int
    // Configured remote Jellyfin server instances
    public var serverSources: [ServerSourceLink]
    // Silently pre-fetches upcoming cloud tracks over Wi-Fi
    public var downloadNextSongOnWiFi: Bool
    // Automatically downloads Jellyfin tracks in background when playback begins
    public var autoDownloadOnPlay: Bool
    // Allows Jellyfin track downloads over cellular network
    public var downloadOnCellular: Bool
    // DOWNLOAD OVER CELLULAR (Settings > Sources): server downloads may use cellular. Default off.
    // Separate from the legacy `downloadOnCellular` key, which older installs persisted as true.
    public var downloadOverCellular: Bool
    // CACHE IN ADVANCE (Settings > Playback): session-caches the next N streamed server tracks. Default off, N = 3.
    public var cacheInAdvanceEnabled: Bool
    public var cacheInAdvanceCount: Int
    // Persistently hidden/removed Jellyfin item IDs excluded from library sync
    public var removedJellyfinItemIDs: Set<String>
    /// User-confirmed album merges: primary id absorbs the other member ids across rebuilds/sync.
    public var albumMergeGroups: [AlbumMergeGroup]
    /// Suggestion keys the user dismissed (sorted album ids joined) — do not show MERGE ALBUM? again for that group.
    public var dismissedAlbumMergeKeys: Set<String>
    /// Sources: MERGE ALBUMS picker — manual prompt vs auto-merge on album open.
    public var albumMergeMode: AlbumMergeMode
    /// Sources: HIDE DUPLICATES for server albums (local uses Find Track Tags / autoHideDuplicates).
    public var hideServerAlbumDuplicates: Bool
    /// Album ids exempt from HIDE DUPLICATES after RETURN from an automatic HIDDEN row (legacy).
    public var hideServerDuplicateExemptAlbumIDs: Set<String>
    /// Track ids exempt from HIDE DUPLICATES after RETURN from an automatic HIDDEN row.
    public var hideServerDuplicateExemptTrackIDs: Set<UUID>

    /// Feature A: Capitalization toggle (default ON = ALL CAPS, OFF = Title Case UI labels)
    public var isCapitalizationEnabled: Bool
    /// Feature B: Local custom artist separator literals (e.g. "//")
    public var customArtistSeparators: [String]
    /// Feature C: Independent Library column count preferences (nil = adaptive 155pt, 2...4 = fixed count)
    public var artistsGridColumnCount: Int?
    public var albumsGridColumnCount: Int?
    public var playlistsGridColumnCount: Int?
    /// Feature D: Local metadata extraction revision version (default 1, bump to 2 for improved extraction)
    public var localMetadataExtractionVersion: Int

    public func gridColumnCount(for category: LibraryCategory) -> Int? {
        switch category {
        case .artists: return artistsGridColumnCount
        case .albums: return albumsGridColumnCount
        case .playlists: return playlistsGridColumnCount
        default: return nil
        }
    }

    public mutating func setGridColumnCount(_ count: Int?, for category: LibraryCategory) {
        let validated: Int? = {
            guard let count, (2...4).contains(count) else { return nil }
            return count
        }()
        switch category {
        case .artists: artistsGridColumnCount = validated
        case .albums: albumsGridColumnCount = validated
        case .playlists: playlistsGridColumnCount = validated
        default: break
        }
    }

    /// Backwards compatibility property
    public var accentTheme: AppTheme {
        get { appTheme }
        set { appTheme = newValue }
    }

    // Initialize with configured properties
    public nonisolated init(
        appTheme: AppTheme = .dark,
        defaultLibraryCategory: LibraryCategory = .artists,
        playerBackgroundStyle: PlayerBackgroundStyle = .albumColor,
        albumPageBackgroundStyle: PlayerBackgroundStyle = .solid,
        homeSections: [HomeSectionPreference] = HomeSectionPreference.defaults(),
        artistSortOption: ArtistSortOption = .name,
        isArtistSortReversed: Bool = false,
        albumSortOption: AlbumSortOption = .title,
        isAlbumSortReversed: Bool = false,
        playlistSortOption: PlaylistSortOption = .name,
        isPlaylistSortReversed: Bool = false,
        trackSortOption: TrackSortOption = .title,
        isTrackSortReversed: Bool = false,
        libraryScanMethod: LibraryScanMethod = .id3Tags,
        folderHierarchyLayout: FolderHierarchyLayout = .auto,
        autoPlayNext: Bool = true,
        rememberPlaybackPosition: Bool = true,
        rememberPlaybackPositionMinMinutes: Double = 10.0,
        showAudioSpecsInPlayer: Bool = true,
        useProgressBar: Bool = true,
        isCrossfadeEnabled: Bool = false,
        crossfadeDuration: Double = 4.0,
        lastScanDate: Date? = nil,
        linkedFolderName: String? = nil,
        linkedFolders: [LinkedFolder] = [],
        totalScannedFiles: Int = 0,
        autoHideDuplicates: Bool = true,
        autoEnrichMissingArtwork: Bool = true,
        writeMetadataToAudioFiles: Bool = false,
        playTrackInCurrentQueue: Bool = false,
        tapToPlayNext: Bool = false,
        customShuffleTarget: ShuffleTarget = .all,
        joinedArtists: [String] = [],
        smoothSkippingEnabled: Bool = false,
        isLyricsViewPreferred: Bool = false,
        removedTrackPaths: Set<String> = [],
        isHapticsEnabled: Bool = false,
        isOfflineModeEnabled: Bool = false,
        manualCollaborativeAlbumIDs: Set<String> = [],
        originalAlbumArtistsByTrackID: [String: String] = [:],
        disabledFolderIDs: Set<UUID> = [],
        isArtworkRounded: Bool = true,
        usePlayerIcons: Bool = false,
        trackIDSchemeVersion: Int = 1,
        serverSources: [ServerSourceLink] = [],
        downloadNextSongOnWiFi: Bool = true,
        autoDownloadOnPlay: Bool = false,
        downloadOnCellular: Bool = true,
        downloadOverCellular: Bool = false,
        cacheInAdvanceEnabled: Bool = false,
        cacheInAdvanceCount: Int = 3,
        removedJellyfinItemIDs: Set<String> = [],
        albumMergeGroups: [AlbumMergeGroup] = [],
        dismissedAlbumMergeKeys: Set<String> = [],
        albumMergeMode: AlbumMergeMode = .manually,
        hideServerAlbumDuplicates: Bool = false,
        hideServerDuplicateExemptAlbumIDs: Set<String> = [],
        hideServerDuplicateExemptTrackIDs: Set<UUID> = [],
        isCapitalizationEnabled: Bool = true,
        customArtistSeparators: [String] = [],
        artistsGridColumnCount: Int? = nil,
        albumsGridColumnCount: Int? = nil,
        playlistsGridColumnCount: Int? = nil,
        localMetadataExtractionVersion: Int = 1
    ) {
        self.appTheme = appTheme
        self.defaultLibraryCategory = defaultLibraryCategory
        self.playerBackgroundStyle = playerBackgroundStyle
        self.albumPageBackgroundStyle = albumPageBackgroundStyle
        self.homeSections = HomeSectionPreference.normalized(homeSections)
        self.artistSortOption = artistSortOption
        self.isArtistSortReversed = isArtistSortReversed
        self.albumSortOption = albumSortOption
        self.isAlbumSortReversed = isAlbumSortReversed
        self.playlistSortOption = playlistSortOption
        self.isPlaylistSortReversed = isPlaylistSortReversed
        self.trackSortOption = trackSortOption
        self.isTrackSortReversed = isTrackSortReversed
        self.libraryScanMethod = libraryScanMethod
        self.folderHierarchyLayout = folderHierarchyLayout
        self.autoPlayNext = autoPlayNext
        self.rememberPlaybackPosition = rememberPlaybackPosition
        self.rememberPlaybackPositionMinMinutes = rememberPlaybackPositionMinMinutes
        self.showAudioSpecsInPlayer = showAudioSpecsInPlayer
        self.useProgressBar = useProgressBar
        self.isCrossfadeEnabled = isCrossfadeEnabled
        self.crossfadeDuration = crossfadeDuration
        self.lastScanDate = lastScanDate
        self.linkedFolders = linkedFolders
        self.linkedFolderName = linkedFolders.first?.name ?? linkedFolderName
        self.totalScannedFiles = totalScannedFiles
        self.autoHideDuplicates = autoHideDuplicates
        self.autoEnrichMissingArtwork = autoEnrichMissingArtwork
        self.writeMetadataToAudioFiles = writeMetadataToAudioFiles
        self.playTrackInCurrentQueue = playTrackInCurrentQueue
        self.tapToPlayNext = tapToPlayNext
        self.customShuffleTarget = customShuffleTarget
        self.joinedArtists = joinedArtists
        self.smoothSkippingEnabled = smoothSkippingEnabled
        self.isLyricsViewPreferred = isLyricsViewPreferred
        self.removedTrackPaths = removedTrackPaths
        self.isHapticsEnabled = isHapticsEnabled
        self.isOfflineModeEnabled = isOfflineModeEnabled
        self.manualCollaborativeAlbumIDs = manualCollaborativeAlbumIDs
        self.originalAlbumArtistsByTrackID = originalAlbumArtistsByTrackID
        self.disabledFolderIDs = disabledFolderIDs
        self.isArtworkRounded = isArtworkRounded
        self.usePlayerIcons = usePlayerIcons
        self.trackIDSchemeVersion = trackIDSchemeVersion
        self.serverSources = serverSources
        self.downloadNextSongOnWiFi = downloadNextSongOnWiFi
        self.autoDownloadOnPlay = autoDownloadOnPlay
        self.downloadOnCellular = downloadOnCellular
        self.downloadOverCellular = downloadOverCellular
        self.cacheInAdvanceEnabled = cacheInAdvanceEnabled
        self.cacheInAdvanceCount = min(max(cacheInAdvanceCount, 0), 25)
        self.removedJellyfinItemIDs = removedJellyfinItemIDs
        self.albumMergeGroups = albumMergeGroups
        self.dismissedAlbumMergeKeys = dismissedAlbumMergeKeys
        self.albumMergeMode = albumMergeMode
        self.hideServerAlbumDuplicates = hideServerAlbumDuplicates
        self.hideServerDuplicateExemptAlbumIDs = hideServerDuplicateExemptAlbumIDs
        self.hideServerDuplicateExemptTrackIDs = hideServerDuplicateExemptTrackIDs
        self.isCapitalizationEnabled = isCapitalizationEnabled
        self.customArtistSeparators = customArtistSeparators
        self.artistsGridColumnCount = artistsGridColumnCount.flatMap { (2...4).contains($0) ? $0 : nil }
        self.albumsGridColumnCount = albumsGridColumnCount.flatMap { (2...4).contains($0) ? $0 : nil }
        self.playlistsGridColumnCount = playlistsGridColumnCount.flatMap { (2...4).contains($0) ? $0 : nil }
        self.localMetadataExtractionVersion = localMetadataExtractionVersion
    }

    // MARK: - Custom Codable to seamlessly decode older settings JSON
    enum CodingKeys: String, CodingKey {
        // App theme option
        case appTheme
        // Accent theme option
        case accentTheme   // Legacy key retained for backwards decoding
        // Default library category option
        case defaultLibraryCategory
        // Player background style option
        case playerBackgroundStyle
        // Album page background style option (iOS)
        case albumPageBackgroundStyle
        // Home page sections order + enabled (iOS)
        case homeSections
        case artistSortOption
        case isArtistSortReversed
        case albumSortOption
        case isAlbumSortReversed
        case playlistSortOption
        case isPlaylistSortReversed
        case trackSortOption
        case isTrackSortReversed
        // Library scan method option
        case libraryScanMethod
        // Folder hierarchy layout option (FOLDER mode)
        case folderHierarchyLayout
        // Auto play next option
        case autoPlayNext
        // Remember playback position option
        case rememberPlaybackPosition
        // Minimum track length in minutes to remember playback position
        case rememberPlaybackPositionMinMinutes
        // Show audio specs in player option
        case showAudioSpecsInPlayer
        // Use progress bar option
        case useProgressBar
        // Is crossfade enabled option
        case isCrossfadeEnabled
        // Crossfade duration option
        case crossfadeDuration
        // Last scan date option
        case lastScanDate
        // Linked folder name option
        case linkedFolderName
        // Linked folders array option
        case linkedFolders
        // Total scanned files option
        case totalScannedFiles
        // Auto hide duplicates option
        case autoHideDuplicates
        // Auto enrich missing artwork option
        case autoEnrichMissingArtwork
        // Write metadata to audio files option
        case writeMetadataToAudioFiles
        // Play track in current queue option
        case playTrackInCurrentQueue
        // Tap to play next option
        case tapToPlayNext
        // Custom shuffle target option
        case customShuffleTarget
        // Joined artists option
        case joinedArtists
        // Smooth skipping enabled option
        case smoothSkippingEnabled
        // Persistent lyrics view preference option
        case isLyricsViewPreferred
        // Persistently removed/hidden track file paths
        case removedTrackPaths
        // Haptics enabled option
        case isHapticsEnabled
        // Offline option
        case isOfflineModeEnabled
        // Collaborative album settings
        case manualCollaborativeAlbumIDs
        case originalAlbumArtistsByTrackID
        case disabledFolderIDs
        case isArtworkRounded
        case usePlayerIcons
        case trackIDSchemeVersion
        case serverSources = "jellyfinServers" // legacy key kept so existing Jellyfin links decode unchanged
        case downloadNextSongOnWiFi
        case autoDownloadOnPlay
        case downloadOnCellular
        case downloadOverCellular
        case cacheInAdvanceEnabled
        case cacheInAdvanceCount
        case removedJellyfinItemIDs
        case albumMergeGroups
        case dismissedAlbumMergeKeys
        case albumMergeMode
        case hideServerAlbumDuplicates
        case hideServerDuplicateExemptAlbumIDs
        case hideServerDuplicateExemptTrackIDs
        case isCapitalizationEnabled
        case customArtistSeparators
        case artistsGridColumnCount
        case albumsGridColumnCount
        case playlistsGridColumnCount
        case localMetadataExtractionVersion
    }

    // Initialize with configured properties
    public nonisolated init(from decoder: Decoder) throws {
        // Container
        let container = try decoder.container(keyedBy: CodingKeys.self)

        // Prefer the current `appTheme` key; fall back to the old `accentTheme` string and remap renamed cases.
        if let theme = (try? container.decodeIfPresent(AppTheme.self, forKey: .appTheme)) {
            self.appTheme = theme
        } else if let oldAccent = (try? container.decodeIfPresent(String.self, forKey: .accentTheme)) {
            switch oldAccent.lowercased() {
            case "slate": self.appTheme = .gray
            case "cobalt": self.appTheme = .blue
            case "emerald": self.appTheme = .green
            case "amber": self.appTheme = .orange
            default: self.appTheme = .dark
            }
        } else {
            self.appTheme = .dark
        }

        // All other settings use safe decodeIfPresent with sensible defaults so missing keys don't throw.
        self.defaultLibraryCategory = (try? container.decodeIfPresent(LibraryCategory.self, forKey: .defaultLibraryCategory)) ?? .artists
        self.playerBackgroundStyle = (try? container.decodeIfPresent(PlayerBackgroundStyle.self, forKey: .playerBackgroundStyle)) ?? .albumColor
        self.albumPageBackgroundStyle = (try? container.decodeIfPresent(PlayerBackgroundStyle.self, forKey: .albumPageBackgroundStyle)) ?? .solid
        self.homeSections = HomeSectionPreference.normalized(
            try? container.decodeIfPresent([HomeSectionPreference].self, forKey: .homeSections)
        )
        self.artistSortOption = (try? container.decodeIfPresent(ArtistSortOption.self, forKey: .artistSortOption)) ?? .name
        self.isArtistSortReversed = (try? container.decodeIfPresent(Bool.self, forKey: .isArtistSortReversed)) ?? false
        self.albumSortOption = (try? container.decodeIfPresent(AlbumSortOption.self, forKey: .albumSortOption)) ?? .title
        self.isAlbumSortReversed = (try? container.decodeIfPresent(Bool.self, forKey: .isAlbumSortReversed)) ?? false
        self.playlistSortOption = (try? container.decodeIfPresent(PlaylistSortOption.self, forKey: .playlistSortOption)) ?? .name
        self.isPlaylistSortReversed = (try? container.decodeIfPresent(Bool.self, forKey: .isPlaylistSortReversed)) ?? false
        self.trackSortOption = (try? container.decodeIfPresent(TrackSortOption.self, forKey: .trackSortOption)) ?? .title
        self.isTrackSortReversed = (try? container.decodeIfPresent(Bool.self, forKey: .isTrackSortReversed)) ?? false
        self.libraryScanMethod = (try? container.decodeIfPresent(LibraryScanMethod.self, forKey: .libraryScanMethod)) ?? .id3Tags
        self.folderHierarchyLayout = (try? container.decodeIfPresent(FolderHierarchyLayout.self, forKey: .folderHierarchyLayout)) ?? .auto
        self.autoPlayNext = true
        self.rememberPlaybackPosition = (try? container.decodeIfPresent(Bool.self, forKey: .rememberPlaybackPosition)) ?? true
        self.rememberPlaybackPositionMinMinutes = (try? container.decodeIfPresent(Double.self, forKey: .rememberPlaybackPositionMinMinutes)) ?? 10.0
        self.showAudioSpecsInPlayer = (try? container.decodeIfPresent(Bool.self, forKey: .showAudioSpecsInPlayer)) ?? true
        self.useProgressBar = (try? container.decodeIfPresent(Bool.self, forKey: .useProgressBar)) ?? true
        self.isCrossfadeEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .isCrossfadeEnabled)) ?? false
        self.crossfadeDuration = (try? container.decodeIfPresent(Double.self, forKey: .crossfadeDuration)) ?? 4.0
        self.lastScanDate = (try? container.decodeIfPresent(Date.self, forKey: .lastScanDate))

        var decodedFolders = (try? container.decodeIfPresent([LinkedFolder].self, forKey: .linkedFolders)) ?? []
        let legacyFolderName = (try? container.decodeIfPresent(String.self, forKey: .linkedFolderName))
        if decodedFolders.isEmpty, let legacy = legacyFolderName, !legacy.isEmpty {
            let legacyBookmark = UserDefaults.standard.data(forKey: "linkedMusicDirectoryBookmark")
            decodedFolders = [
                LinkedFolder(
                    name: legacy,
                    bookmarkData: legacyBookmark,
                    isExcludedFromTagEnrichment: false,
                    dateAdded: self.lastScanDate ?? Date()
                )
            ]
        }
        self.linkedFolders = decodedFolders
        self.linkedFolderName = decodedFolders.first?.name ?? legacyFolderName

        self.totalScannedFiles = (try? container.decodeIfPresent(Int.self, forKey: .totalScannedFiles)) ?? 0
        self.autoHideDuplicates = (try? container.decodeIfPresent(Bool.self, forKey: .autoHideDuplicates)) ?? true
        self.autoEnrichMissingArtwork = (try? container.decodeIfPresent(Bool.self, forKey: .autoEnrichMissingArtwork)) ?? true
        self.writeMetadataToAudioFiles = (try? container.decodeIfPresent(Bool.self, forKey: .writeMetadataToAudioFiles)) ?? false
        self.playTrackInCurrentQueue = (try? container.decodeIfPresent(Bool.self, forKey: .playTrackInCurrentQueue)) ?? false
        self.tapToPlayNext = (try? container.decodeIfPresent(Bool.self, forKey: .tapToPlayNext)) ?? false
        self.customShuffleTarget = (try? container.decodeIfPresent(ShuffleTarget.self, forKey: .customShuffleTarget)) ?? .all
        self.joinedArtists = (try? container.decodeIfPresent([String].self, forKey: .joinedArtists)) ?? []
        self.smoothSkippingEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .smoothSkippingEnabled)) ?? false
        self.isLyricsViewPreferred = (try? container.decodeIfPresent(Bool.self, forKey: .isLyricsViewPreferred)) ?? false
        self.removedTrackPaths = (try? container.decodeIfPresent(Set<String>.self, forKey: .removedTrackPaths)) ?? []
        self.isHapticsEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .isHapticsEnabled)) ?? false
        self.isOfflineModeEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .isOfflineModeEnabled)) ?? false
        self.manualCollaborativeAlbumIDs = (try? container.decodeIfPresent(Set<String>.self, forKey: .manualCollaborativeAlbumIDs)) ?? []
        self.originalAlbumArtistsByTrackID = (try? container.decodeIfPresent([String: String].self, forKey: .originalAlbumArtistsByTrackID)) ?? [:]
        self.disabledFolderIDs = (try? container.decodeIfPresent(Set<UUID>.self, forKey: .disabledFolderIDs)) ?? []
        self.isArtworkRounded = (try? container.decodeIfPresent(Bool.self, forKey: .isArtworkRounded)) ?? true
        self.usePlayerIcons = (try? container.decodeIfPresent(Bool.self, forKey: .usePlayerIcons)) ?? false
        self.trackIDSchemeVersion = (try? container.decodeIfPresent(Int.self, forKey: .trackIDSchemeVersion)) ?? 1
        self.serverSources = (try? container.decodeIfPresent([ServerSourceLink].self, forKey: .serverSources)) ?? []
        self.downloadNextSongOnWiFi = (try? container.decodeIfPresent(Bool.self, forKey: .downloadNextSongOnWiFi)) ?? true
        self.autoDownloadOnPlay = (try? container.decodeIfPresent(Bool.self, forKey: .autoDownloadOnPlay)) ?? false
        self.downloadOnCellular = (try? container.decodeIfPresent(Bool.self, forKey: .downloadOnCellular)) ?? true
        self.downloadOverCellular = (try? container.decodeIfPresent(Bool.self, forKey: .downloadOverCellular)) ?? false
        self.cacheInAdvanceEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .cacheInAdvanceEnabled)) ?? false
        self.cacheInAdvanceCount = min(max((try? container.decodeIfPresent(Int.self, forKey: .cacheInAdvanceCount)) ?? 3, 0), 25)
        self.removedJellyfinItemIDs = (try? container.decodeIfPresent(Set<String>.self, forKey: .removedJellyfinItemIDs)) ?? []
        self.albumMergeGroups = (try? container.decodeIfPresent([AlbumMergeGroup].self, forKey: .albumMergeGroups)) ?? []
        self.dismissedAlbumMergeKeys = (try? container.decodeIfPresent(Set<String>.self, forKey: .dismissedAlbumMergeKeys)) ?? []
        self.albumMergeMode = (try? container.decodeIfPresent(AlbumMergeMode.self, forKey: .albumMergeMode)) ?? .manually
        self.hideServerAlbumDuplicates = (try? container.decodeIfPresent(Bool.self, forKey: .hideServerAlbumDuplicates)) ?? false
        self.hideServerDuplicateExemptAlbumIDs = (try? container.decodeIfPresent(Set<String>.self, forKey: .hideServerDuplicateExemptAlbumIDs)) ?? []
        self.hideServerDuplicateExemptTrackIDs = (try? container.decodeIfPresent(Set<UUID>.self, forKey: .hideServerDuplicateExemptTrackIDs)) ?? []
        self.isCapitalizationEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .isCapitalizationEnabled)) ?? true
        self.customArtistSeparators = (try? container.decodeIfPresent([String].self, forKey: .customArtistSeparators)) ?? []
        if let count = try? container.decodeIfPresent(Int.self, forKey: .artistsGridColumnCount), (2...4).contains(count) {
            self.artistsGridColumnCount = count
        } else {
            self.artistsGridColumnCount = nil
        }
        if let count = try? container.decodeIfPresent(Int.self, forKey: .albumsGridColumnCount), (2...4).contains(count) {
            self.albumsGridColumnCount = count
        } else {
            self.albumsGridColumnCount = nil
        }
        if let count = try? container.decodeIfPresent(Int.self, forKey: .playlistsGridColumnCount), (2...4).contains(count) {
            self.playlistsGridColumnCount = count
        } else {
            self.playlistsGridColumnCount = nil
        }
        self.localMetadataExtractionVersion = (try? container.decodeIfPresent(Int.self, forKey: .localMetadataExtractionVersion)) ?? 1
    }

    // Encode
    public nonisolated func encode(to encoder: Encoder) throws {
        // Container
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(appTheme, forKey: .appTheme)
        try container.encode(defaultLibraryCategory, forKey: .defaultLibraryCategory)
        try container.encode(playerBackgroundStyle, forKey: .playerBackgroundStyle)
        try container.encode(albumPageBackgroundStyle, forKey: .albumPageBackgroundStyle)
        try container.encode(homeSections, forKey: .homeSections)
        try container.encode(artistSortOption, forKey: .artistSortOption)
        try container.encode(isArtistSortReversed, forKey: .isArtistSortReversed)
        try container.encode(albumSortOption, forKey: .albumSortOption)
        try container.encode(isAlbumSortReversed, forKey: .isAlbumSortReversed)
        try container.encode(playlistSortOption, forKey: .playlistSortOption)
        try container.encode(isPlaylistSortReversed, forKey: .isPlaylistSortReversed)
        try container.encode(trackSortOption, forKey: .trackSortOption)
        try container.encode(isTrackSortReversed, forKey: .isTrackSortReversed)
        try container.encode(libraryScanMethod, forKey: .libraryScanMethod)
        try container.encode(folderHierarchyLayout, forKey: .folderHierarchyLayout)
        try container.encode(autoPlayNext, forKey: .autoPlayNext)
        try container.encode(rememberPlaybackPosition, forKey: .rememberPlaybackPosition)
        try container.encode(rememberPlaybackPositionMinMinutes, forKey: .rememberPlaybackPositionMinMinutes)
        try container.encode(showAudioSpecsInPlayer, forKey: .showAudioSpecsInPlayer)
        try container.encode(useProgressBar, forKey: .useProgressBar)
        try container.encode(isCrossfadeEnabled, forKey: .isCrossfadeEnabled)
        try container.encode(crossfadeDuration, forKey: .crossfadeDuration)
        try container.encodeIfPresent(lastScanDate, forKey: .lastScanDate)
        try container.encode(linkedFolders, forKey: .linkedFolders)
        try container.encodeIfPresent(linkedFolders.first?.name ?? linkedFolderName, forKey: .linkedFolderName)
        try container.encode(totalScannedFiles, forKey: .totalScannedFiles)
        try container.encode(autoHideDuplicates, forKey: .autoHideDuplicates)
        try container.encode(autoEnrichMissingArtwork, forKey: .autoEnrichMissingArtwork)
        try container.encode(writeMetadataToAudioFiles, forKey: .writeMetadataToAudioFiles)
        try container.encode(playTrackInCurrentQueue, forKey: .playTrackInCurrentQueue)
        try container.encode(tapToPlayNext, forKey: .tapToPlayNext)
        try container.encode(customShuffleTarget, forKey: .customShuffleTarget)
        try container.encode(joinedArtists, forKey: .joinedArtists)
        try container.encode(smoothSkippingEnabled, forKey: .smoothSkippingEnabled)
        try container.encode(isLyricsViewPreferred, forKey: .isLyricsViewPreferred)
        try container.encode(removedTrackPaths, forKey: .removedTrackPaths)
        try container.encode(isHapticsEnabled, forKey: .isHapticsEnabled)
        try container.encode(isOfflineModeEnabled, forKey: .isOfflineModeEnabled)
        try container.encode(manualCollaborativeAlbumIDs, forKey: .manualCollaborativeAlbumIDs)
        try container.encode(originalAlbumArtistsByTrackID, forKey: .originalAlbumArtistsByTrackID)
        try container.encode(disabledFolderIDs, forKey: .disabledFolderIDs)
        try container.encode(isArtworkRounded, forKey: .isArtworkRounded)
        try container.encode(usePlayerIcons, forKey: .usePlayerIcons)
        try container.encode(trackIDSchemeVersion, forKey: .trackIDSchemeVersion)
        try container.encode(serverSources, forKey: .serverSources)
        try container.encode(downloadNextSongOnWiFi, forKey: .downloadNextSongOnWiFi)
        try container.encode(autoDownloadOnPlay, forKey: .autoDownloadOnPlay)
        try container.encode(downloadOnCellular, forKey: .downloadOnCellular)
        try container.encode(downloadOverCellular, forKey: .downloadOverCellular)
        try container.encode(cacheInAdvanceEnabled, forKey: .cacheInAdvanceEnabled)
        try container.encode(cacheInAdvanceCount, forKey: .cacheInAdvanceCount)
        try container.encode(removedJellyfinItemIDs, forKey: .removedJellyfinItemIDs)
        try container.encode(albumMergeGroups, forKey: .albumMergeGroups)
        try container.encode(dismissedAlbumMergeKeys, forKey: .dismissedAlbumMergeKeys)
        try container.encode(albumMergeMode, forKey: .albumMergeMode)
        try container.encode(hideServerAlbumDuplicates, forKey: .hideServerAlbumDuplicates)
        try container.encode(hideServerDuplicateExemptAlbumIDs, forKey: .hideServerDuplicateExemptAlbumIDs)
        try container.encode(hideServerDuplicateExemptTrackIDs, forKey: .hideServerDuplicateExemptTrackIDs)
        try container.encode(isCapitalizationEnabled, forKey: .isCapitalizationEnabled)
        try container.encode(customArtistSeparators, forKey: .customArtistSeparators)
        try container.encodeIfPresent(artistsGridColumnCount, forKey: .artistsGridColumnCount)
        try container.encodeIfPresent(albumsGridColumnCount, forKey: .albumsGridColumnCount)
        try container.encodeIfPresent(playlistsGridColumnCount, forKey: .playlistsGridColumnCount)
        try container.encode(localMetadataExtractionVersion, forKey: .localMetadataExtractionVersion)
    }
}

// MARK: - ShuffleTarget

/// Target entity for the custom Home shuffle trigger.
public enum ShuffleTarget: Codable, Equatable, Sendable {
    // All option
    case all
    case artist(name: String)
    case album(title: String, artist: String)
    case playlist(id: UUID, name: String)

    // Controls is all
    public var isAll: Bool {
        if case .all = self { return true }
        return false
    }

    public var displayName: String {
        switch self {
        case .all: return "ALL"
        case .artist(let name): return name.uppercased()
        // Display title of the song
        case .album(let title, _): return title.uppercased()
        case .playlist(_, let name): return name.uppercased()
        }
    }

    /// Short category label shown alongside `displayName` in the Home shuffle button.
    public var typeLabel: String {
        switch self {
        case .all: return "LIBRARY"
        case .artist: return "ARTIST"
        case .album: return "ALBUM"
        case .playlist: return "PLAYLIST"
        }
    }
}
