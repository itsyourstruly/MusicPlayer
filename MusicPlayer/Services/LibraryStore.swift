import Foundation
import CryptoKit
import Observation
import SwiftUI
import os
#if canImport(UIKit)
import UIKit
#endif


/// Persistent cache record for a downloaded online track metadata result and artwork.
public struct CachedTrackMetadataRecord: Codable, Sendable {
    public var onlineMetadata: OnlineTrackMetadata
    public let localTrackSignature: String
    public let filePath: String
    public let fileName: String
    public let fileSizeBytes: Int64
    public let cachedArtworkKey: String?
    public let downloadedAt: Date
    public var wasApplied: Bool

    // Applied snapshot fields to perfectly restore tracks after rescan or unlink
    public var appliedTitle: String?
    public var appliedArtist: String?
    public var appliedAlbum: String?
    public var appliedAlbumArtist: String?
    public var appliedGenre: String?
    public var appliedYear: Int?
    public var appliedTrackNumber: Int?
    public var appliedOriginalTrackNumber: Int?
    public var appliedDeluxeTrackNumber: Int?
    public var appliedTotalTracks: Int?
    public var appliedDiscNumber: Int?

    public nonisolated init(
        onlineMetadata: OnlineTrackMetadata,
        localTrackSignature: String,
        filePath: String,
        fileName: String,
        fileSizeBytes: Int64,
        cachedArtworkKey: String?,
        downloadedAt: Date = Date(),
        wasApplied: Bool = false,
        appliedTitle: String? = nil,
        appliedArtist: String? = nil,
        appliedAlbum: String? = nil,
        appliedAlbumArtist: String? = nil,
        appliedGenre: String? = nil,
        appliedYear: Int? = nil,
        appliedTrackNumber: Int? = nil,
        appliedOriginalTrackNumber: Int? = nil,
        appliedDeluxeTrackNumber: Int? = nil,
        appliedTotalTracks: Int? = nil,
        appliedDiscNumber: Int? = nil
    ) {
        self.onlineMetadata = onlineMetadata
        self.localTrackSignature = localTrackSignature
        self.filePath = filePath
        self.fileName = fileName
        self.fileSizeBytes = fileSizeBytes
        self.cachedArtworkKey = cachedArtworkKey
        self.downloadedAt = downloadedAt
        self.wasApplied = wasApplied
        self.appliedTitle = appliedTitle
        self.appliedArtist = appliedArtist
        self.appliedAlbum = appliedAlbum
        self.appliedAlbumArtist = appliedAlbumArtist
        self.appliedGenre = appliedGenre
        self.appliedYear = appliedYear
        self.appliedTrackNumber = appliedTrackNumber
        self.appliedOriginalTrackNumber = appliedOriginalTrackNumber
        self.appliedDeluxeTrackNumber = appliedDeluxeTrackNumber
        self.appliedTotalTracks = appliedTotalTracks
        self.appliedDiscNumber = appliedDiscNumber
    }
}

/// Multi-index container for persistently cached downloaded metadata that survives unlinking, rescanning, and restarts.
public struct PersistentDownloadedMetadataCache: Codable, Sendable {
    public var recordsByFilePath: [String: CachedTrackMetadataRecord] = [:]
    public var recordsBySignature: [String: CachedTrackMetadataRecord] = [:]
    public var recordsByFileSignature: [String: CachedTrackMetadataRecord] = [:]

    public nonisolated init() {}

    public var totalRecordsCount: Int {
        recordsByFilePath.count
    }
}

/// Manifest metadata describing chunked binary cache on disk for ultra-high-speed parallel loading.
public struct LibraryChunksManifest: Codable, Sendable {
    public let totalTracks: Int
    public let chunkCount: Int
    public let chunkSize: Int

    public init(totalTracks: Int, chunkCount: Int, chunkSize: Int) {
        self.totalTracks = totalTracks
        self.chunkCount = chunkCount
        self.chunkSize = chunkSize
    }
}

/// Single binary property list snapshot for instant frame-1 cold boot loading.
public struct LibrarySnapshot: Codable, Sendable {
    public let version: Int
    public let tracks: [Track]
    public let albums: [Album]
    public let artists: [Artist]
    public let artistLookupIndex: [String: Artist]
    public let settingsHash: String

    public init(
        version: Int = 1,
        tracks: [Track],
        albums: [Album],
        artists: [Artist],
        artistLookupIndex: [String: Artist],
        settingsHash: String
    ) {
        self.version = version
        self.tracks = tracks
        self.albums = albums
        self.artists = artists
        self.artistLookupIndex = artistLookupIndex
        self.settingsHash = settingsHash
    }
}

/// Consolidated result of background album and artist grouping and synthesis.
public struct AlbumsAndArtistsResult: Sendable {
    public let tracks: [Track]
    public let albums: [Album]
    public let artists: [Artist]
    public let artistLookupIndex: [String: Artist]

    public init(
        tracks: [Track],
        albums: [Album],
        artists: [Artist],
        artistLookupIndex: [String: Artist]
    ) {
        self.tracks = tracks
        self.albums = albums
        self.artists = artists
        self.artistLookupIndex = artistLookupIndex
    }
}

/// Cached statistics for an individual linked folder or Jellyfin server.
public struct FolderStats: Codable, Sendable, Equatable {
    public var trackCount: Int
    public var albumCount: Int
    public var artistCount: Int

    public init(trackCount: Int = 0, albumCount: Int = 0, artistCount: Int = 0) {
        self.trackCount = trackCount
        self.albumCount = albumCount
        self.artistCount = artistCount
    }
}

/// High-performance search model driving asynchronous search projection from SearchEngine
@Observable
@MainActor
public final class LibrarySearchModel {
    public private(set) var flatResults: FlatSearchResults = .empty
    public private(set) var matchedTrackIDs: [UUID] = []
    public private(set) var matchedAlbumIDs: [String] = []
    public private(set) var matchedArtistIDs: [String] = []
    public private(set) var matchedPlaylistIDs: [UUID] = []
    public private(set) var isQueryActive: Bool = false
    public private(set) var isSearching: Bool = false
    private var currentQuery: String = ""
    private var searchTask: Task<Void, Never>? = nil

    public init() {}

    public func search(query: String) {
        // Q7: under 2 normalized characters means no search (unfiltered list).
        let clean = SearchNormalizer.meetsMinimumLength(query) ? SearchEngine.normalizeQuery(query) : ""
        if clean.isEmpty {
            searchTask?.cancel()
            currentQuery = ""
            isQueryActive = false
            isSearching = false
            flatResults = .empty
            matchedTrackIDs = []
            matchedAlbumIDs = []
            matchedArtistIDs = []
            matchedPlaylistIDs = []
            return
        }
        guard clean != currentQuery else { return }
        searchTask?.cancel()
        currentQuery = clean
        isSearching = true

        searchTask = Task.detached(priority: .userInitiated) { [weak self] in
            try? await Task.sleep(nanoseconds: 70_000_000)
            guard !Task.isCancelled else { return }
            let flat = await SearchEngine.shared.searchFlat(
                query: query,
                maxTrackResults: 200,
                maxAlbumResults: 50,
                maxArtistResults: 50,
                maxPlaylistResults: 50
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self = self, self.currentQuery == clean else { return }
                self.flatResults = flat
                self.matchedTrackIDs = flat.trackIDs
                self.matchedAlbumIDs = flat.albumIDs
                self.matchedArtistIDs = flat.artistIDs
                self.matchedPlaylistIDs = flat.playlistIDs
                self.isQueryActive = true
                self.isSearching = false
                AppLogger.library.info("LibrarySearchModel published query '\(clean)': \(flat.trackIDs.count) tracks, \(flat.albumIDs.count) albums, \(flat.artistIDs.count) artists.")
            }
        }
    }
}

/// Unified `@Observable` central library state and data persistence store.
/// Manages tracks, albums, artists, playlists, user preferences, and background scanning.
@Observable
@MainActor
public final class LibraryStore {
    // Shared reference for cross-component access
    public static weak var shared: LibraryStore? = nil

    // MARK: - Search Model
    public let searchModel = LibrarySearchModel()

    // MARK: - Core State

    // All tracks loaded in the user library
    public private(set) var tracks: [Track] = [] {
        didSet {
            tracksMutationGeneration &+= 1
            playlistTrackLookupCache = nil
            invalidateSortedCaches()
            libraryContentChanged()
        }
    }
    @ObservationIgnored private var tracksMutationGeneration: Int = 0
    // Lazily rebuilt ID -> Track index used to resolve playlists; invalidated (O(1)) on every `tracks` mutation,
    // so it never goes stale even where `tracksByID` is only refreshed later by `rebuildAlbumLookups()`.
    @ObservationIgnored private var playlistTrackLookupCache: [UUID: Track]?
    // Fast O(1) indexed lookup for tracks by UUID
    public private(set) var tracksByID: [UUID: Track] = [:]
    /// Maps each track ID to its parent album's canonical artwork key so player and track UIs match the album.
    public private(set) var albumArtworkKeyByTrackID: [UUID: String] = [:]
    // Grouped album entities
    public private(set) var albums: [Album] = [] {
        didSet {
            rebuildAlbumArtworkMap(from: albums)
            invalidateSortedCaches()
            libraryContentChanged()
        }
    }
    // Grouped artist entities
    public private(set) var artists: [Artist] = [] {
        didSet {
            invalidateSortedCaches()
            libraryContentChanged()
        }
    }

    // MARK: - Library View (source selection + duplicate hiding)

    /// What the Library tabs and Library search show: enabled sources only, and the best copy of each
    /// duplicate when two or more sources are enabled. Computed off the main actor; nil until first built.
    private(set) var libraryView: LibraryViewSnapshot? = nil
    @ObservationIgnored private var libraryViewTask: Task<Void, Never>? = nil
    @ObservationIgnored private var libraryViewDirty = false
    @ObservationIgnored private(set) var libraryContentGeneration = 0
    /// Views already built for the current library content, keyed by the disabled-source set (instant toggles back).
    @ObservationIgnored private var libraryViewCache: [String: LibraryViewSnapshot] = [:]
    @ObservationIgnored private var libraryViewCacheGeneration = -1

    private func libraryContentChanged() {
        libraryContentGeneration &+= 1
        scheduleLibraryViewRebuild()
    }

    /// Coalesces requests and rebuilds the Library view in a detached task; the main actor only swaps the result in.
    func scheduleLibraryViewRebuild() {
        libraryViewDirty = true
        guard libraryViewTask == nil else { return }
        libraryViewTask = Task { @MainActor [weak self] in
            await Task.yield()
            while let self, self.libraryViewDirty {
                self.libraryViewDirty = false
                let generation = self.libraryContentGeneration
                let signature = self.libraryViewSignature()
                if self.libraryViewCacheGeneration != generation {
                    self.libraryViewCache.removeAll()
                    self.libraryViewCacheGeneration = generation
                }
                if let cached = self.libraryViewCache[signature] {
                    self.publishLibraryView(cached)
                    continue
                }
                let input = self.makeLibraryViewInput()
                let built = await Task.detached(priority: .userInitiated) {
                    LibraryViewBuilder.build(input)
                }.value
                // A newer change arrived while building: loop again with fresh inputs.
                guard generation == self.libraryContentGeneration,
                      signature == self.libraryViewSignature() else {
                    self.libraryViewDirty = true
                    continue
                }
                if self.libraryViewCache.count >= 4 { self.libraryViewCache.removeAll() }
                self.libraryViewCache[signature] = built
                self.publishLibraryView(built)
            }
            self?.libraryViewTask = nil
        }
    }

    /// Cache key for a Library view: the disabled-source set plus the Offline state.
    private func libraryViewSignature() -> String {
        settings.disabledFolderIDs.map(\.uuidString).sorted().joined(separator: ",")
            + (OfflineMode.isEnabled ? "|offline" : "")
    }

    // MARK: - Offline

    /// Bumped when Offline turns on or off, or a download changes while on, so views reading filtered lists refresh.
    private(set) var offlineRevision = 0

    /// True while Offline filters what is shown (reads `offlineRevision` so SwiftUI observes changes).
    var isOfflineFiltering: Bool {
        _ = offlineRevision
        return OfflineMode.isEnabled
    }

    /// False only for a server track without a finished download while Offline is on. O(1).
    func isPlayableNow(_ track: Track) -> Bool {
        guard isOfflineFiltering, OfflineMode.isServerTrack(track) else { return true }
        return JellyfinDownloadManager.shared.isDownloaded(trackId: track.id)
    }

    /// Mirrors the setting into the central gate. Offline only applies while at least one server is connected.
    private func applyOfflineMode() {
        let enabled = settings.isOfflineModeEnabled && !settings.serverSources.isEmpty
        guard OfflineMode.set(enabled) else { return }
        offlineRevision &+= 1
        scheduleLibraryViewRebuild()
        JellyfinDownloadManager.shared.offlineModeChanged()
        if enabled { AudioPlayerService.shared?.offlineModeDidEnable() }
    }

    private func makeLibraryViewInput() -> LibraryViewInput {
        LibraryViewInput(
            tracks: tracks,
            albums: albums,
            artists: artists,
            sourceOrder: settings.linkedFolders.map(\.id) + settings.serverSources.map(\.id),
            disabledSourceIDs: settings.disabledFolderIDs,
            localFolderPaths: settings.linkedFolders.compactMap { folder in folder.path.map { (id: folder.id, path: $0) } },
            downloadedTrackIDs: JellyfinDownloadManager.shared.downloadedTrackIDs,
            joinedArtists: settings.joinedArtists,
            offlineOnly: OfflineMode.isEnabled
        )
    }

    private func publishLibraryView(_ view: LibraryViewSnapshot) {
        libraryView = view
        if albumArtworkKeyByTrackID != view.albumArtworkKeyByTrackID {
            albumArtworkKeyByTrackID = view.albumArtworkKeyByTrackID
        }
        invalidateSortedCaches()
        libraryViewRevision &+= 1
        prewarmTrackSort()
    }

    private func rebuildAlbumArtworkMap(from primaryAlbums: [Album], fallback: [Album] = []) {
        var map: [UUID: String] = [:]
        map.reserveCapacity(tracks.count)
        for album in fallback {
            guard let key = album.effectiveArtworkKey, !key.isEmpty else { continue }
            for track in album.tracks where map[track.id] == nil {
                map[track.id] = key
            }
        }
        for album in primaryAlbums {
            guard let key = album.effectiveArtworkKey, !key.isEmpty else { continue }
            for track in album.tracks {
                map[track.id] = key
            }
        }
        if albumArtworkKeyByTrackID != map {
            albumArtworkKeyByTrackID = map
        }
    }

    /// Resolves the canonical album artwork key for a track so player, queue, and track rows match its album.
    public func resolvedArtworkKey(for track: Track) -> String? {
        albumArtworkKeyByTrackID[track.id] ?? track.artworkKey
    }

    /// Observed counter bumped each time a new Library view is published. The sorted-list getters below
    /// return @ObservationIgnored caches on a hit, so without reading this a view body that only ever hit
    /// the cache would register no dependency and keep showing the old list (e.g. after Offline changes).
    private(set) var libraryViewRevision = 0

    /// Album as shown in the Library for the current source selection (nil if not visible there).
    private func viewAlbum(forID id: String) -> Album? {
        if let view = libraryView { return view.albumsByID[id] }
        return albumsByID[id]
    }

    /// Artist as shown in the Library for the current source selection (nil if not visible there).
    private func viewArtist(forID id: String) -> Artist? {
        if let view = libraryView { return view.artistsByID[id] }
        return artistLookupIndex[id]
    }

    /// Artist by stable ID: the Library-view version when visible, otherwise the full library entity.
    public func artist(forID id: String) -> Artist? {
        libraryView?.artistsByID[id] ?? artistLookupIndex[id]
    }
    // User-created and smart playlists
    public private(set) var playlists: [Playlist] = [] {
        didSet { invalidateSortedCaches() }
    }
    // Search index version to trigger reactive search updates
    public var searchIndexVersion: Int = 0
    // ID of the last playlist to which a track was added
    public private(set) var lastAddedPlaylistID: UUID?
    // Track playback counts keyed by track ID
    public private(set) var playCounts: [UUID: Int] = [:]
    // Track saved playback positions (in seconds) keyed by track ID
    public private(set) var playbackPositions: [UUID: TimeInterval] = [:]
    // Quick-access pinned playlists and collections
    public private(set) var pinnedItemIDs: [PinnedItemIdentifier] = []
    @ObservationIgnored public private(set) var pinnedItemsCache: [PinnedItem] = []
    // IDs of albums pinned to home view
    public private(set) var pinnedAlbumIDs: Set<String> = []
    // Recently played album IDs (ordered most recent first, max 25)
    public private(set) var recentAlbumIDs: [String] = []
    @ObservationIgnored public private(set) var recentAlbumsCache: [Album] = []

    /// Computed recently played albums matching known library albums
    public var recentAlbums: [Album] {
        if isOfflineFiltering { return recentAlbumIDs.compactMap { viewAlbum(forID: $0) } }
        if !recentAlbumsCache.isEmpty {
            return recentAlbumsCache
        }
        return recentAlbumIDs.compactMap { albumsByID[$0] }
    }
    // Recently played track IDs from Search Library (ordered most recent first, max 50)
    public private(set) var recentSearchPlayedTrackIDs: [UUID] = []

    /// Computed recently played tracks from Search Library matching known library tracks
    public var recentSearchPlayedTracks: [Track] {
        return recentSearchPlayedTrackIDs.compactMap { tracksByID[$0] }.filter(isPlayableNow)
    }
    // User preferences and configuration store
    public var settings: AppSettings = AppSettings()

    // MARK: - Duplicate & Metadata Enrichment State

    // Detected groups of duplicate audio tracks
    public private(set) var duplicateGroups: [DuplicateGroup] = []
    // Pending metadata changes from background enrichment
    public private(set) var enrichmentDiffs: [MetadataDiff] = []
    // Metadata matches approved by the user
    public private(set) var verifiedGoodDiffs: [MetadataDiff] = []
    // Tracks that could not be automatically matched online
    public private(set) var unmatchedTrackIDs: Set<UUID> = []
    // Persistent multi-index downloaded metadata cache
    public private(set) var downloadedMetadataCache = PersistentDownloadedMetadataCache()
    // Controls is background checking metadata
    public private(set) var isBackgroundCheckingMetadata: Bool = false
    public private(set) var isBackgroundCheckingMetadataPaused: Bool = false
    public private(set) var backgroundCheckProgress: Double = 0.0
    public private(set) var backgroundCheckStatusText: String = ""
    public private(set) var backgroundCheckScannedCount: Int = 0
    public private(set) var backgroundCheckTotalCount: Int = 0
    // Controls is enriching metadata
    public private(set) var isEnrichingMetadata: Bool = false
    public private(set) var enrichProgress: Double = 0.0
    public private(set) var enrichStatusText: String = ""
    public private(set) var enrichProcessedCount: Int = 0
    public private(set) var enrichTotalCount: Int = 0

    // MARK: - Artist Discography Multi-Source Scan State
    public var isScanningArtistDiscography: Bool = false
    public var isDiscographyScanComplete: Bool = false
    public var activeDiscographyScanArtistName: String? = nil
    public var discographyScanProgress: Double = 0.0
    public var discographyScanStatusText: String = ""
    public var discographyScanResult: DiscographyScanResult? = nil

    public var verifiedGoodCount: Int {
        verifiedGoodDiffs.count
    }

    private var hasExcludedFolders: Bool {
        settings.linkedFolders.contains { $0.isExcludedFromTagEnrichment }
    }

    public var visibleEnrichmentDiffs: [MetadataDiff] {
        enrichmentDiffs.filter { !isTrackExcludedFromTagEnrichment($0.localTrack) }
    }

    public var visibleVerifiedGoodDiffs: [MetadataDiff] {
        verifiedGoodDiffs.filter { !isTrackExcludedFromTagEnrichment($0.localTrack) }
    }

    public var visibleVerifiedGoodCount: Int {
        visibleVerifiedGoodDiffs.count
    }

    public var visibleDuplicateGroups: [DuplicateGroup] {
        duplicateGroups.compactMap { (group: DuplicateGroup) -> DuplicateGroup? in
            let nonExcludedCandidates = group.candidates.filter { !isTrackExcludedFromTagEnrichment($0.track) }
            if nonExcludedCandidates.count < 2 {
                return nil
            }
            return DuplicateGroup(
                id: group.id,
                normalizedTitle: group.normalizedTitle,
                normalizedArtist: group.normalizedArtist,
                candidates: nonExcludedCandidates,
                selectedPrimaryTrackID: group.selectedPrimaryTrackID
            )
        }
    }

    public var unmatchedTracks: [Track] {
        let idSet = unmatchedTrackIDs
        return tracks.filter { idSet.contains($0.id) && !isTrackExcludedFromTagEnrichment($0) }
    }

    public var unmatchedTracksCount: Int {
        unmatchedTracks.count
    }

    // Fast O(1) index mapping normalized artist name variants and IDs to Artist entities
    @ObservationIgnored public private(set) var artistLookupIndex: [String: Artist] = [:]

    // MARK: - Scanning & Loading State

    // Indicates initial background loading of persisted library data from disk
    public private(set) var isInitialLoading: Bool = true
    // Indicates active file system audio scanning
    public private(set) var isScanning: Bool = false
    public private(set) var currentlyScanningFolderID: UUID? = nil
    // Overall scanning completion progress (0.0 - 1.0)
    public private(set) var scanProgress: Double = 0.0
    // Human-readable status text for scanner UI
    public private(set) var scanStatusText: String = ""
    // Errors encountered per Jellyfin server ID
    public private(set) var jellyfinServerErrors: [UUID: String] = [:]
    // Last successful sync date per Jellyfin server ID
    public private(set) var jellyfinLastSyncDates: [UUID: Date] = [:]
    // Hidden tracks/albums listed under Settings > Sources > HIDDEN, newest first (UNKNOWN ITEM rows last, not persisted)
    public private(set) var hiddenItems: [HiddenLibraryItem] = []
    // True once `hidden_items.json` has been read (loaded off the main thread after launch)
    @ObservationIgnored var hiddenItemsLoaded: Bool = false
    // Server item IDs blocked because they were deleted, not hidden; never listed under HIDDEN
    @ObservationIgnored var hiddenDeletedServerItemIDs: Set<String> = []
    // Legacy hidden local files (hidden before saved copies existed) are read at most once per session
    @ObservationIgnored var hiddenLegacyResolveStarted: Bool = false
    // Debounced full server resync after returning UNKNOWN ITEM rows
    @ObservationIgnored var hiddenResyncTask: Task<Void, Never>? = nil
    /// Server sources whose stored tracks predate the current server credits format. Shown as a
    /// "RESCAN RECOMMENDED" note; never triggers a sync on its own. Not persisted (recomputed from tracks).
    public private(set) var serverRescanRecommended: Set<UUID> = []
    @ObservationIgnored private var rescanCheckGeneration = 0

    // MARK: - UI & Filter State

    public var searchQuery: String = "" {
        didSet {
            searchModel.search(query: searchQuery)
        }
    }
    public var globalSearchQuery: String = ""
    public var selectedCategory: LibraryCategory = .artists

    public var selectedSortOption: TrackSortOption {
        get { trackSortOption }
        set { trackSortOption = newValue }
    }
    public var trackSortOption: TrackSortOption = .title {
        didSet {
            cachedSortedTracks = nil
            persistLibrarySortSettings()
        }
    }
    // Controls is track sort reversed
    public var isTrackSortReversed: Bool = false {
        didSet {
            cachedSortedTracks = nil
            persistLibrarySortSettings()
        }
    }

    public var artistSortOption: ArtistSortOption = .name {
        didSet {
            cachedSortedArtists = nil
            persistLibrarySortSettings()
        }
    }
    // Controls is artist sort reversed
    public var isArtistSortReversed: Bool = false {
        didSet {
            cachedSortedArtists = nil
            persistLibrarySortSettings()
        }
    }

    public var albumSortOption: AlbumSortOption = .title {
        didSet {
            cachedSortedAlbums = nil
            persistLibrarySortSettings()
        }
    }
    // Controls is album sort reversed
    public var isAlbumSortReversed: Bool = false {
        didSet {
            cachedSortedAlbums = nil
            persistLibrarySortSettings()
        }
    }

    public var playlistSortOption: PlaylistSortOption = .name {
        didSet {
            cachedSortedPlaylists = nil
            persistLibrarySortSettings()
        }
    }
    // Controls is playlist sort reversed
    public var isPlaylistSortReversed: Bool = false {
        didSet {
            cachedSortedPlaylists = nil
            persistLibrarySortSettings()
        }
    }

    /// Suppresses sort→settings writes while applying a loaded AppSettings snapshot.
    @ObservationIgnored private var isApplyingLoadedSettings: Bool = false

    @ObservationIgnored private var cachedSortedTracks: [Track]? = nil {
        didSet { if cachedSortedTracks == nil { trackSortInvalidation &+= 1 } }
    }
    /// Bumped every time the sorted-tracks cache is invalidated; identifies the current background sort.
    @ObservationIgnored private var trackSortInvalidation: Int = 0
    /// Invalidation token of the background sort currently in flight (or finished).
    @ObservationIgnored private var pendingTrackSortToken: Int = -1
    /// Last completed sort, shown while a newer background sort is still running.
    @ObservationIgnored private var lastSortedTracks: [Track]? = nil
    /// Observed counter bumped when a background track sort lands, so views re-read filteredTracks.
    private var sortedTracksVersion: Int = 0
    @ObservationIgnored private var cachedSortedAlbums: [Album]? = nil
    @ObservationIgnored private var cachedSortedArtists: [Artist]? = nil
    @ObservationIgnored private var cachedSortedPlaylists: [Playlist]? = nil
    @ObservationIgnored private var cachedActiveTracks: [Track]? = nil
    @ObservationIgnored private var cachedActiveAlbums: [Album]? = nil
    @ObservationIgnored private var cachedActiveArtists: [Artist]? = nil
    @ObservationIgnored public private(set) var albumsByID: [String: Album] = [:]
    /// Punctuation-preserving identity key -> every album with that artist+title (never collapses distinct ids).
    @ObservationIgnored private var albumsByIdentityKey: [String: [Album]] = [:]

    @ObservationIgnored private var cachedFilteredTracksKey: String? = nil
    @ObservationIgnored private var cachedFilteredTracksResult: [Track]? = nil
    @ObservationIgnored private var cachedFilteredAlbumsKey: String? = nil
    @ObservationIgnored private var cachedFilteredAlbumsResult: [Album]? = nil
    @ObservationIgnored private var cachedFilteredArtistsKey: String? = nil
    @ObservationIgnored private var cachedFilteredArtistsResult: [Artist]? = nil
    @ObservationIgnored private var cachedFilteredPlaylistsKey: String? = nil
    @ObservationIgnored private var cachedFilteredPlaylistsResult: [Playlist]? = nil

    /// Rebuilds fast O(1) indexed lookup tables for albums and tracks
    private func rebuildAlbumLookups() {
        var byID: [String: Album] = [:]
        byID.reserveCapacity(albums.count)
        var byKey: [String: [Album]] = [:]
        byKey.reserveCapacity(albums.count)

        for album in albums {
            byID[album.id] = album
            byKey[album.identityKey, default: []].append(album)
        }
        self.albumsByID = byID
        self.albumsByIdentityKey = byKey

        var tByID: [UUID: Track] = [:]
        tByID.reserveCapacity(tracks.count)
        for track in tracks {
            tByID[track.id] = track
        }
        self.tracksByID = tByID
    }

    /// Reconciles recent albums (LATEST PLAYS) and pinned items against active `albumsByID` and `playlists`.
    public func reconcileRecentAndPinnedItems(previousAlbumsByID: [String: Album] = [:]) {
        remapAlbumReferences(previousAlbumsByID: previousAlbumsByID)

        // 1. Reconcile recent albums (LATEST PLAYS)
        if !settings.albumMergeGroups.isEmpty {
            var primaryByMemberID: [String: String] = [:]
            for group in settings.albumMergeGroups {
                for memberID in group.memberIDs {
                    primaryByMemberID[memberID] = group.primaryID
                }
            }
            var seen = Set<String>()
            self.recentAlbumIDs = self.recentAlbumIDs.compactMap { id in
                let target = primaryByMemberID[id] ?? id
                return seen.insert(target).inserted ? target : nil
            }
        }
        let freshRecents = self.recentAlbumIDs.compactMap { self.album(forID: $0) }
        self.recentAlbumsCache = freshRecents
        self.recentAlbumIDs = freshRecents.map(\.id)
        saveRecentAlbums()

        // 2. Reconcile pinned items
        var resolvedPins: [PinnedItem] = []
        var resolvedIDs: [PinnedItemIdentifier] = []
        var seenPinnedAlbumIDs = Set<String>()
        for identifier in self.pinnedItemIDs {
            switch identifier.type {
            case .playlist:
                if let plID = UUID(uuidString: identifier.targetID),
                   let pl = self.playlists.first(where: { $0.id == plID }) {
                    resolvedPins.append(.playlist(pl))
                    resolvedIDs.append(identifier)
                }
            case .album:
                if let al = self.album(forID: identifier.targetID) {
                    if seenPinnedAlbumIDs.insert(al.id).inserted {
                        resolvedPins.append(.album(al))
                        resolvedIDs.append(PinnedItemIdentifier(type: .album, targetID: al.id))
                    }
                }
            }
        }
        self.pinnedItemsCache = resolvedPins
        self.pinnedItemIDs = resolvedIDs
        self.pinnedAlbumIDs = Set(resolvedIDs.filter { $0.type == .album }.map { $0.targetID })
        savePins()
    }

    /// When album IDs change (regrouping, server-organization migration), pins and recents that pointed at a
    /// vanished album follow its tracks to the album that now holds them (old ID -> new ID via track IDs).
    private func remapAlbumReferences(previousAlbumsByID: [String: Album]) {
        guard !previousAlbumsByID.isEmpty else { return }
        var albumIDByTrackID: [UUID: String]?
        var mapping: [String: String] = [:]
        func newID(for oldID: String) -> String? {
            if albumsByID[oldID] != nil { return oldID }
            if let cached = mapping[oldID] { return cached }
            guard let old = previousAlbumsByID[oldID] else { return nil }
            if albumIDByTrackID == nil {
                var index: [UUID: String] = [:]
                index.reserveCapacity(tracks.count)
                for album in albums {
                    for track in album.tracks where index[track.id] == nil { index[track.id] = album.id }
                }
                albumIDByTrackID = index
            }
            var votes: [String: Int] = [:]
            for track in old.tracks {
                if let id = albumIDByTrackID?[track.id] { votes[id, default: 0] += 1 }
            }
            guard let best = votes.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) })?.key else { return nil }
            mapping[oldID] = best
            return best
        }
        func remapPins(_ pins: [PinnedItemIdentifier]) -> [PinnedItemIdentifier] {
            var seen = Set<String>()
            return pins.compactMap { pin in
                guard pin.type == .album, let mapped = newID(for: pin.targetID), mapped != pin.targetID else {
                    return seen.insert(pin.id).inserted ? pin : nil
                }
                let remapped = PinnedItemIdentifier(type: .album, targetID: mapped)
                return seen.insert(remapped.id).inserted ? remapped : nil
            }
        }
        func remapRecents(_ ids: [String]) -> [String] {
            var seen = Set<String>()
            return ids.compactMap { id in
                let mapped = newID(for: id) ?? id
                return seen.insert(mapped).inserted ? mapped : nil
            }
        }

        let newPins = remapPins(pinnedItemIDs)
        let newRecents = remapRecents(recentAlbumIDs)
        guard !mapping.isEmpty else { return }
        pinnedItemIDs = newPins
        recentAlbumIDs = newRecents
        // The inactive organization mode keeps its own pins/recents; remap those too.
        for method in LibraryScanMethod.allCases where method != settings.libraryScanMethod {
            var state = organizationModesContainer.state(for: method)
            state.pinnedItemIDs = remapPins(state.pinnedItemIDs)
            state.recentAlbumIDs = remapRecents(state.recentAlbumIDs)
            organizationModesContainer.setState(state, for: method)
        }
        saveOrganizationModes()
        AppLogger.library.info("Remapped \(mapping.count) pinned/recent album IDs after regrouping.")
    }

    /// Recomputes `serverRescanRecommended` off the main thread. No network access.
    private func refreshRescanRecommendations(tracks: [Track]) {
        let serverIDs = Set(settings.serverSources.map(\.id))
        rescanCheckGeneration &+= 1
        let generation = rescanCheckGeneration
        guard !serverIDs.isEmpty else {
            if !serverRescanRecommended.isEmpty { serverRescanRecommended = [] }
            return
        }
        Task { [weak self] in
            let outdated = await Task.detached(priority: .utility) { () -> Set<UUID> in
                var result = Set<UUID>()
                for track in tracks {
                    guard let folderID = track.folderID, serverIDs.contains(folderID), !result.contains(folderID) else { continue }
                    if track.serverCredits?.isOutdated ?? true { result.insert(folderID) }
                }
                return result
            }.value
            guard let self, generation == self.rescanCheckGeneration else { return }
            if self.serverRescanRecommended != outdated { self.serverRescanRecommended = outdated }
        }
    }

    /// Atomically applies an immutable LibraryState emitted by LibraryRepository on MainActor.
    public func applyLoadedLibraryState(_ state: LibraryState) {
        let previousAlbumsByID = self.albumsByID
        // One-time, low-priority header-only read of release-type tags for local files scanned before tags were captured.
        LocalReleaseTagStore.shared.backfillIfNeeded(tracks: state.tracks)
        self.tracks = state.tracks
        refreshRescanRecommendations(tracks: state.tracks)
        self.tracksByID = state.tracksByID

        let effectiveAlbums: [Album]
        let effectiveAlbumsByID: [String: Album]
        let effectiveArtists: [Artist]
        let effectiveLookup: [String: Artist]

        if !settings.albumMergeGroups.isEmpty {
            let base = AlbumsAndArtistsResult(
                tracks: state.tracks,
                albums: state.albums,
                artists: state.artists,
                artistLookupIndex: state.artistLookupIndex
            )
            let merged = Self.applyAlbumMergeGroups(
                settings.albumMergeGroups,
                to: base,
                joinedArtists: settings.joinedArtists
            )
            effectiveAlbums = merged.albums
            var byID: [String: Album] = [:]
            byID.reserveCapacity(merged.albums.count)
            for a in merged.albums { byID[a.id] = a }
            effectiveAlbumsByID = byID
            effectiveArtists = merged.artists
            effectiveLookup = merged.artistLookupIndex
        } else {
            effectiveAlbums = state.albums
            effectiveAlbumsByID = state.albumsByID
            effectiveArtists = state.artists
            effectiveLookup = state.artistLookupIndex
        }

        self.albums = effectiveAlbums
        self.albumsByID = effectiveAlbumsByID
        self.artists = effectiveArtists
        self.artistLookupIndex = effectiveLookup
        self.cachedActiveTracks = state.tracks

        var byKey: [String: [Album]] = [:]
        byKey.reserveCapacity(effectiveAlbums.count)
        for album in effectiveAlbums {
            byKey[album.identityKey, default: []].append(album)
        }
        self.albumsByIdentityKey = byKey

        self.invalidateSortedCaches()
        self.prewarmTrackSort()
        self.isInitialLoading = false

        self.reconcileRecentAndPinnedItems(previousAlbumsByID: previousAlbumsByID)

        let searchCtx = SearchContext(
            tracksByID: state.tracksByID,
            albumsByID: effectiveAlbumsByID,
            artists: effectiveArtists,
            artistLookupIndex: effectiveLookup,
            playlists: self.playlists,
            joinedArtists: self.settings.joinedArtists
        )
        SearchEngine.shared.updateIndex(searchEntries: state.searchEntries, playlists: self.playlists, context: searchCtx)
        self.reextractLocalMetadataIfNeeded()
    }

    /// One-time background re-extraction of accessible local audio files under upgraded metadata rules (revision 2).
    private func reextractLocalMetadataIfNeeded() {
        guard settings.localMetadataExtractionVersion < 2 else { return }
        guard !settings.linkedFolders.isEmpty else {
            settings.localMetadataExtractionVersion = 2
            saveSettings()
            return
        }

        let localAccessibleTracks = self.tracks.filter { !$0.isJellyfinItem && $0.metadataSource != .server && CloudFileAvailability.isLocal(url: $0.url) }
        guard !localAccessibleTracks.isEmpty else {
            settings.localMetadataExtractionVersion = 2
            saveSettings()
            return
        }

        let loadedGood = self.verifiedGoodDiffs
        let loadedMetaCache = self.downloadedMetadataCache

        Task.detached(priority: .utility) { [weak self] in
            var updatedTracks: [Track] = []
            updatedTracks.reserveCapacity(min(localAccessibleTracks.count, 20_000))

            for track in localAccessibleTracks {
                guard FileManager.default.fileExists(atPath: track.url.path) else { continue }
                if let newMeta = FastAudioMetadataReader.readMetadata(from: track.url) {
                    let newArtist = newMeta.artist?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let newAlbumArtist = newMeta.albumArtist?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let newAlbum = newMeta.album?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let newTitle = newMeta.title?.trimmingCharacters(in: .whitespacesAndNewlines)

                    var changed = false
                    var t = track
                    if let a = newArtist, !a.isEmpty, a != track.artist {
                        t = t.withArtist(a)
                        changed = true
                    }
                    if let aa = newAlbumArtist, !aa.isEmpty, aa != track.albumArtist {
                        t = t.withAlbumArtist(aa)
                        changed = true
                    }
                    if let alb = newAlbum, !alb.isEmpty, alb != track.album {
                        t = t.withAlbum(alb)
                        changed = true
                    }
                    if let tit = newTitle, !tit.isEmpty, tit != track.title {
                        t = t.withUpdatedTags(
                            title: tit,
                            artist: t.artist,
                            album: t.album,
                            albumArtist: t.albumArtist,
                            composer: t.composer,
                            performer: t.performer,
                            genre: t.genre,
                            year: t.year,
                            trackNumber: t.trackNumber,
                            totalTracks: t.totalTracks,
                            discNumber: t.discNumber,
                            discTotal: t.discTotal
                        )
                        changed = true
                    }
                    if changed {
                        updatedTracks.append(t)
                    }
                }
            }

            await MainActor.run {
                guard let self = self else { return }
                self.settings.localMetadataExtractionVersion = 2
                self.saveSettings()

                if !updatedTracks.isEmpty {
                    Task {
                        let newState = await LibraryRepository.shared.applyChangeSet(
                            upserted: updatedTracks,
                            removedIDs: [],
                            settings: self.settings,
                            verifiedGoodDiffs: loadedGood,
                            downloadedMetadataCache: loadedMetaCache
                        )
                        self.applyLoadedLibraryState(newState)
                        self.saveLibrary()
                        AppLogger.library.info("Re-extracted local metadata for \(updatedTracks.count) tracks to revision 2.")
                    }
                }
            }
        }
    }

    /// Fast O(1) indexed lookup for a track by its UUID.
    public func track(forID id: UUID) -> Track? {
        tracksByID[id]
    }

    /// Fast O(1) indexed lookup for an album by its stable ID.
    /// Prefers the Library-view version (current source selection), falling back to the full library entity.
    public func album(forID id: String) -> Album? {
        if let direct = libraryView?.albumsByID[id] ?? albumsByID[id] {
            return direct
        }
        if let group = settings.albumMergeGroups.first(where: { $0.memberIDs.contains(id) }) {
            return libraryView?.albumsByID[group.primaryID] ?? albumsByID[group.primaryID]
        }
        return nil
    }

    /// Albums that share punctuation-preserving artist+title identity (distinct ids are all returned).
    public func albumsSharingIdentityKey(_ key: String) -> [Album] {
        albumsByIdentityKey[key] ?? []
    }

    /// Preferred single album for an identity key: most tracks, then stable id.
    public func preferredAlbum(forIdentityKey key: String) -> Album? {
        let matches = albumsSharingIdentityKey(key)
        return matches.max(by: { lhs, rhs in
            if lhs.tracks.count != rhs.tracks.count { return lhs.tracks.count < rhs.tracks.count }
            return lhs.id < rhs.id
        })
    }

    /// Legacy fuzzy-normalized lookup — maps through identity keys when possible; never hides sibling albums.
    public func album(normalizedArtist: String, normalizedTitle: String) -> Album? {
        // Callers that still pass FuzzyMatcher keys: prefer exact identity match among live albums.
        let matches = albums.filter {
            $0.normalizedArtist == normalizedArtist && $0.normalizedTitle == normalizedTitle
        }
        if let best = matches.max(by: { $0.tracks.count < $1.tracks.count }) { return best }
        return preferredAlbum(forIdentityKey: "\(ServerCredits.nameKey(normalizedArtist))|\(ServerCredits.nameKey(normalizedTitle))")
    }

    /// Invalidates all cached sorted collections
    public func invalidateSortedCaches() {
        cachedSortedTracks = nil
        cachedSortedAlbums = nil
        cachedSortedArtists = nil
        cachedSortedPlaylists = nil
        cachedActiveTracks = nil
        cachedActiveAlbums = nil
        cachedActiveArtists = nil
        cachedFilteredTracksKey = nil
        cachedFilteredTracksResult = nil
        cachedFilteredAlbumsKey = nil
        cachedFilteredAlbumsResult = nil
        cachedFilteredArtistsKey = nil
        cachedFilteredArtistsResult = nil
        cachedFilteredPlaylistsKey = nil
        cachedFilteredPlaylistsResult = nil
    }

    // MARK: - File Paths & Persistence Coordination

    @ObservationIgnored private var saveLibraryDebounceTask: Task<Void, Never>? = nil
    @ObservationIgnored private var savePlayCountsDebounceTask: Task<Void, Never>? = nil
    @ObservationIgnored private var warmSearchIndexDebounceTask: Task<Void, Never>? = nil
    @ObservationIgnored private var searchDeltaDebounceTask: Task<Void, Never>? = nil
    @ObservationIgnored private var pendingDeltaInsertedTracks: [UUID: Track] = [:]
    @ObservationIgnored private var pendingDeltaRemovedTrackIDs: Set<UUID> = []
    @ObservationIgnored private var pendingDeltaUpdatedTracks: [UUID: Track] = [:]
    @ObservationIgnored private var pendingDeltaAlbums: [Album]? = nil
    @ObservationIgnored private var pendingDeltaArtists: [Artist]? = nil
    @ObservationIgnored private var pendingDeltaPlaylists: [Playlist]? = nil
    @ObservationIgnored private var fileGenerations: [URL: Int] = [:]

    private func bumpGeneration(for url: URL) -> Int {
        let next = (fileGenerations[url] ?? 0) + 1
        fileGenerations[url] = next
        return next
    }

    public var organizationModesContainer = OrganizationModesContainer()

    // File manager
    private let fileManager = FileManager.default
    // File system location for storage directory url
    public let storageDirectoryURL: URL

    // Initialize with configured properties
    /// Reconnects server sources after network changes (see `handleNetworkChange`).
    private let serverNetworkMonitor = ServerNetworkMonitor()

    public init() {
        // App support
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        self.storageDirectoryURL = appSupport.appendingPathComponent("MusicPlayerData", isDirectory: true)

        LibraryStore.shared = self
        serverNetworkMonitor.start { [weak self] in self?.handleNetworkChange() }

        if !fileManager.fileExists(atPath: storageDirectoryURL.path) {
            try? fileManager.createDirectory(at: storageDirectoryURL, withIntermediateDirectories: true)
        }

        // Wire bookmark stale updates
        SecurityScopedBookmark.shared.onBookmarkUpdated = { [weak self] folderID, newBookmarkData in
            guard let self = self else { return }
            if let idx = self.settings.linkedFolders.firstIndex(where: { $0.id == folderID }) {
                self.settings.linkedFolders[idx].bookmarkData = newBookmarkData
                self.saveSettings()
                AppLogger.storage.info("Updated stale bookmark for folder: \(folderID)")
            }
        }

        // 1. Instant sync load of lightweight preferences for immediate frame 1 paint
        loadLightweightPreferences()
        // Hidden items list (Settings > Sources > HIDDEN) loads off the main thread so launch is not slowed
        loadHiddenItemsInBackground()

        // Offload security-scoped bookmark resolution and server pre-warming to background task so main thread/init is zero latency
        let folders = self.settings.linkedFolders
        let serverSources = self.settings.serverSources
        Task.detached(priority: .userInitiated) {
            _ = SecurityScopedBookmark.shared.resolveAndAccessBookmark()
            SecurityScopedBookmark.shared.resolveAndAccessAllBookmarks(folders: folders)
            ServerCredentialStore.warm(serverSources)
        }

        // Wire remote artwork loader for Jellyfin images
        ArtworkCacheService.remoteArtworkLoader = { key, size in
            await ServerArtworkRegistry.shared.fetchArtworkData(for: key, size: size)
        }

        // Offline shows downloaded server tracks, so a finished or deleted download refreshes the view.
        NotificationCenter.default.addObserver(forName: OfflineMode.downloadedTracksChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, OfflineMode.isEnabled else { return }
                self.offlineRevision &+= 1
                self.libraryContentChanged()
            }
        }

        NotificationCenter.default.addObserver(forName: .hideTrackRequested, object: nil, queue: .main) { [weak self] note in
            guard let track = note.userInfo?["track"] as? Track else { return }
            self?.hideTrack(track)
        }

        // 2. Load cached library data asynchronously off main thread at maximum speed
        loadPersistedStateAsync()
    }

    // MARK: - Computed Filtered Collections

    /// Returns resolved user-pinned albums and playlists in their customized display order.
    public var pinnedItems: [PinnedItem] {
        if isOfflineFiltering {
            return pinnedItemIDs.compactMap { identifier in
                switch identifier.type {
                case .playlist:
                    guard let plID = UUID(uuidString: identifier.targetID),
                          let pl = playlists.first(where: { $0.id == plID }) else { return nil }
                    return .playlist(pl)
                case .album:
                    return viewAlbum(forID: identifier.targetID).map { .album($0) }
                }
            }
        }
        if !pinnedItemsCache.isEmpty {
            return pinnedItemsCache
        }
        var results: [PinnedItem] = []
        for identifier in pinnedItemIDs {
            switch identifier.type {
            case .playlist:
                if let plID = UUID(uuidString: identifier.targetID),
                   let pl = playlists.first(where: { $0.id == plID }) {
                    results.append(.playlist(pl))
                }
            case .album:
                if let al = albumsByID[identifier.targetID] {
                    results.append(.album(al))
                }
            }
        }
        return results
    }

    public var pinnedPlaylists: [Playlist] {
        playlists.filter { $0.isPinned }
    }

    /// Tracks shown in the Library for the current source selection (enabled sources, duplicates resolved).
    public var activeTracks: [Track] {
        libraryView?.tracks ?? tracks
    }

    /// Albums shown in the Library for the current source selection.
    public var activeAlbums: [Album] {
        libraryView?.albums ?? albums
    }

    /// Artists shown in the Library for the current source selection.
    public var activeArtists: [Artist] {
        libraryView?.artists ?? artists
    }

    public var filteredTracks: [Track] {
        _ = libraryViewRevision
        let cleanQuery = FuzzyMatcher.normalize(searchQuery)
        if cleanQuery.isEmpty || !searchModel.isQueryActive {
            _ = sortedTracksVersion
            if let cached = cachedSortedTracks {
                return cached
            }
            let sourceList = trackSortSource()
            // Never sort on the main thread inside a getter that SwiftUI bodies read: sort in the
            // background and show the previous (or unsorted) list until the result lands.
            scheduleBackgroundTrackSort(sourceList)
            if let previous = lastSortedTracks, previous.count == sourceList.count {
                return previous
            }
            return sourceList
        }

        let hiddenTrackIDs: Set<UUID>
        if settings.autoHideDuplicates && !duplicateGroups.isEmpty {
            hiddenTrackIDs = Set(duplicateGroups.flatMap { $0.duplicateCandidates.map { $0.track.id } })
        } else {
            hiddenTrackIDs = []
        }

        var result: [Track] = []
        let trackIDs = searchModel.flatResults.trackIDs
        result.reserveCapacity(trackIDs.count)
        let view = libraryView
        for id in trackIDs {
            if !hiddenTrackIDs.isEmpty && hiddenTrackIDs.contains(id) { continue }
            if let view, !view.isVisible(id) { continue }
            if let track = tracksByID[id] {
                result.append(track)
            }
        }
        return result
    }

    /// Standardized, high-performance album search scoring title, artist, and track titles.
    public func searchAlbums(query: String) -> [Album] {
        guard SearchNormalizer.meetsMinimumLength(query) else { return activeAlbums }
        let cleanQuery = SearchEngine.normalizeQuery(query)
        guard !cleanQuery.isEmpty else { return activeAlbums }

        if cleanQuery == SearchEngine.normalizeQuery(searchQuery) && searchModel.isQueryActive {
            return filteredAlbums
        }

        let flat = SearchEngine.shared.searchFlat(
            query: query,
            maxTrackResults: 0,
            maxAlbumResults: 100,
            maxArtistResults: 0,
            maxPlaylistResults: 0
        )
        var result: [Album] = []
        result.reserveCapacity(flat.albumIDs.count)
        for id in flat.albumIDs {
            if let album = viewAlbum(forID: id) {
                result.append(album)
            }
        }
        return result
    }

    /// Sorted albums ignoring the Library search drawer (Home carousels / standalone pages).
    public var sortedAlbumsForBrowsing: [Album] {
        _ = libraryViewRevision
        if let cached = cachedSortedAlbums { return cached }
        let sorted = sortAlbums(activeAlbums, by: albumSortOption, isReversed: isAlbumSortReversed)
        cachedSortedAlbums = sorted
        return sorted
    }

    /// Sorted artists ignoring the Library search drawer (Home carousels / standalone pages).
    public var sortedArtistsForBrowsing: [Artist] {
        _ = libraryViewRevision
        if let cached = cachedSortedArtists { return cached }
        let sorted = sortArtists(activeArtists, by: artistSortOption, isReversed: isArtistSortReversed)
        cachedSortedArtists = sorted
        return sorted
    }

    /// Sorted playlists ignoring the Library search drawer (Home carousels / standalone pages).
    public var sortedPlaylistsForBrowsing: [Playlist] {
        if let cached = cachedSortedPlaylists { return cached }
        let sorted = sortPlaylists(playlists, by: playlistSortOption, isReversed: isPlaylistSortReversed)
        cachedSortedPlaylists = sorted
        return sorted
    }

    /// Sorted tracks ignoring the Library search drawer (Home carousels / standalone pages).
    public var sortedTracksForBrowsing: [Track] {
        _ = libraryViewRevision
        _ = sortedTracksVersion
        if let cached = cachedSortedTracks { return cached }
        let sourceList = trackSortSource()
        scheduleBackgroundTrackSort(sourceList)
        if let previous = lastSortedTracks, previous.count == sourceList.count {
            return previous
        }
        return sourceList
    }

    public var filteredAlbums: [Album] {
        _ = libraryViewRevision
        let trimmed = searchQuery.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || !searchModel.isQueryActive {
            if let cached = cachedSortedAlbums {
                return cached
            }
            let sorted = sortAlbums(activeAlbums, by: albumSortOption, isReversed: isAlbumSortReversed)
            cachedSortedAlbums = sorted
            return sorted
        }

        var result: [Album] = []
        let albumIDs = searchModel.flatResults.albumIDs
        result.reserveCapacity(albumIDs.count)
        for id in albumIDs {
            if let album = viewAlbum(forID: id) {
                result.append(album)
            }
        }
        return result
    }

    public var filteredArtists: [Artist] {
        _ = libraryViewRevision
        let cleanQuery = FuzzyMatcher.normalize(searchQuery)
        if cleanQuery.isEmpty || !searchModel.isQueryActive {
            if let cached = cachedSortedArtists {
                return cached
            }
            let sorted = sortArtists(activeArtists, by: artistSortOption, isReversed: isArtistSortReversed)
            cachedSortedArtists = sorted
            return sorted
        }

        var result: [Artist] = []
        let artistIDs = searchModel.flatResults.artistIDs
        result.reserveCapacity(artistIDs.count)
        for id in artistIDs {
            if let artist = viewArtist(forID: id) {
                result.append(artist)
            }
        }
        return result
    }

    public var filteredPlaylists: [Playlist] {
        let cleanQuery = FuzzyMatcher.normalize(searchQuery)
        if cleanQuery.isEmpty || !searchModel.isQueryActive {
            if let cached = cachedSortedPlaylists {
                return cached
            }
            let sorted = sortPlaylists(playlists, by: playlistSortOption, isReversed: isPlaylistSortReversed)
            cachedSortedPlaylists = sorted
            return sorted
        }

        var result: [Playlist] = []
        let playlistIDs = searchModel.flatResults.playlistIDs
        if !playlistIDs.isEmpty {
            let pMap = Dictionary(playlists.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            result.reserveCapacity(playlistIDs.count)
            for id in playlistIDs {
                if let pl = pMap[id] {
                    result.append(pl)
                }
            }
        }
        return result
    }

    public var totalLibraryDuration: TimeInterval {
        tracks.reduce(0) { $0 + $1.duration }
    }

    public var totalLibraryDiskBytes: Int64 {
        tracks.reduce(0) { $0 + ($1.fileInfo?.fileSizeBytes ?? 0) }
    }

    public var totalDuplicateSavingsBytes: Int64 {
        visibleDuplicateGroups.reduce(0) { $0 + $1.potentialSavedBytes }
    }

    public var totalDuplicateTracksCount: Int {
        visibleDuplicateGroups.reduce(0) { $0 + $1.duplicateCandidates.count }
    }

    public var tracksMissingArtworkCount: Int {
        tracks.filter { $0.artworkKey?.isEmpty != false }.count
    }

    public var tracksMissingMetadataCount: Int {
        tracks.filter { $0.year == nil || $0.trackNumber == nil || $0.artworkKey == nil }.count
    }

    // MARK: - Direct Collection Lookups

    /// Finds the album for a playing track: exact track ID membership first, then server album id, then title + album artist (punctuation-safe).
    public func findAlbum(for track: Track) -> Album? {
        if let direct = activeAlbums.first(where: { $0.tracks.contains(where: { $0.id == track.id }) }) ??
                        albums.first(where: { $0.tracks.contains(where: { $0.id == track.id }) }) {
            return album(forID: direct.id) ?? direct
        }
        if let albumID = track.jellyfinAlbumId, !albumID.isEmpty {
            if let match = albums.first(where: { album in
                if let gk = album.groupKey, gk == "srv_" + albumID || gk.contains(albumID) { return true }
                return album.tracks.contains(where: { $0.jellyfinAlbumId == albumID })
            }) {
                return album(forID: match.id) ?? match
            }
        }
        let artistHint = track.albumArtist?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hint = (artistHint?.isEmpty == false) ? artistHint : track.artist
        return findAlbum(title: track.album, artist: hint)
    }

    /// Finds an Album matching the specified title and optional artist name.
    public func findAlbum(title: String, artist: String? = nil) -> Album? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }

        // Punctuation-preserving identity index (keeps "?"). Prefer the fullest album among siblings.
        if let artist = artist, !artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let key = "\(ServerCredits.nameKey(artist))|\(ServerCredits.nameKey(cleanTitle))"
            if let indexed = preferredAlbum(forIdentityKey: key) {
                return album(forID: indexed.id) ?? indexed
            }
            // Also try album-artist style keys against each album's own identity (display artist may differ).
            let titleKey = ServerCredits.nameKey(cleanTitle)
            let artistKey = ServerCredits.nameKey(artist)
            let siblings = albums.filter {
                $0.identityTitleKey == titleKey && (
                    $0.identityArtistKey == artistKey ||
                    $0.isLeadOrCollaborativeAlbum(for: artist, joinedArtists: settings.joinedArtists)
                )
            }
            if let best = siblings.max(by: { $0.tracks.count < $1.tracks.count }) {
                return album(forID: best.id) ?? best
            }
        }

        // Fast O(1) indexed check by ID
        if let directID = albumsByID[cleanTitle] {
            return directID
        }

        if let direct = albums.first(where: {
            guard $0.title.localizedCaseInsensitiveCompare(cleanTitle) == .orderedSame else { return false }
            if let artist {
                return $0.artist.localizedCaseInsensitiveCompare(artist) == .orderedSame ||
                       $0.isLeadOrCollaborativeAlbum(for: artist, joinedArtists: settings.joinedArtists)
            }
            return true
        }) {
            return album(forID: direct.id) ?? direct
        }
        if let fallback = albums.first(where: { $0.title.localizedCaseInsensitiveCompare(cleanTitle) == .orderedSame }) {
            return album(forID: fallback.id) ?? fallback
        }
        // Norm query
        let normQuery = normalizeAlbumTitleForClustering(cleanTitle)
        if let normMatch = albums.first(where: { normalizeAlbumTitleForClustering($0.title) == normQuery }) {
            return album(forID: normMatch.id) ?? normMatch
        }
        // Synthesize album from matching tracks if not indexed in albums collection
        let matchingTracks = tracks.filter {
            $0.album.localizedCaseInsensitiveCompare(cleanTitle) == .orderedSame ||
            normalizeAlbumTitleForClustering($0.album) == normQuery
        }
        guard !matchingTracks.isEmpty else { return nil }
        return Album(
            title: cleanTitle,
            artist: artist ?? matchingTracks.first?.artist ?? "Unknown Artist",
            artworkKey: matchingTracks.first?.artworkKey,
            tracks: matchingTracks
        )
    }

    /// Finds an Artist matching the specified name (exact or individual parsed artist match) with O(1) indexed lookup.
    public func findArtist(name: String) -> Artist? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !ArtistParser.isGenericArtistName(trimmedName) else { return nil }
        let canonicalKey = ArtistParser.canonicalArtistKey(trimmedName)
        let lowerKey = trimmedName.lowercased()
        guard !canonicalKey.isEmpty else { return nil }

        if let visible = libraryView?.artistsByID[canonicalKey] {
            return visible
        }

        // Fast O(1) cache/index lookup
        if let cached = artistLookupIndex[canonicalKey] ?? artistLookupIndex[lowerKey] {
            return cached
        }

        // Direct matching in artists array
        if let direct = artists.first(where: {
            $0.id == canonicalKey ||
            $0.name.localizedCaseInsensitiveCompare(trimmedName) == .orderedSame ||
            ArtistParser.canonicalArtistKey($0.name) == canonicalKey
        }) {
            artistLookupIndex[canonicalKey] = direct
            return direct
        }

        // Match tracks containing this artist in all metadata (direct or featured in title)
        let matchingTracks = tracks.filter { track in
            let trackRawArtist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            let trackCanonical = ArtistParser.canonicalArtistKey(trackRawArtist)
            let albumRawArtist = track.albumArtist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let albumCanonical = ArtistParser.canonicalArtistKey(albumRawArtist)

            // If this track belongs to a joined artist, only match if trimmedName is that joined artist
            var matchedJoined: String? = nil
            for joined in settings.joinedArtists {
                let joinedCanonical = ArtistParser.canonicalArtistKey(joined)
                if trackCanonical == joinedCanonical || albumCanonical == joinedCanonical {
                    matchedJoined = joined
                    break
                }
                let joinedParts = ArtistParser.parseArtists(from: joined).map { ArtistParser.canonicalArtistKey($0) }
                if joinedParts.count > 1 {
                    let trackParts = ArtistParser.parseArtists(from: trackRawArtist).map { ArtistParser.canonicalArtistKey($0) }
                    let albumParts = ArtistParser.parseArtists(from: albumRawArtist).map { ArtistParser.canonicalArtistKey($0) }
                    if Set(joinedParts).isSubset(of: Set(trackParts)) || (!albumParts.isEmpty && Set(joinedParts).isSubset(of: Set(albumParts))) {
                        matchedJoined = joined
                        break
                    }
                }
            }

            if let joined = matchedJoined {
                return ArtistParser.canonicalArtistKey(joined) == canonicalKey
            }

            let all = ArtistParser.allArtists(forTitle: track.title, artist: track.artist, albumArtist: track.albumArtist)
            return all.contains {
                $0.localizedCaseInsensitiveCompare(trimmedName) == .orderedSame ||
                ArtistParser.canonicalArtistKey($0) == canonicalKey
            }
        }

        if !matchingTracks.isEmpty {
            let matchingTrackIDs = Set(matchingTracks.map { $0.id })
            let matchingAlbums = albums.filter { album in
                album.tracks.contains { matchingTrackIDs.contains($0.id) }
            }
            let synthesized = Artist(name: trimmedName, albums: matchingAlbums, tracks: matchingTracks, joinedArtists: settings.joinedArtists)
            artistLookupIndex[canonicalKey] = synthesized
            return synthesized
        }
        return nil
    }

    /// Finds an unambiguous Artist matching the specified name within the source context of a given track (local vs specific server source).
    public func findUnambiguousFeaturedArtist(name: String, forTrack track: Track) -> Artist? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !ArtistParser.isGenericArtistName(trimmedName) else { return nil }
        let canonicalKey = ArtistParser.canonicalArtistKey(trimmedName)
        guard !canonicalKey.isEmpty else { return nil }

        // Filter known library artists that match this name
        let matchingCandidates: [Artist] = artists.filter { artist in
            artist.id == canonicalKey ||
            artist.name.localizedCaseInsensitiveCompare(trimmedName) == .orderedSame ||
            ArtistParser.canonicalArtistKey(artist.name) == canonicalKey
        }

        guard !matchingCandidates.isEmpty else { return nil }

        // Source context constraint:
        // If track is a server track, candidate must have tracks from that same server.
        // If track is a local track, candidate must have local tracks.
        let sourceFiltered: [Artist]
        if track.isJellyfinItem || track.metadataSource == .server {
            sourceFiltered = matchingCandidates.filter { candidate in
                candidate.tracks.contains { cTrack in
                    (cTrack.isJellyfinItem || cTrack.metadataSource == .server) &&
                    (cTrack.folderID == track.folderID || track.folderID == nil)
                }
            }
        } else {
            sourceFiltered = matchingCandidates.filter { candidate in
                candidate.tracks.contains { !($0.isJellyfinItem || $0.metadataSource == .server) }
            }
        }

        // Must be unambiguous (exactly 1 match)
        guard sourceFiltered.count == 1 else { return nil }
        return sourceFiltered.first
    }

    // MARK: - Directory Linking & Scanning

    /// Returns the linked folder entity that owns this track, if matched.
    public func folder(for track: Track) -> LinkedFolder? {
        if track.isJellyfinItem || track.metadataSource == .server {
            return nil
        }
        if let folderID = track.folderID, let match = settings.linkedFolders.first(where: { $0.id == folderID }) {
            return match
        }
        if settings.linkedFolders.count == 1 && settings.serverSources.isEmpty {
            return settings.linkedFolders.first
        }
        let trackCanonical = track.url.resolvingSymlinksInPath().standardizedFileURL.path
        for f in settings.linkedFolders {
            if let p = f.path {
                let canonicalPath = URL(fileURLWithPath: p).resolvingSymlinksInPath().standardizedFileURL.path
                if trackCanonical.hasPrefix(canonicalPath) || track.url.path.hasPrefix(p) {
                    return f
                }
            }
            if let fURL = SecurityScopedBookmark.shared.url(for: f.id) {
                let fCanonical = fURL.resolvingSymlinksInPath().standardizedFileURL.path
                if trackCanonical.hasPrefix(fCanonical) || track.url.standardizedFileURL.path.hasPrefix(fURL.standardizedFileURL.path) {
                    return f
                }
            }
        }
        return nil
    }

    /// Checks whether a linked folder is currently enabled for display in the Library tabs.
    public func isFolderEnabled(_ folderID: UUID) -> Bool {
        !settings.disabledFolderIDs.contains(folderID)
    }

    /// Total number of linked sources (local folders + media servers).
    public var totalSourceCount: Int {
        settings.linkedFolders.count + settings.serverSources.count
    }

    /// With only one source it is always enabled: re-enables it and drops disabled IDs of removed sources.
    /// Returns true if anything changed. Fixes a lone source getting stuck disabled after another source is removed.
    @discardableResult
    func enforceSoleSourceEnabled(rebuild: Bool = true) -> Bool {
        let validIDs = Set(settings.linkedFolders.map(\.id)).union(settings.serverSources.map(\.id))
        var cleaned = settings.disabledFolderIDs.intersection(validIDs)
        if totalSourceCount == 1 { cleaned = [] }
        guard cleaned != settings.disabledFolderIDs else { return false }
        settings.disabledFolderIDs = cleaned
        saveSettings()
        if rebuild {
            invalidateSortedCaches()
            scheduleLibraryViewRebuild()
        }
        return true
    }

    /// Toggles the enabled state of a linked folder for Library views.
    public func toggleFolderEnabled(_ folderID: UUID) {
        // A lone source can't be disabled
        guard totalSourceCount > 1 else { return }
        if settings.disabledFolderIDs.contains(folderID) {
            settings.disabledFolderIDs.remove(folderID)
        } else {
            settings.disabledFolderIDs.insert(folderID)
        }
        saveSettings()
        invalidateSortedCaches()
        scheduleLibraryViewRebuild()
    }

    /// Determines if a track belongs to an enabled folder.
    public func isTrackFromEnabledFolder(_ track: Track) -> Bool {
        guard !settings.disabledFolderIDs.isEmpty else { return true }
        if let fID = track.folderID {
            return !settings.disabledFolderIDs.contains(fID)
        }
        if let f = folder(for: track) {
            return !settings.disabledFolderIDs.contains(f.id)
        }
        return true
    }

    /// Determines if a track should be excluded from tag enrichment sheets and scans.
    public func isTrackExcludedFromTagEnrichment(_ track: Track) -> Bool {
        // Online / media server tracks are strictly excluded from local tag enrichment & duplicates
        if track.isJellyfinItem || track.metadataSource == .server {
            return true
        }
        guard hasExcludedFolders else { return false }
        guard let f = folder(for: track) else { return false }
        return f.isExcludedFromTagEnrichment
    }

    /// Toggles the tag enrichment exclusion flag for a specific linked folder.
    public func toggleTagEnrichmentExclusion(for folderID: UUID) {
        guard let index = settings.linkedFolders.firstIndex(where: { $0.id == folderID }) else { return }
        settings.linkedFolders[index].isExcludedFromTagEnrichment.toggle()
        saveSettings()
    }

    public typealias FolderStats = MusicPlayer.FolderStats
    @ObservationIgnored private var cachedFolderStats: [UUID: FolderStats] = [:]

    /// Track count for an individual linked folder (O(1) indexed).
    public func trackCount(for folder: LinkedFolder) -> Int {
        if settings.linkedFolders.count <= 1 && settings.serverSources.isEmpty {
            return tracks.count
        }
        if let stats = cachedFolderStats[folder.id] {
            return stats.trackCount
        }
        if !isInitialLoading {
            rebuildFolderStats()
            return cachedFolderStats[folder.id]?.trackCount ?? 0
        }
        return 0
    }

    /// Album count for an individual linked folder (O(1) indexed).
    public func albumCount(for folder: LinkedFolder) -> Int {
        if settings.linkedFolders.count <= 1 && settings.serverSources.isEmpty {
            return albums.count
        }
        if let stats = cachedFolderStats[folder.id] {
            return stats.albumCount
        }
        if !isInitialLoading {
            rebuildFolderStats()
            return cachedFolderStats[folder.id]?.albumCount ?? 0
        }
        return 0
    }

    /// Artist count for an individual linked folder (O(1) indexed).
    public func artistCount(for folder: LinkedFolder) -> Int {
        if settings.linkedFolders.count <= 1 && settings.serverSources.isEmpty {
            return artists.count
        }
        if let stats = cachedFolderStats[folder.id] {
            return stats.artistCount
        }
        if !isInitialLoading {
            rebuildFolderStats()
            return cachedFolderStats[folder.id]?.artistCount ?? 0
        }
        return 0
    }

    /// Track count for a Jellyfin server (O(1) indexed).
    public func trackCount(for server: ServerSourceLink) -> Int {
        if let stats = cachedFolderStats[server.id] {
            return stats.trackCount
        }
        if !isInitialLoading {
            rebuildFolderStats()
            return cachedFolderStats[server.id]?.trackCount ?? 0
        }
        return 0
    }

    /// Album count for a Jellyfin server (O(1) indexed).
    public func albumCount(for server: ServerSourceLink) -> Int {
        if let stats = cachedFolderStats[server.id] {
            return stats.albumCount
        }
        if !isInitialLoading {
            rebuildFolderStats()
            return cachedFolderStats[server.id]?.albumCount ?? 0
        }
        return 0
    }

    /// Artist count for a Jellyfin server (O(1) indexed).
    public func artistCount(for server: ServerSourceLink) -> Int {
        if let stats = cachedFolderStats[server.id] {
            return stats.artistCount
        }
        if !isInitialLoading {
            rebuildFolderStats()
            return cachedFolderStats[server.id]?.artistCount ?? 0
        }
        return 0
    }

    /// Non-isolated folder stats calculator that runs safely in background tasks.
    nonisolated public static func computeFolderStats(
        tracks: [Track],
        linkedFolders: [LinkedFolder],
        serverSources: [ServerSourceLink] = []
    ) -> [UUID: FolderStats] {
        var statsMap: [UUID: (tracks: Int, albums: Set<String>, artists: Set<String>)] = [:]
        for folder in linkedFolders {
            statsMap[folder.id] = (0, Set<String>(), Set<String>())
        }
        for server in serverSources {
            statsMap[server.id] = (0, Set<String>(), Set<String>())
        }

        let folderLookups: [(id: UUID, path: String)] = linkedFolders.compactMap { folder in
            guard let p = folder.path else { return nil }
            return (folder.id, URL(fileURLWithPath: p).standardizedFileURL.path)
        }

        let singleFolderID = (linkedFolders.count == 1 && serverSources.isEmpty) ? linkedFolders.first?.id : nil

        for track in tracks {
            let matchedFolderID: UUID?
            if let fID = track.folderID {
                matchedFolderID = fID
            } else if !track.isJellyfinItem && track.metadataSource != .server, let sID = singleFolderID {
                matchedFolderID = sID
            } else if !track.isJellyfinItem && track.metadataSource != .server {
                let trackPath = track.url.standardizedFileURL.path
                matchedFolderID = folderLookups.first(where: { trackPath.hasPrefix($0.path) })?.id
            } else {
                matchedFolderID = nil
            }

            if let fID = matchedFolderID, var cur = statsMap[fID] {
                cur.tracks += 1
                cur.albums.insert("\(track.album.lowercased())---\(track.artist.lowercased())")
                cur.artists.insert(track.artist.lowercased())
                statsMap[fID] = cur
            }
        }

        var result: [UUID: FolderStats] = [:]
        for (fID, cur) in statsMap {
            result[fID] = FolderStats(trackCount: cur.tracks, albumCount: cur.albums.count, artistCount: cur.artists.count)
        }
        return result
    }

    /// Rebuilds cached statistics for all linked folders and servers in a single O(N) pass and persists to binary cache.
    public func rebuildFolderStats() {
        let stats = Self.computeFolderStats(
            tracks: self.tracks,
            linkedFolders: self.settings.linkedFolders,
            serverSources: self.settings.serverSources
        )
        self.cachedFolderStats = stats
        let url = self.folderStatsFileURL
        let stringKeyed = Dictionary(stats.map { ($0.key.uuidString, $0.value) }, uniquingKeysWith: { first, _ in first })
        Task.detached(priority: .utility) {
            if let json = try? JSONEncoder().encode(stringKeyed) {
                try? json.write(to: url, options: .atomic)
            }
        }
    }

    /// Adds a new music directory, creates a security bookmark, and initiates indexing for that folder.
    public func addAndScanFolder(url: URL) async {
        let folderID = UUID()
        guard let bookmark = SecurityScopedBookmark.shared.saveBookmark(for: url, folderID: folderID) else {
            AppLogger.library.error("Could not obtain security-scoped bookmark for \(url.path)")
            return
        }

        let newFolder = LinkedFolder(
            id: folderID,
            name: url.lastPathComponent,
            path: url.path,
            bookmarkData: bookmark,
            isExcludedFromTagEnrichment: false,
            dateAdded: Date()
        )

        settings.linkedFolders.append(newFolder)
        settings.linkedFolderName = settings.linkedFolders.first?.name
        saveSettings()

        await rescanSingleFolder(folder: newFolder, url: url)
    }

    /// Backwards compatibility linkAndScanFolder method.
    public func linkAndScanFolder(url: URL) async {
        await addAndScanFolder(url: url)
    }

    /// Rescans a specific linked folder by its UUID.
    public func rescanFolder(id: UUID) async {
        guard !isScanning else { return }
        guard let folder = settings.linkedFolders.first(where: { $0.id == id }) else { return }
        guard let url = SecurityScopedBookmark.shared.resolveAndAccessBookmark(folderID: folder.id, bookmarkData: folder.bookmarkData) ??
              (folder.path.map { URL(fileURLWithPath: $0) }) else {
            AppLogger.library.warning("Unable to resolve URL for folder: \(folder.name)")
            return
        }
        await rescanSingleFolder(folder: folder, url: url, forceFullScan: true)
    }

    /// Changes the target directory of an existing linked folder and rescans it.
    public func changeFolder(id: UUID, newURL: URL) async {
        guard let index = settings.linkedFolders.firstIndex(where: { $0.id == id }) else { return }
        guard let bookmark = SecurityScopedBookmark.shared.saveBookmark(for: newURL, folderID: id) else {
            AppLogger.library.error("Could not obtain security-scoped bookmark for \(newURL.path)")
            return
        }

        settings.linkedFolders[index].name = newURL.lastPathComponent
        settings.linkedFolders[index].path = newURL.path
        settings.linkedFolders[index].bookmarkData = bookmark
        settings.linkedFolderName = settings.linkedFolders.first?.name
        saveSettings()

        await rescanSingleFolder(folder: settings.linkedFolders[index], url: newURL, forceFullScan: true)
    }

    /// Purges tracks and all associated references across player queue, recent albums (LATEST PLAYS),
    /// pinned items, playlists, search history, duplicates, enrichment, play counts, and persistence.
    public func purgeTracksAndAssociatedState(removedTrackIDs: Set<UUID>) {
        guard !removedTrackIDs.isEmpty else {
            self.cachedFolderStats = Self.computeFolderStats(
                tracks: self.tracks,
                linkedFolders: self.settings.linkedFolders,
                serverSources: self.settings.serverSources
            )
            rebuildAlbumsAndArtists()
            return
        }

        // 1. AudioPlayerService: prune playing track and queue
        AudioPlayerService.shared?.pruneTracks(withIDs: removedTrackIDs)

        // 2. Core tracks removal
        self.tracks.removeAll { removedTrackIDs.contains($0.id) }
        for id in removedTrackIDs {
            self.tracksByID.removeValue(forKey: id)
        }
        self.settings.totalScannedFiles = self.tracks.count

        // 3. Playlists: prune removed tracks
        var playlistsChanged = false
        for i in 0..<self.playlists.count {
            let originalCount = self.playlists[i].trackIDs.count
            self.playlists[i].trackIDs.removeAll { removedTrackIDs.contains($0) }
            if self.playlists[i].trackIDs.count != originalCount {
                self.playlists[i].dateModified = Date()
                playlistsChanged = true
            }
        }
        if playlistsChanged {
            savePlaylists()
        }

        // 4. Recent search played tracks
        self.recentSearchPlayedTrackIDs.removeAll { removedTrackIDs.contains($0) }

        // 5. Play counts, playback positions, and overrides
        for id in removedTrackIDs {
            self.playCounts.removeValue(forKey: id)
            self.playbackPositions.removeValue(forKey: id)
            self.settings.originalAlbumArtistsByTrackID.removeValue(forKey: id.uuidString)
        }

        // 6. Enrichment and duplicates
        self.enrichmentDiffs.removeAll { removedTrackIDs.contains($0.localTrack.id) }
        self.verifiedGoodDiffs.removeAll { removedTrackIDs.contains($0.localTrack.id) }
        self.unmatchedTrackIDs.subtract(removedTrackIDs)

        var survivingGroups: [DuplicateGroup] = []
        for group in self.duplicateGroups {
            let survivingCandidates = group.candidates.filter { !removedTrackIDs.contains($0.track.id) }
            if survivingCandidates.count >= 2 {
                let primaryID = survivingCandidates.contains(where: { $0.track.id == group.selectedPrimaryTrackID })
                    ? group.selectedPrimaryTrackID
                    : survivingCandidates.first!.track.id
                survivingGroups.append(DuplicateGroup(
                    id: group.id,
                    normalizedTitle: group.normalizedTitle,
                    normalizedArtist: group.normalizedArtist,
                    candidates: survivingCandidates,
                    selectedPrimaryTrackID: primaryID
                ))
            }
        }
        self.duplicateGroups = survivingGroups
        saveDuplicates()

        // 7. Immediate pruning of recentAlbumsCache and recentAlbumIDs (LATEST PLAYS)
        var updatedRecentAlbums: [Album] = []
        for album in self.recentAlbumsCache {
            let survivingAlbumTracks = album.tracks.filter { !removedTrackIDs.contains($0.id) }
            if !survivingAlbumTracks.isEmpty {
                let updatedAlbum = Album(
                    title: album.title,
                    artist: album.artist,
                    year: album.year,
                    genre: album.genre,
                    artworkKey: album.artworkKey,
                    tracks: survivingAlbumTracks,
                    groupKey: album.groupKey
                )
                updatedRecentAlbums.append(updatedAlbum)
            }
        }
        self.recentAlbumsCache = updatedRecentAlbums
        let survivingRecentIDs = Set(updatedRecentAlbums.map(\.id))
        self.recentAlbumIDs = self.recentAlbumIDs.filter { survivingRecentIDs.contains($0) }
        saveRecentAlbums()

        // 8. Immediate pruning of pinnedItemsCache and pinnedItemIDs
        var updatedPinnedCache: [PinnedItem] = []
        var updatedPinnedIDs: [PinnedItemIdentifier] = []
        for item in self.pinnedItemsCache {
            switch item {
            case .album(let album):
                let survivingAlbumTracks = album.tracks.filter { !removedTrackIDs.contains($0.id) }
                if !survivingAlbumTracks.isEmpty {
                    let updatedAlbum = Album(
                        title: album.title,
                        artist: album.artist,
                        year: album.year,
                        genre: album.genre,
                        artworkKey: album.artworkKey,
                        tracks: survivingAlbumTracks,
                        groupKey: album.groupKey
                    )
                    updatedPinnedCache.append(.album(updatedAlbum))
                    updatedPinnedIDs.append(PinnedItemIdentifier(type: .album, targetID: album.id))
                }
            case .playlist(let playlist):
                if let freshPl = self.playlists.first(where: { $0.id == playlist.id }) {
                    updatedPinnedCache.append(.playlist(freshPl))
                    updatedPinnedIDs.append(PinnedItemIdentifier(type: .playlist, targetID: playlist.id.uuidString))
                }
            }
        }
        self.pinnedItemsCache = updatedPinnedCache
        self.pinnedItemIDs = updatedPinnedIDs
        self.pinnedAlbumIDs = Set(updatedPinnedIDs.filter { $0.type == .album }.map { $0.targetID })
        savePins()

        // 9. Recompute cached folder stats
        self.cachedFolderStats = Self.computeFolderStats(
            tracks: self.tracks,
            linkedFolders: self.settings.linkedFolders,
            serverSources: self.settings.serverSources
        )

        // 10. Rebuild albums & artists
        rebuildAlbumsAndArtists()
    }

    /// Unlinks a specific folder by its UUID, removing its tracks while preserving cache and other folders.
    public func unlinkFolder(id: UUID) {
        let folderToRemove = settings.linkedFolders.first(where: { $0.id == id })
        let folderURL = folderToRemove?.path.map { URL(fileURLWithPath: $0) } ?? SecurityScopedBookmark.shared.url(for: id)
        let folderCanonical = folderURL?.resolvingSymlinksInPath().standardizedFileURL.path
        let folderPath = folderToRemove?.path

        let sourceTracks = self.tracks.filter { track in
            if track.folderID == id { return true }
            guard !track.isJellyfinItem && track.metadataSource != .server else { return false }
            if let folderCanonical {
                let trackCanonical = track.url.resolvingSymlinksInPath().standardizedFileURL.path
                if trackCanonical.hasPrefix(folderCanonical) { return true }
            }
            if let folderPath {
                if track.url.path.hasPrefix(folderPath) { return true }
            }
            if self.folder(for: track)?.id == id { return true }
            return false
        }
        let removedIDs = Set(sourceTracks.map(\.id))

        SecurityScopedBookmark.shared.stopAccessing(folderID: id)
        settings.linkedFolders.removeAll { $0.id == id }
        settings.disabledFolderIDs.remove(id)
        settings.linkedFolderName = settings.linkedFolders.first?.name

        purgeTracksAndAssociatedState(removedTrackIDs: removedIDs)

        if settings.linkedFolders.isEmpty {
            self.settings.lastScanDate = nil
            self.duplicateGroups = []
        }

        saveSettings()
        saveLibrary()
        saveDuplicates()

        // If one source is left, make sure it's enabled
        enforceSoleSourceEnabled()

        Task {
            await self.recalculateDuplicates()
        }
        AppLogger.library.info("Unlinked folder [\(id)] successfully. Purged \(removedIDs.count) tracks.")
    }

    /// Replaces or adds tracks from a Jellyfin server sync.
    public func updateJellyfinTracks(_ serverTracks: [Track], for serverID: UUID) async {
        let removedIDs = self.settings.removedJellyfinItemIDs
        let filteredServerTracks = removedIDs.isEmpty ? serverTracks : serverTracks.filter { track in
            let itemId = track.jellyfinItemId ?? JellyfinPlaybackReporter.extractItemId(from: track)
            if let id = itemId, removedIDs.contains(id) {
                return false
            }
            return true
        }

        let existingServerTracks = self.tracks.filter { $0.folderID == serverID }

        // Never clear or replace server tracks with an empty or partial list on error
        guard !filteredServerTracks.isEmpty || existingServerTracks.isEmpty else {
            return
        }

        let existingIDs = Set(existingServerTracks.map(\.id))
        let newIDs = Set(filteredServerTracks.map(\.id))
        let deletedIDs = existingIDs.subtracting(newIDs)

        if !deletedIDs.isEmpty {
            AudioPlayerService.shared?.pruneTracks(withIDs: deletedIDs)
            var plChanged = false
            for i in 0..<self.playlists.count {
                let countBefore = self.playlists[i].trackIDs.count
                self.playlists[i].trackIDs.removeAll { deletedIDs.contains($0) }
                if self.playlists[i].trackIDs.count != countBefore {
                    self.playlists[i].dateModified = Date()
                    plChanged = true
                }
            }
            if plChanged { savePlaylists() }
        }

        let newState = await LibraryRepository.shared.applyChangeSet(
            upserted: filteredServerTracks,
            removedIDs: deletedIDs,
            settings: self.settings,
            verifiedGoodDiffs: self.verifiedGoodDiffs,
            downloadedMetadataCache: self.downloadedMetadataCache
        )

        self.applyLoadedLibraryState(newState)
        self.cachedFolderStats = Self.computeFolderStats(
            tracks: self.tracks,
            linkedFolders: self.settings.linkedFolders,
            serverSources: self.settings.serverSources
        )
        self.settings.totalScannedFiles = self.tracks.count

        saveLibrary()
        let serverBinURL = self.jellyfinServerCacheURL(for: serverID)
        let serverJSONURL = self.jellyfinServerJSONURL(for: serverID)
        Task.detached(priority: .utility) {
            Self.saveFast(filteredServerTracks, to: serverBinURL, jsonURL: serverJSONURL)
        }
        ServerArtworkRegistry.shared.populateFromTracks(self.tracks, servers: self.settings.serverSources)

        buildSearchIndex(immediate: false)
    }

    /// Removes a linked server source and only its data: tracks, downloads, artwork, transcode cache, credentials.
    public func removeServerSource(id: UUID) {
        let link = settings.serverSources.first { $0.id == id }
        let sourceTracks = self.tracks.filter { $0.folderID == id }
        let removedIDs = Set(sourceTracks.map(\.id))

        Task { await ServerSyncCoordinator.shared.cancel(sourceID: id) }
        Task { await ServerTranscodeCache.shared.removeAll(for: id) }
        Task { await SessionStreamCache.shared.removeAll(for: id) }
        for track in sourceTracks { JellyfinDownloadManager.shared.deleteDownload(trackId: track.id) }
        ServerArtworkRegistry.shared.removeAll(for: id)
        ServerCatalogStore.shared.remove(sourceID: id)
        let remainingArtworkKeys = Set(
            self.tracks.lazy
                .filter { !removedIDs.contains($0.id) }
                .compactMap(\.artworkKey)
        )
        let unreferencedArtworkKeys = Set(sourceTracks.compactMap(\.artworkKey))
            .subtracting(remainingArtworkKeys)
        if !unreferencedArtworkKeys.isEmpty {
            Task {
                for key in unreferencedArtworkKeys {
                    await ArtworkCacheService.shared.removeArtwork(key: key)
                }
            }
        }
        UserDefaults.standard.removeObject(forKey: "jellyfin_library_roots_v1_\(id.uuidString)")
        UserDefaults.standard.removeObject(forKey: "jellyfin_path_backfill_v1_\(id.uuidString)")
        _ = link
        settings.serverSources.removeAll { $0.id == id }
        settings.disabledFolderIDs.remove(id)
        jellyfinServerErrors.removeValue(forKey: id)
        jellyfinLastSyncDates.removeValue(forKey: id)
        saveJellyfinLastSyncDates()
        saveSettings()

        purgeTracksAndAssociatedState(removedTrackIDs: removedIDs)
        saveLibrary()
        // If one source is left, make sure it's enabled
        enforceSoleSourceEnabled()

        let sBinURL = self.jellyfinServerCacheURL(for: id)
        let sJSONURL = self.jellyfinServerJSONURL(for: id)
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: sBinURL)
            try? FileManager.default.removeItem(at: sJSONURL)
        }
        if let link {
            Task {
                // Sign out first (it may need the token), then drop the credentials.
                await ServerProviderRegistry.provider(for: link)?.signOut()
                _ = ServerCredentialStore.deleteCredentials(for: link)
                ServerSessionCache.shared.removeSession(for: id)
            }
        }
    }

    private func needsSignIn(_ server: ServerSourceLink) -> Bool {
        jellyfinServerErrors[server.id] == JellyfinClientError.reauthRequired.localizedDescription.uppercased()
    }

    /// Network path changed (connectivity back, Wi-Fi <-> cellular, VPN up/down): re-select Plex connections
    /// (local / remote / relay) so playback uses a reachable address. Never syncs: sync is manual (RESCAN).
    private func handleNetworkChange() {
        AudioPlayerService.shared?.networkDidReconnect()
        for server in settings.serverSources where server.kind == .plex {
            guard let provider = ServerProviderRegistry.provider(for: server) else { continue }
            Task.detached(priority: .utility) { try? await ServerDeadline.run(seconds: 15) { try await provider.prepareSession() } }
        }
    }

    /// Follows tracks whose server ID changed (rematched by path/metadata) in playlists and play counts.
    private func applyTrackRemaps(_ remaps: [UUID: UUID]) {
        guard !remaps.isEmpty else { return }
        var playlistsChanged = false
        for i in playlists.indices where playlists[i].trackIDs.contains(where: { remaps[$0] != nil }) {
            playlists[i].trackIDs = playlists[i].trackIDs.map { remaps[$0] ?? $0 }
            playlistsChanged = true
        }
        if playlistsChanged { savePlaylists() }
        var countsChanged = false
        for (old, new) in remaps {
            if let count = playCounts.removeValue(forKey: old) {
                playCounts[new, default: 0] += count
                countsChanged = true
            }
        }
        if countsChanged { savePlayCounts() }
    }

    /// Syncs tracks from a Jellyfin server, updating scan progress and surfacing any errors.
    /// `force` (manual rescan) makes Subsonic/Plex run a full enumeration + deletion sweep.
    public func syncServer(_ serverLink: ServerSourceLink, force: Bool = false) async {
        // Offline: no server is contacted, not even for a manual rescan.
        guard !OfflineMode.isEnabled else { return }
        // A manual rescan forgets this source's "no description" answers so new ones can appear.
        if force { await ServerDescriptionCache.shared.clearMissing(serverID: serverLink.id) }
        await ServerSyncCoordinator.shared.sync(sourceID: serverLink.id) { [weak self] in
            await self?.performServerSync(serverLink, force: force)
        }
    }

    private func performServerSync(_ serverLink: ServerSourceLink, force: Bool) async {
        // Ignore a duplicate request for a server that is already syncing (e.g. double tap).
        if isScanning && currentlyScanningFolderID == serverLink.id { return }
        // Wait for any other scan/sync to finish so their shared scan state (and defers) can't interleave.
        // Bounded: a long or stuck local scan must not hold the server sync slot forever.
        let busyDeadline = Date().addingTimeInterval(10 * 60)
        while isScanning {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if Task.isCancelled { return }
            if Date() > busyDeadline {
                self.jellyfinServerErrors[serverLink.id] = "LIBRARY BUSY (LOCAL SCAN RUNNING), TRY AGAIN"
                AppLogger.library.error("Server sync skipped: library busy for \(serverLink.serverName)")
                return
            }
        }
        self.isScanning = true
        self.currentlyScanningFolderID = serverLink.id
        self.scanProgress = 0.0
        self.scanStatusText = "SYNCING \(serverLink.displayLabel) (\(serverLink.serverName.uppercased()))..."

        #if os(macOS)
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled, .suddenTerminationDisabled],
            reason: "Syncing Jellyfin - \(serverLink.serverName)"
        )
        #elseif os(iOS)
        var bgTaskID: UIBackgroundTaskIdentifier = .invalid
        if UIApplication.shared.applicationState != .active {
            bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "JellyfinSync") {
                if bgTaskID != .invalid {
                    UIApplication.shared.endBackgroundTask(bgTaskID)
                    bgTaskID = .invalid
                }
            }
        }
        #endif

        defer {
            #if os(macOS)
            ProcessInfo.processInfo.endActivity(activity)
            #elseif os(iOS)
            if bgTaskID != .invalid {
                UIApplication.shared.endBackgroundTask(bgTaskID)
                bgTaskID = .invalid
            }
            #endif
            self.isScanning = false
            self.currentlyScanningFolderID = nil
            self.scanProgress = 1.0
            self.scanStatusText = ""
        }

        guard let provider = ServerProviderRegistry.provider(for: serverLink) else {
            self.jellyfinServerErrors[serverLink.id] = "\(serverLink.kind.displayLabel) SERVERS ARE NOT SUPPORTED YET"
            return
        }
        guard ServerCredentialStore.credentials(for: serverLink) != nil else {
            let errorMsg = "TOKEN MISSING: PLEASE SIGN IN AGAIN"
            self.jellyfinServerErrors[serverLink.id] = errorMsg
            AppLogger.library.error("Server sync failed: token missing for server \(serverLink.serverName)")
            return
        }

        do {
            // Fail fast: reachability + credential check with a hard bound before any long work.
            try await ServerDeadline.run(seconds: 15) { try await provider.prepareSession() }
            await backfillServerPathsIfNeeded(serverLink, provider: provider)

            let allTracksSnapshot = self.tracks
            let syncSourceID = serverLink.id
            let (existingServerTracks, needsCreditsSweep) = await Task.detached(priority: .userInitiated) {
                let existing = allTracksSnapshot.filter { $0.folderID == syncSourceID }
                return (existing, existing.contains { $0.serverCredits?.isOutdated ?? true })
            }.value
            // Jellyfin keeps its incremental feed on manual rescans; enumeration-based providers sweep fully.
            // Tracks stored before the current server credits format only get a full pass on a manual
            // rescan (they show "RESCAN RECOMMENDED" until then); nothing forces one automatically.
            let lastSync = (force && (needsCreditsSweep || serverLink.kind != .jellyfin)) ? nil : self.jellyfinLastSyncDates[serverLink.id]

            let (progressStream, progressContinuation) = AsyncStream.makeStream(of: (current: Int, total: Int, text: String).self)
            defer { progressContinuation.finish() }
            let progressTask = Task { @MainActor in
                for await p in progressStream {
                    if p.total > 0 {
                        self.scanProgress = Double(p.current) / Double(p.total)
                    }
                    self.scanStatusText = p.text
                }
            }

            let syncStartTime = Date()
            // Watchdog: a sync that reports no progress for 3 minutes is cancelled (server accepted the
            // connection but stopped answering), releasing the sync slot for other sources.
            let watchdog = ServerStallWatchdog()
            let changes = try await watchdog.run(limit: 180) {
                try await provider.fetchTrackChanges(
                    existingTracks: existingServerTracks,
                    lastSyncDate: lastSync,
                    statusHandler: { status in
                        watchdog.touch()
                        progressContinuation.yield((current: 0, total: 0, text: "SYNCING \(serverLink.displayLabel) (\(serverLink.serverName.uppercased())): \(status)"))
                    },
                    progressHandler: { current, total in
                        watchdog.touch()
                        progressContinuation.yield((current: current, total: total, text: "SYNCING \(serverLink.displayLabel) (\(serverLink.serverName.uppercased())): \(current)/\(total)"))
                    }
                )
            }
            progressContinuation.finish()
            _ = await progressTask.result
            let upserted = changes.upserted
            let removedIDs = changes.removedIDs

            self.jellyfinServerErrors.removeValue(forKey: serverLink.id)
            self.jellyfinLastSyncDates[serverLink.id] = syncStartTime
            self.saveJellyfinLastSyncDates()

            let removedSettingIDs = self.settings.removedJellyfinItemIDs
            let filteredUpserted = removedSettingIDs.isEmpty ? upserted : upserted.filter { track in
                let itemId = track.jellyfinItemId ?? JellyfinPlaybackReporter.extractItemId(from: track)
                if let id = itemId, removedSettingIDs.contains(id) {
                    return false
                }
                return true
            }

            // Server sort names (artists/albums) refresh whenever the library changed, or once if never fetched.
            let hasTrackChanges = !(filteredUpserted.isEmpty && removedIDs.isEmpty)
            var catalogChanged = false
            // needsReleaseInfoRefresh also covers "no catalog yet" and is true at most once per launch per source.
            if hasTrackChanges || ServerCatalogStore.shared.needsReleaseInfoRefresh(for: serverLink.id) {
                self.scanStatusText = "SYNCING \(serverLink.displayLabel) (\(serverLink.serverName.uppercased())): READING SORT ORDER..."
                ServerCatalogStore.shared.markReleaseInfoRefreshAttempted(for: serverLink.id)
                do {
                    var catalog = try await provider.fetchCatalog()
                    catalog.releaseInfoVersion = ServerCatalog.currentReleaseInfoVersion
                    catalogChanged = ServerCatalogStore.shared.update(catalog, for: serverLink.id)
                } catch {
                    AppLogger.library.warning("Server catalog fetch failed for \(serverLink.serverName): \(error.localizedDescription)")
                }
            }

            // Fast path: server reported no changes, so skip the full library rebuild and saves.
            if !hasTrackChanges {
                if catalogChanged { rebuildAlbumsAndArtists() }
                AppLogger.library.info("Server sync: no track changes for \(serverLink.serverName); skipped rebuild.")
                return
            }

            // Server tracks mirror the server's metadata (+ active-mode manual overrides)
            let organizeMode = self.settings.libraryScanMethod
            let organizeOverrides = self.organizationModesContainer.state(for: organizeMode).overrides
            let organizedUpserted = await Task.detached(priority: .userInitiated) {
                LibraryOrganizer.organizeBatch(tracks: filteredUpserted, mode: organizeMode, overrides: organizeOverrides)
            }.value

            var seenSyncIDs = Set<UUID>()
            var dedupedUpserted: [Track] = []
            dedupedUpserted.reserveCapacity(organizedUpserted.count)
            for track in organizedUpserted {
                guard seenSyncIDs.insert(track.id).inserted else { continue }
                dedupedUpserted.append(track)
            }

            var newState = await LibraryRepository.shared.applyChangeSet(
                upserted: dedupedUpserted,
                removedIDs: removedIDs,
                settings: self.settings,
                verifiedGoodDiffs: self.verifiedGoodDiffs,
                downloadedMetadataCache: self.downloadedMetadataCache
            )
            // Ensure tracks auto-hidden (e.g. via HIDE DUPLICATES) while applyChangeSet was running are not restored.
            let autoHiddenIDs = Set(self.hiddenItems.filter { $0.kind == .autoDuplicate }.flatMap { $0.records.map(\.track.id) })
            let blockedItemIDs = self.settings.removedJellyfinItemIDs
            let staleHiddenIDs = Set(newState.tracks.compactMap { track -> UUID? in
                if autoHiddenIDs.contains(track.id) { return track.id }
                if let itemID = self.hiddenServerItemID(for: track), blockedItemIDs.contains(itemID) { return track.id }
                return nil
            })
            if !staleHiddenIDs.isEmpty {
                newState = await LibraryRepository.shared.applyChangeSet(
                    upserted: [],
                    removedIDs: staleHiddenIDs,
                    settings: self.settings,
                    verifiedGoodDiffs: self.verifiedGoodDiffs,
                    downloadedMetadataCache: self.downloadedMetadataCache
                )
            }
            // Populate server artwork endpoints before publishing the new state so newly rendered views don't miss artwork.
            ServerArtworkRegistry.shared.populateFromTracks(newState.tracks, servers: self.settings.serverSources)
            self.applyLoadedLibraryState(newState)
            self.applyTrackRemaps(changes.remappedIDs)
            let allTracks = self.tracks
            let statsFolders = self.settings.linkedFolders
            let statsServers = self.settings.serverSources
            let serverID = serverLink.id
            let (stats, currentServerTracks) = await Task.detached(priority: .userInitiated) {
                (LibraryStore.computeFolderStats(tracks: allTracks, linkedFolders: statsFolders, serverSources: statsServers),
                 allTracks.filter { $0.folderID == serverID })
            }.value
            self.cachedFolderStats = stats
            self.settings.totalScannedFiles = allTracks.count
            saveLibrary()

            let serverBinURL = self.jellyfinServerCacheURL(for: serverLink.id)
            let serverJSONURL = self.jellyfinServerJSONURL(for: serverLink.id)
            Task.detached(priority: .utility) {
                Self.saveFast(currentServerTracks, to: serverBinURL, jsonURL: serverJSONURL)
            }
            buildSearchIndex(immediate: false)
            AppLogger.library.info("Jellyfin sync succeeded: \(upserted.count) upserted, \(removedIDs.count) removed for \(serverLink.serverName)")
        } catch {
            let mappedErr: JellyfinClientError = error is ServerStallWatchdog.Stalled
                ? .networkError("SYNC STALLED: SERVER STOPPED RESPONDING")
                : JellyfinClient.mapNetworkError(error)
            if mappedErr == .cancelled { return }
            let errorMsg = mappedErr.localizedDescription.uppercased()
            self.jellyfinServerErrors[serverLink.id] = errorMsg
            AppLogger.library.error("Server sync failed for \(serverLink.serverName): \(errorMsg)")
        }
    }

    /// One-time (per server) backfill of case-preserving, library-relative Jellyfin paths so existing
    /// tracks can be folder-organized without a full re-sync. Fetches only Id+Path; on failure it
    /// simply retries on the next sync.
    private func backfillServerPathsIfNeeded(_ serverLink: ServerSourceLink, provider: any MediaServerProvider) async {
        let flagKey = "jellyfin_path_backfill_v1_\(serverLink.id.uuidString)"
        guard !UserDefaults.standard.bool(forKey: flagKey) else { return }

        let serverID = serverLink.id
        guard self.tracks.contains(where: { $0.folderID == serverID }) else {
            // Nothing stored yet: the regular full sync stores correct paths and roots.
            UserDefaults.standard.set(true, forKey: flagKey)
            return
        }

        self.scanStatusText = "SYNCING \(serverLink.displayLabel) (\(serverLink.serverName.uppercased())): READING FOLDERS..."
        do {
            let pathsByItemID = try await provider.fetchRelativePaths()
            let snapshot = self.tracks
            let mode = self.settings.libraryScanMethod
            let overrides = self.organizationModesContainer.state(for: mode).overrides

            let updated: [Track] = await Task.detached(priority: .userInitiated) {
                var result: [Track] = []
                for track in snapshot where track.folderID == serverID {
                    guard let itemID = track.jellyfinItemId, let rel = pathsByItemID[itemID] else { continue }
                    let withPath = track.withIdentity(id: track.id, relativePath: rel)
                    result.append(LibraryOrganizer.organize(track: withPath, mode: mode, override: overrides[track.id]))
                }
                return result
            }.value

            if !updated.isEmpty {
                let newState = await LibraryRepository.shared.applyChangeSet(
                    upserted: updated,
                    removedIDs: [],
                    settings: self.settings,
                    verifiedGoodDiffs: self.verifiedGoodDiffs,
                    downloadedMetadataCache: self.downloadedMetadataCache
                )
                self.applyLoadedLibraryState(newState)
                saveLibrary()

                let serverTracks = self.tracks.filter { $0.folderID == serverID }
                let serverBinURL = self.jellyfinServerCacheURL(for: serverID)
                let serverJSONURL = self.jellyfinServerJSONURL(for: serverID)
                Task.detached(priority: .utility) {
                    Self.saveFast(serverTracks, to: serverBinURL, jsonURL: serverJSONURL)
                }
            }
            if !pathsByItemID.isEmpty {
                UserDefaults.standard.set(true, forKey: flagKey)
            }
            AppLogger.library.info("Jellyfin path backfill: \(updated.count) tracks updated for \(serverLink.serverName)")
        } catch {
            AppLogger.library.warning("Jellyfin path backfill failed (will retry next sync): \(error.localizedDescription)")
        }
    }

    /// Rescans all linked directories and Jellyfin servers.
    public func rescanCurrentDirectory() async {
        guard !isScanning else { return }
        if !settings.linkedFolders.isEmpty {
            for folder in settings.linkedFolders {
                await rescanFolder(id: folder.id)
            }
        } else if let url = SecurityScopedBookmark.shared.resolveAndAccessBookmark() {
            await addAndScanFolder(url: url)
        } else {
            AppLogger.library.warning("No active security-scoped directory available to rescan.")
        }

        for server in settings.serverSources {
            await syncServer(server, force: true)
        }
    }

    /// Unlinks all music folders and clears scanned library data.
    /// Preserves downloaded metadata cache and artwork cache so re-linking immediately restores all metadata.
    public func unlinkDirectory() {
        let localTracks = self.tracks.filter { !$0.isJellyfinItem && $0.metadataSource != .server }
        let removedIDs = Set(localTracks.map(\.id))

        SecurityScopedBookmark.shared.clearSavedBookmark()
        for f in settings.linkedFolders {
            SecurityScopedBookmark.shared.stopAccessing(folderID: f.id)
        }
        settings.linkedFolders = []
        settings.disabledFolderIDs = []
        settings.linkedFolderName = nil
        settings.lastScanDate = nil

        purgeTracksAndAssociatedState(removedTrackIDs: removedIDs)
        saveSettings()
        saveLibrary()
        saveDuplicates()
        // NOTE: downloadedMetadataCache and ArtworkCacheService are intentionally kept intact on disk!
        AppLogger.library.info("Unlinked directory while safely preserving downloaded metadata and artwork cache.")
    }

    // Rescans an individual folder directory and integrates its tracks
    private func rescanSingleFolder(folder: LinkedFolder, url: URL, forceFullScan: Bool = false) async {
        guard !isScanning else { return }
        self.isScanning = true
        self.currentlyScanningFolderID = folder.id
        self.scanProgress = 0.0
        self.scanStatusText = "Scanning \(folder.name)..."

        #if os(macOS)
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled, .suddenTerminationDisabled],
            reason: "Scanning Music Library - \(folder.name)"
        )
        #elseif os(iOS)
        var bgTaskID: UIBackgroundTaskIdentifier = .invalid
        if UIApplication.shared.applicationState != .active {
            bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "MusicLibraryScan") {
                if bgTaskID != .invalid {
                    UIApplication.shared.endBackgroundTask(bgTaskID)
                    bgTaskID = .invalid
                }
            }
        }
        #endif

        defer {
            #if os(macOS)
            ProcessInfo.processInfo.endActivity(activity)
            #elseif os(iOS)
            if bgTaskID != .invalid {
                UIApplication.shared.endBackgroundTask(bgTaskID)
                bgTaskID = .invalid
            }
            #endif
            self.isScanning = false
            self.currentlyScanningFolderID = nil
        }

        let folderID = folder.id
        let folderName = folder.name
        let folderPath = folder.path
        let scanMethod = self.settings.libraryScanMethod
        let removedPaths = self.settings.removedTrackPaths
        let joinedArtists = self.settings.joinedArtists
        let manualCollaborativeAlbumIDs = self.settings.manualCollaborativeAlbumIDs
        let originalAlbumArtistsByTrackID = self.settings.originalAlbumArtistsByTrackID
        let metadataCache = self.downloadedMetadataCache
        let goodDiffs = self.verifiedGoodDiffs
        let currentTracks = self.tracks
        let currentLinkedFolders = self.settings.linkedFolders
        let currentJellyfinServers = self.settings.serverSources

        let folderCanonical = url.standardizedFileURL.path
        let folderPathCanonical = (folderPath.map { URL(fileURLWithPath: $0).standardizedFileURL.path }) ?? folderCanonical
        let folderPathRaw = folderPath ?? folderCanonical

        @Sendable func isFolderTrack(_ track: Track) -> Bool {
            if let fID = track.folderID {
                return fID == folderID
            }
            let trackPath = track.url.path
            return trackPath.hasPrefix(folderCanonical) || trackPath.hasPrefix(folderPathCanonical) || trackPath.hasPrefix(folderPathRaw)
        }

        let folderTracks = currentTracks.filter { isFolderTrack($0) }
        let otherTracks = currentTracks.filter { !isFolderTrack($0) }

        let (progressStream, progressContinuation) = AsyncStream.makeStream(of: (current: Int, total: Int, name: String).self)
        let progressTask = Task { @MainActor in
            for await p in progressStream {
                self.scanProgress = p.total > 0 ? Double(p.current) / Double(p.total) : 0.0
                self.scanStatusText = "Processing (\(p.current)/\(p.total)): \(p.name)"
            }
        }

        // Execute scanning and tag enrichment in background
        let scanResult = await Task.detached(priority: .userInitiated) { () -> AudioScanResult in
            let res = await AudioScannerService.shared.scanDirectory(
                at: url,
                folderID: folderID,
                existingTracks: folderTracks,
                scanMethod: scanMethod,
                forceFullScan: forceFullScan
            ) { current, total, name in
                progressContinuation.yield((current: current, total: total, name: name))
            }
            progressContinuation.finish()
            return res
        }.value

        _ = await progressTask.result
        let tScanDone = Date()
        let scannedTracks = scanResult.tracks
        AppLogger.library.debug("SCAN TIMING: file scan finished, \(scannedTracks.count) tracks")

        var filteredTracks = scannedTracks
            .filter { !removedPaths.contains($0.url.standardizedFileURL.path) }
            .map { $0.withFolderID(folderID) }

        // Re-attach cached online metadata and artwork to newly scanned tracks
        for i in 0..<filteredTracks.count {
            if let record = Self.lookupCachedMetadata(for: filteredTracks[i], in: metadataCache) {
                if record.wasApplied {
                    let appliedArtist: String = {
                        if let a = record.appliedArtist, !a.isEmpty, !MetadataSanitizer.isUnknownArtist(a) {
                            return a
                        }
                        return filteredTracks[i].artist
                    }()
                    let appliedAlbum: String = {
                        if let a = record.appliedAlbum, !a.isEmpty, !MetadataSanitizer.isUnknownAlbum(a) {
                            return a
                        }
                        return filteredTracks[i].album
                    }()
                    let appliedTitle: String = {
                        if let t = record.appliedTitle, !t.isEmpty, !MetadataSanitizer.isUnknownTitle(t) {
                            return t
                        }
                        return filteredTracks[i].title
                    }()

                    filteredTracks[i] = Track(
                        id: filteredTracks[i].id,
                        title: appliedTitle,
                        artist: appliedArtist,
                        album: appliedAlbum,
                        albumArtist: record.appliedAlbumArtist ?? filteredTracks[i].albumArtist,
                        composer: filteredTracks[i].composer,
                        performer: filteredTracks[i].performer,
                        genre: record.appliedGenre ?? filteredTracks[i].genre,
                        year: record.appliedYear ?? filteredTracks[i].year,
                        trackNumber: record.appliedTrackNumber ?? filteredTracks[i].trackNumber,
                        originalTrackNumber: record.appliedOriginalTrackNumber ?? filteredTracks[i].originalTrackNumber,
                        deluxeTrackNumber: record.appliedDeluxeTrackNumber ?? filteredTracks[i].deluxeTrackNumber,
                        totalTracks: record.appliedTotalTracks ?? filteredTracks[i].totalTracks,
                        discNumber: record.appliedDiscNumber ?? filteredTracks[i].discNumber,
                        discTotal: filteredTracks[i].discTotal,
                        duration: filteredTracks[i].duration,
                        url: filteredTracks[i].url,
                        artworkKey: record.cachedArtworkKey ?? filteredTracks[i].artworkKey,
                        dateAdded: filteredTracks[i].dateAdded,
                        fileInfo: filteredTracks[i].fileInfo,
                        lyrics: filteredTracks[i].lyrics,
                        isAlternate: filteredTracks[i].isAlternate,
                        folderID: folderID,
                        relativePath: filteredTracks[i].relativePath,
                        metadataSource: filteredTracks[i].metadataSource,
                        tagSnapshot: filteredTracks[i].tagSnapshot
                    )
                } else if filteredTracks[i].artworkKey == nil, let artKey = record.cachedArtworkKey {
                    filteredTracks[i] = filteredTracks[i].withArtworkKey(artKey)
                }
            }
        }

        AppLogger.library.debug("SCAN TIMING: metadata reattach \(String(format: "%.2f", Date().timeIntervalSince(tScanDone)))s")

        // FOLDER mode: artist/album/title come only from the path, using the same organizer as mode switching.
        if scanMethod == .folderHierarchy {
            let toOrganize = filteredTracks
            let folderOverrides = self.organizationModesContainer.state(for: .folderHierarchy).overrides
            let layout = self.settings.folderHierarchyLayout
            let rootNames: [UUID: String] = [folderID: folderName]
            filteredTracks = await Task.detached(priority: .userInitiated) {
                LibraryOrganizer.organizeBatch(
                    tracks: toOrganize,
                    mode: .folderHierarchy,
                    overrides: folderOverrides,
                    layout: layout,
                    rootFolderNames: rootNames
                )
            }.value
        }
        let existingFolderIDs = Set(folderTracks.map(\.id))
        let scannedIDs = Set(filteredTracks.map(\.id))
        let removedFolderIDs: Set<UUID>

        if scanResult.isComplete && !scanResult.reachedCap && scanResult.errorCount == 0 {
            removedFolderIDs = existingFolderIDs.subtracting(scannedIDs)
        } else {
            // Partial scan or cap reached: retain cached tracks rather than deleting them
            removedFolderIDs = []
            let scannedURLs = Set(filteredTracks.map { $0.url.standardizedFileURL.path })
            let preservedTracks = folderTracks.filter { !scannedURLs.contains($0.url.standardizedFileURL.path) }
            filteredTracks.append(contentsOf: preservedTracks)
            AppLogger.scanner.warning("Scan of [\(folderName)] was partial (complete: \(scanResult.isComplete), reachedCap: \(scanResult.reachedCap), errors: \(scanResult.errorCount)). Preserved \(preservedTracks.count) cached tracks.")
        }

        // Fast path: nothing in this folder changed on an incremental scan, so skip the full library rebuild and saves.
        if !forceFullScan && removedFolderIDs.isEmpty && Set(filteredTracks) == Set(folderTracks) {
            self.settings.lastScanDate = Date()
            self.scanProgress = 1.0
            self.scanStatusText = "Scan complete for \(folderName). No changes."
            AppLogger.library.info("Folder [\(folderName)] unchanged; skipped rebuild.")
            return
        }

        let tRebuild = Date()
        let newState = await LibraryRepository.shared.applyChangeSet(
            upserted: filteredTracks,
            removedIDs: removedFolderIDs,
            settings: self.settings,
            verifiedGoodDiffs: goodDiffs,
            downloadedMetadataCache: metadataCache
        )

        AppLogger.library.debug("SCAN TIMING: library rebuild \(String(format: "%.2f", Date().timeIntervalSince(tRebuild)))s")
        let tApply = Date()
        self.applyLoadedLibraryState(newState)
        AppLogger.library.debug("SCAN TIMING: apply to UI \(String(format: "%.2f", Date().timeIntervalSince(tApply)))s")
        let statsTracks = self.tracks
        let statsFolders = self.settings.linkedFolders
        let statsServers = self.settings.serverSources
        self.cachedFolderStats = await Task.detached(priority: .userInitiated) {
            LibraryStore.computeFolderStats(tracks: statsTracks, linkedFolders: statsFolders, serverSources: statsServers)
        }.value

        // Cache baseline metadata for newly indexed tracks non-blockingly
        let tCache = Date()
        self.cacheScannedTracks(filteredTracks)
        AppLogger.library.debug("SCAN TIMING: metadata cache \(String(format: "%.2f", Date().timeIntervalSince(tCache)))s, total after scan \(String(format: "%.2f", Date().timeIntervalSince(tScanDone)))s")

        self.settings.lastScanDate = Date()
        self.settings.totalScannedFiles = self.tracks.count
        self.scanProgress = 1.0
        if scanResult.reachedCap {
            self.scanStatusText = "Scan partial (reached 200,000 limit) for \(folderName)."
        } else if !scanResult.isComplete {
            self.scanStatusText = "Scan finished with \(scanResult.errorCount) errors for \(folderName)."
        } else {
            self.scanStatusText = "Scan complete for \(folderName). Indexed \(filteredTracks.count) tracks."
        }

        // Save state non-blockingly
        saveLibrary()
        saveSettings()
        saveEnrichmentCache()

        let currentTracksToSearch = self.tracks.filter { !$0.isJellyfinItem && $0.metadataSource != .server && !self.isTrackExcludedFromTagEnrichment($0) }
        let customSeparators = self.settings.customArtistSeparators

        Task.detached(priority: .utility) { [weak self] in
            guard let self = self else { return }
            let groups = await DuplicateDetectionService.shared.analyzeDuplicates(in: currentTracksToSearch, customSeparators: customSeparators)
            await MainActor.run {
                self.duplicateGroups = groups
                self.saveDuplicates()
            }
        }

        AppLogger.library.info("Folder [\(folderName)] scanned with \(filteredTracks.count) tracks.")
    }

    // MARK: - Playlist Operations

    /// Creates a new user playlist.
    @discardableResult
    public func createPlaylist(name: String, description: String = "") -> Playlist {
        // Trimmed name
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Final name
        let finalName = trimmedName.isEmpty ? "New Playlist" : trimmedName

        // Playlist
        let playlist = Playlist(
            name: finalName,
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            isPinned: false,
            trackIDs: []
        )
        playlists.append(playlist)
        savePlaylists()
        AppLogger.library.info("Created playlist: \(playlist.name)")
        return playlist
    }

    /// Deletes a playlist by ID.
    public func deletePlaylist(id: UUID) {
        playlists.removeAll { $0.id == id }
        // Id string
        let idString = id.uuidString
        pinnedItemIDs.removeAll { $0.type == .playlist && $0.targetID == idString }
        if lastAddedPlaylistID == id {
            lastAddedPlaylistID = nil
            UserDefaults.standard.removeObject(forKey: "last_added_playlist_id_v1")
        }
        savePlaylists()
        savePins()
    }

    /// Deletes a playlist.
    public func deletePlaylist(_ playlist: Playlist) {
        deletePlaylist(id: playlist.id)
    }

    /// Returns whether a given album is currently pinned to the Home screen.
    public func isAlbumPinned(_ album: Album) -> Bool {
        pinnedAlbumIDs.contains(album.id)
    }

    /// Returns whether a given playlist is currently pinned.
    public func isPlaylistPinned(_ playlist: Playlist) -> Bool {
        playlist.isPinned
    }

    /// Toggles the pinned status of an album.
    public func togglePinAlbum(_ album: Album) {
        if pinnedAlbumIDs.contains(album.id) {
            pinnedAlbumIDs.remove(album.id)
            pinnedItemIDs.removeAll { $0.type == .album && $0.targetID == album.id }
        } else {
            pinnedAlbumIDs.insert(album.id)
            pinnedItemIDs.append(PinnedItemIdentifier(type: .album, targetID: album.id))
        }
        savePins()
    }

    /// Toggles the pinned status of a playlist by ID.
    public func togglePinPlaylist(id: UUID) {
        // Ensure preconditions are met before proceeding
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[index].isPinned.toggle()
        playlists[index].dateModified = Date()
        // Id string
        let idString = id.uuidString
        if playlists[index].isPinned {
            if !pinnedItemIDs.contains(where: { $0.type == .playlist && $0.targetID == idString }) {
                pinnedItemIDs.append(PinnedItemIdentifier(type: .playlist, targetID: idString))
            }
        } else {
            pinnedItemIDs.removeAll { $0.type == .playlist && $0.targetID == idString }
        }
        savePlaylists()
        savePins()
    }

    /// Toggles the pinned status of a playlist.
    public func togglePinPlaylist(_ playlist: Playlist) {
        togglePinPlaylist(id: playlist.id)
    }

    /// Moves a pinned item between positions on the Home screen.
    public func movePin(sourceID: String, targetID: String) {
        // Ensure preconditions are met before proceeding
        guard let from = pinnedItemIDs.firstIndex(where: { $0.id == sourceID }),
              // To
              let to = pinnedItemIDs.firstIndex(where: { $0.id == targetID }),
              from != to else { return }
        // Item
        let item = pinnedItemIDs.remove(at: from)
        pinnedItemIDs.insert(item, at: to)
        savePins()
    }

    /// Reorders pins from IndexSet to offset.
    public func reorderPins(fromOffsets: IndexSet, toOffset: Int) {
        pinnedItemIDs.move(fromOffsets: fromOffsets, toOffset: toOffset)
        savePins()
    }

    /// Adds a track to a playlist.
    public func addTrack(_ track: Track, toPlaylistID playlistID: UUID) {
        // Ensure preconditions are met before proceeding
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        lastAddedPlaylistID = playlistID
        UserDefaults.standard.set(playlistID.uuidString, forKey: "last_added_playlist_id_v1")
        if !playlists[index].trackIDs.contains(track.id) {
            playlists[index].trackIDs.append(track.id)
            playlists[index].dateModified = Date()
            savePlaylists()
        }
    }

    /// Adds multiple tracks to a playlist, preserving existing items and preventing duplicates.
    public func addTracks(_ newTracks: [Track], toPlaylistID playlistID: UUID) {
        // Ensure preconditions are met before proceeding
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        lastAddedPlaylistID = playlistID
        UserDefaults.standard.set(playlistID.uuidString, forKey: "last_added_playlist_id_v1")
        // Unique identifier for updated track i ds
        var updatedTrackIDs = playlists[index].trackIDs
        var seenTrackIDs = Set(updatedTrackIDs)
        for track in newTracks {
            if seenTrackIDs.insert(track.id).inserted {
                updatedTrackIDs.append(track.id)
            }
        }
        playlists[index].trackIDs = updatedTrackIDs
        playlists[index].dateModified = Date()
        savePlaylists()
    }

    /// Removes a track from a playlist.
    public func removeTrack(trackID: UUID, fromPlaylistID playlistID: UUID) {
        // Ensure preconditions are met before proceeding
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[index].trackIDs.removeAll { $0 == trackID }
        playlists[index].dateModified = Date()
        savePlaylists()
    }

    /// Moves a track from one playlist to another playlist.
    public func moveTrack(_ track: Track, fromPlaylistID sourceID: UUID, toPlaylistID destinationID: UUID) {
        removeTrack(trackID: track.id, fromPlaylistID: sourceID)
        addTrack(track, toPlaylistID: destinationID)
    }

    /// Reorders tracks within a playlist.
    public func reorderPlaylistTracks(playlistID: UUID, fromOffsets: IndexSet, toOffset: Int) {
        // Ensure preconditions are met before proceeding
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[index].trackIDs.move(fromOffsets: fromOffsets, toOffset: toOffset)
        playlists[index].dateModified = Date()
        savePlaylists()
    }

    /// Moves a track from a source ID to a target ID position in a playlist.
    public func movePlaylistTrack(playlistID: UUID, sourceID: UUID, targetID: UUID) {
        // Ensure preconditions are met before proceeding
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }),
              // From
              let from = playlists[index].trackIDs.firstIndex(of: sourceID),
              // To
              let to = playlists[index].trackIDs.firstIndex(of: targetID) else { return }
        // Ensure preconditions are met before proceeding
        guard from != to else { return }
        // Unique identifier for track id
        let trackID = playlists[index].trackIDs.remove(at: from)
        playlists[index].trackIDs.insert(trackID, at: to)
        playlists[index].dateModified = Date()
        savePlaylists()
    }

    /// Sorts tracks within a playlist according to the specified criteria.
    public func sortPlaylistTracks(playlistID: UUID, by criteria: PlaylistTrackSortCriteria) {
        // Ensure preconditions are met before proceeding
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        // Current tracks
        let currentTracks = tracks(for: playlists[index])
        // Sorted
        let sorted: [Track]
        switch criteria {
        case .custom:
            return
        case .name:
            sorted = currentTracks.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .artist:
            sorted = currentTracks.sorted { $0.artist.localizedCaseInsensitiveCompare($1.artist) == .orderedAscending }
        case .album:
            sorted = currentTracks.sorted { $0.album.localizedCaseInsensitiveCompare($1.album) == .orderedAscending }
        case .favorite:
            sorted = currentTracks.sorted {
                // P 1
                let p1 = playCount(for: $0.id)
                // P 2
                let p2 = playCount(for: $1.id)
                if p1 != p2 { return p1 > p2 }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .newest:
            sorted = currentTracks.sorted {
                if let y1 = $0.year, let y2 = $1.year, y1 != y2 {
                    return y1 > y2
                }
                return $0.dateAdded > $1.dateAdded
            }
        case .oldest:
            sorted = currentTracks.sorted {
                if let y1 = $0.year, let y2 = $1.year, y1 != y2 {
                    return y1 < y2
                }
                return $0.dateAdded < $1.dateAdded
            }
        }
        // Keep IDs that do not currently resolve (unsynced/offline sources) instead of silently dropping them.
        let sortedIDs = sorted.map { $0.id }
        let resolved = Set(sortedIDs)
        playlists[index].trackIDs = sortedIDs + playlists[index].trackIDs.filter { !resolved.contains($0) }
        playlists[index].dateModified = Date()
        savePlaylists()
    }

    // MARK: - Play Counts & Statistics

    /// Increments the play counter for a given track ID and persists state.
    public func incrementPlayCount(for trackID: UUID) {
        playCounts[trackID, default: 0] += 1
        savePlayCounts()
    }

    /// Returns the number of times a track has been played.
    public func playCount(for trackID: UUID) -> Int {
        playCounts[trackID] ?? 0
    }

    /// Updates playlist metadata including name, description, and custom artwork key.
    public func updatePlaylist(id: UUID, name: String, description: String = "", customArtworkKey: String? = nil) {
        // Ensure preconditions are met before proceeding
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        // Trimmed
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        playlists[index].name = trimmed.isEmpty ? "Playlist" : trimmed
        playlists[index].description = description.trimmingCharacters(in: .whitespacesAndNewlines)
        playlists[index].customArtworkKey = customArtworkKey
        playlists[index].dateModified = Date()
        savePlaylists()
    }

    /// Resolves the artwork key for a playlist (custom artwork or first track with artwork).
    public func artworkKey(for playlist: Playlist) -> String? {
        if let custom = playlist.customArtworkKey, !custom.isEmpty {
            return custom
        }
        // Stops at the first resolvable track with artwork instead of resolving the whole playlist.
        let lookup = playlistTrackLookup
        for id in playlist.trackIDs {
            if let key = albumArtworkKeyByTrackID[id] ?? lookup[id]?.artworkKey { return key }
        }
        return nil
    }

    /// O(1) per-ID lookup shared by playlist resolution. Reading `tracks` keeps SwiftUI observation intact.
    private var playlistTrackLookup: [UUID: Track] {
        let all = tracks
        if let cached = playlistTrackLookupCache { return cached }
        var map: [UUID: Track] = [:]
        map.reserveCapacity(all.count)
        for track in all where map[track.id] == nil {
            map[track.id] = track
        }
        playlistTrackLookupCache = map
        return map
    }

    /// Returns resolved `[Track]` objects for a given playlist, in playlist order.
    /// IDs whose source is missing/unsynced are skipped (but kept in the playlist), and duplicate IDs are
    /// collapsed so queue indexes and `ForEach` identities stay consistent.
    public func tracks(for playlist: Playlist) -> [Track] {
        let lookup = playlistTrackLookup
        var seen = Set<UUID>()
        seen.reserveCapacity(playlist.trackIDs.count)
        var result: [Track] = []
        result.reserveCapacity(playlist.trackIDs.count)
        let offline = isOfflineFiltering
        for id in playlist.trackIDs where seen.insert(id).inserted {
            if let track = lookup[id], !offline || isPlayableNow(track) { result.append(track) }
        }
        return result
    }

    /// Number of track IDs in the playlist that currently do not resolve to a library track
    /// (source removed, server offline/unsynced, or library still loading).
    public func unavailableTrackCount(for playlist: Playlist) -> Int {
        let lookup = playlistTrackLookup
        return Set(playlist.trackIDs).reduce(0) { $0 + (lookup[$1] == nil ? 1 : 0) }
    }

    /// Returns resolved `[Track]` objects for a given playlist ID.
    public func tracks(forPlaylistID id: UUID) -> [Track] {
        // Ensure preconditions are met before proceeding
        guard let playlist = playlists.first(where: { $0.id == id }) else { return [] }
        return tracks(for: playlist)
    }

    // MARK: - Joined Artists Management

    /// Checks if a raw artist string matches an active joined artist rule.
    public func isArtistJoined(rawArtist: String) -> Bool {
        // Clean
        let clean = rawArtist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Ensure preconditions are met before proceeding
        guard !clean.isEmpty else { return false }
        return settings.joinedArtists.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == clean }
    }

    /// Adds a joined artist rule for a multi-artist collaboration string and triggers a library re-index.
    public func joinArtists(for rawArtist: String) {
        // Clean
        let clean = rawArtist.trimmingCharacters(in: .whitespacesAndNewlines)
        // Ensure preconditions are met before proceeding
        guard !clean.isEmpty else { return }
        if !isArtistJoined(rawArtist: clean) {
            settings.joinedArtists.append(clean)
            saveSettings()
            rebuildAlbumsAndArtists()
        }
    }

    /// Removes a joined artist rule and re-indexes back to individual artists.
    public func unjoinArtists(for rawArtist: String) {
        // Clean
        let clean = rawArtist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        settings.joinedArtists.removeAll { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == clean }
        saveSettings()
        rebuildAlbumsAndArtists()
    }

    // MARK: - Multi-Artist Parsing & Album Aggregation

    // Precompiled static edition regexes to avoid compilation overhead on every track
    nonisolated(unsafe) private static let editionRegexes: [NSRegularExpression] = {
        let patterns = [
            #"\s*[\(\[](?:deluxe(?:\s+(?:edition|version|ep|set|package))?|expanded(?:\s+(?:edition|version))?|super\s+deluxe(?:\s+edition)?|special\s+edition|collector'?s?\s+edition|bonus\s+track(?:s)?\s*(?:version|edition)?|international\s+version|anniversary(?:\s+edition)?|(?:\d{4}\s+)?remaster(?:ed)?(?:\s+\d{4})?(?:\s+edition)?|standard\s+(?:version|edition)|explicit(?:\s+version)?|clean(?:\s+version)?|remix(?:es)?(?:\s+&\s+alternates?)?|alternates?|alternatives?|live(?:\s+recording(?:s)?)?|instrumentals?|acoustics?|disc\s*\d+|cd\s*\d+|disk\s*\d+)[\)\]]"#,
            #"\s*-\s*(?:deluxe(?:\s+(?:edition|version|ep))?|expanded(?:\s+edition)?|super\s+deluxe|special\s+edition|(?:\d{4}\s+)?remaster(?:ed)?(?:\s+\d{4})?|anniversary\s+edition|bonus\s+tracks?|remix(?:es)?|alternates?|alternatives?|live|instrumentals?|acoustics?|disc\s*\d+|cd\s*\d+|disk\s*\d+)$"#
        ]
        return patterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }()

    nonisolated(unsafe) private static let mergeEditionRegexes: [NSRegularExpression] = {
        let patterns = [
            #"\s*[\(\[](?:deluxe(?:\s+(?:edition|version|ep|set|package))?|expanded(?:\s+(?:edition|version))?|super\s+deluxe(?:\s+edition)?|special\s+edition|collector'?s?\s+edition|bonus\s+track(?:s)?\s*(?:version|edition)?|international\s+version|anniversary(?:\s+edition)?|remastered(?:\s+edition)?|standard\s+(?:version|edition)|explicit(?:\s+version)?|clean(?:\s+version)?|disc\s*\d+|cd\s*\d+|disk\s*\d+)[\)\]]"#,
            #"\s*-\s*(?:deluxe(?:\s+(?:edition|version|ep))?|expanded(?:\s+edition)?|super\s+deluxe|special\s+edition|remastered|anniversary\s+edition|bonus\s+tracks?|disc\s*\d+|cd\s*\d+|disk\s*\d+)$"#
        ]
        return patterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }()

    /// Strips edition and disc tags for merge matching while keeping Live, Remix, and Instrumental releases separate.
    nonisolated public static func normalizeAlbumTitleForMerge(_ rawTitle: String) -> String {
        var title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !title.isEmpty else { return "unknown album" }
        if !title.contains("(") && !title.contains("[") && !title.contains(" - ") {
            return title
        }
        for regex in mergeEditionRegexes {
            let range = NSRange(location: 0, length: title.utf16.count)
            title = regex.stringByReplacingMatches(in: title, options: [], range: range, withTemplate: "")
        }
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? rawTitle.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) : cleaned
    }

    nonisolated(unsafe) private static let cdDiscFolderRegex: NSRegularExpression? = {
        try? NSRegularExpression(pattern: #"/(?:cd|disc|disk)[\s._-]*\d+(?:\s*of\s*\d+)?(?:\s*[-–—:]\s*[^/]*)?(?=/|$)"#, options: [.caseInsensitive])
    }()

    // Normalize album title for clustering (static, high speed)
    nonisolated public static func normalizeAlbumTitleForClustering(_ rawTitle: String) -> String {
        var title = rawTitle
            .precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !title.isEmpty else { return "unknown album" }

        for regex in editionRegexes {
            let range = NSRange(location: 0, length: title.utf16.count)
            title = regex.stringByReplacingMatches(in: title, options: [], range: range, withTemplate: "")
        }

        let cleaned = title.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return cleaned.isEmpty ? rawTitle.precomposedStringWithCanonicalMapping.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) : cleaned
    }

    public func normalizeAlbumTitleForClustering(_ rawTitle: String) -> String {
        Self.normalizeAlbumTitleForClustering(rawTitle)
    }

    private struct TrackClusterItem {
        let track: Track
        let canonicalArtists: Set<String>
        let canonicalAlbumArtist: String?
        let cleanFolder: String
        let artworkKey: String?
    }

    nonisolated private static func cleanFolderForTrack(url: URL) -> String {
        let path = url.deletingLastPathComponent().standardizedFileURL.path.lowercased()
        guard let regex = cdDiscFolderRegex else { return path }
        let range = NSRange(location: 0, length: path.utf16.count)
        return regex.stringByReplacingMatches(in: path, options: [], range: range, withTemplate: "")
    }

    /// High-performance nonisolated album and artist synthesis engine.
    /// Runs seamlessly in background tasks without locking the UI main thread.
    /// Local tracks use the local clustering rules; media-server tracks mirror each server's own organization
    /// and are merged with local albums/artists (same artist / same album across sources become one entity).
    nonisolated public static func buildAlbumsAndArtists(
        tracks: [Track],
        joinedArtists: [String],
        manualCollaborativeAlbumIDs: Set<String>,
        originalAlbumArtistsByTrackID: [String: String],
        verifiedGoodDiffs: [MetadataDiff],
        downloadedMetadataCache: PersistentDownloadedMetadataCache,
        scanMethod: LibraryScanMethod = .id3Tags,
        serverSourceOrder: [UUID] = [],
        albumMergeGroups: [AlbumMergeGroup] = [],
        customArtistSeparators: [String] = []
    ) -> AlbumsAndArtistsResult {
        var localTracks: [Track] = []
        var serverTracks: [Track] = []
        localTracks.reserveCapacity(tracks.count)
        for track in tracks {
            if track.isJellyfinItem { serverTracks.append(track) } else { localTracks.append(track) }
        }
        let local = buildLocalAlbumsAndArtists(
            tracks: localTracks,
            joinedArtists: joinedArtists,
            manualCollaborativeAlbumIDs: manualCollaborativeAlbumIDs,
            verifiedGoodDiffs: verifiedGoodDiffs,
            downloadedMetadataCache: downloadedMetadataCache,
            scanMethod: scanMethod,
            customSeparators: customArtistSeparators
        )
        let base: AlbumsAndArtistsResult
        if serverTracks.isEmpty {
            base = local
        } else {
            let merged = ServerLibraryGrouper.merge(
                localAlbums: local.albums,
                localArtists: local.artists,
                localLookup: local.artistLookupIndex,
                serverTracks: serverTracks,
                serverOrder: serverSourceOrder,
                joinedArtists: joinedArtists
            )
            base = AlbumsAndArtistsResult(
                tracks: local.tracks + serverTracks,
                albums: merged.albums,
                artists: merged.artists,
                artistLookupIndex: merged.lookup
            )
        }
        return applyAlbumMergeGroups(albumMergeGroups, to: base, joinedArtists: joinedArtists)
    }

    /// Ranks candidate artwork keys in memory without disk I/O: server artwork keys first, then any non-empty key.
    nonisolated public static func preferredMergedArtworkKey(among candidates: [String?]) -> String? {
        var unique: [String] = []
        for candidate in candidates {
            guard let raw = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty,
                  !unique.contains(raw) else { continue }
            unique.append(raw)
        }
        guard !unique.isEmpty else { return nil }
        return unique.max { artworkKeyPriority($0) < artworkKeyPriority($1) }
    }

    nonisolated private static func artworkKeyPriority(_ key: String) -> Int {
        if key.hasPrefix("jf_album_") || key.hasPrefix("jf_track_")
            || key.hasPrefix("ss_") || key.hasPrefix("px_") { return 2 }
        return 1
    }

    /// Merges persisted album groups into the built library so resync does not split them again.
    nonisolated public static func applyAlbumMergeGroups(
        _ groups: [AlbumMergeGroup],
        to result: AlbumsAndArtistsResult,
        joinedArtists: [String]
    ) -> AlbumsAndArtistsResult {
        guard !groups.isEmpty else { return result }
        var byID: [String: Album] = [:]
        byID.reserveCapacity(result.albums.count)
        for album in result.albums { byID[album.id] = album }

        var absorbedToPrimary: [String: String] = [:]
        var hasModifications = false

        for group in groups {
            let ids = Array(Set(group.memberIDs + [group.primaryID]))
            let present = ids.compactMap { byID[$0] }
            guard !present.isEmpty else { continue }
            guard present.count >= 2 || byID[group.primaryID] != nil else { continue }

            let primary = byID[group.primaryID] ?? present.max(by: { $0.tracks.count < $1.tracks.count })!
            let primaryID = primary.id

            let explicitArtworkKey: String? = {
                guard let key = group.preferredArtworkKey?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !key.isEmpty else { return nil }
                return key
            }()
            let candidateKeys: [String?] = [primary.artworkKey]
                + present.map(\.artworkKey)
                + group.availableArtworkKeys
                + present.flatMap { $0.tracks.map(\.artworkKey) }
            let effectiveArtworkKey = explicitArtworkKey ?? preferredMergedArtworkKey(among: candidateKeys)

            let yearForArtwork: Int? = {
                if let key = effectiveArtworkKey {
                    if let match = group.memberReleases.first(where: { $0.artworkKey == key })?.year, match > 0 {
                        return match
                    }
                    if let match = present.first(where: { $0.artworkKey == key })?.year, match > 0 {
                        return match
                    }
                }
                return nil
            }()
            let fallbackYear = (primary.year.flatMap { $0 > 0 ? $0 : nil })
                ?? present.compactMap { ($0.resolvedYear ?? $0.year).flatMap { $0 > 0 ? $0 : nil } }.first
                ?? (primary.tracks + present.flatMap(\.tracks)).compactMap(\.year).first(where: { $0 > 0 })
            let effectiveYear = group.preferredYear ?? yearForArtwork ?? fallbackYear

            func patchedTrack(_ track: Track) -> Track {
                var updated = track
                if let art = effectiveArtworkKey, !art.isEmpty {
                    updated = updated.withArtworkKey(art)
                }
                if let y = effectiveYear, y > 0 {
                    updated = updated.withYear(y)
                }
                return updated
            }

            var allTracks = primary.tracks.map(patchedTrack)
            var seen = Set(allTracks.map(\.id))
            for album in present where album.id != primaryID {
                for track in album.tracks where seen.insert(track.id).inserted {
                    allTracks.append(patchedTrack(track))
                }
                absorbedToPrimary[album.id] = primaryID
                byID.removeValue(forKey: album.id)
            }
            byID[primaryID] = Album(
                title: primary.title,
                artist: primary.artist,
                year: effectiveYear,
                genre: primary.genre,
                artworkKey: effectiveArtworkKey,
                tracks: allTracks,
                groupKey: primary.groupKey,
                albumArtistKeys: primary.albumArtistKeys,
                featuredArtistKeys: primary.featuredArtistKeys,
                sortName: primary.sortName
            )
            hasModifications = true
        }

        guard hasModifications else { return result }

        let finalAlbums = result.albums.compactMap { album -> Album? in
            if absorbedToPrimary[album.id] != nil { return nil }
            return byID[album.id]
        }

        var remappedArtists: [Artist] = []
        remappedArtists.reserveCapacity(result.artists.count)
        for artist in result.artists {
            var nextAlbums: [Album] = []
            var seenAlbumIDs = Set<String>()
            for album in artist.albums {
                let resolvedID = absorbedToPrimary[album.id] ?? album.id
                guard let resolved = byID[resolvedID] else { continue }
                if seenAlbumIDs.insert(resolved.id).inserted {
                    nextAlbums.append(resolved)
                }
            }
            if nextAlbums.map(\.id) == artist.albums.map(\.id)
                && zip(nextAlbums, artist.albums).allSatisfy({ $0.tracks.count == $1.tracks.count && $0.year == $1.year && $0.artworkKey == $1.artworkKey }) {
                remappedArtists.append(artist)
            } else {
                remappedArtists.append(artist.withContent(albums: nextAlbums, tracks: artist.tracks, joinedArtists: joinedArtists))
            }
        }

        var lookup = result.artistLookupIndex
        let byArtistID = Dictionary(uniqueKeysWithValues: remappedArtists.map { ($0.id, $0) })
        for (alias, artist) in lookup {
            if let updated = byArtistID[artist.id] {
                lookup[alias] = updated
            }
        }
        for artist in remappedArtists {
            lookup[artist.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] = artist
            lookup[ArtistParser.canonicalArtistKey(artist.name)] = artist
            lookup[artist.id] = artist
        }

        return AlbumsAndArtistsResult(
            tracks: result.tracks,
            albums: finalAlbums.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending },
            artists: remappedArtists.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending },
            artistLookupIndex: lookup
        )
    }

    nonisolated private struct LocalTrackMatchSig {
        let baseTitle: String
        let isAlternate: Bool
        let duration: TimeInterval
        let artists: Set<String>

        init(_ track: Track, customSeparators: [String]) {
            self.baseTitle = FuzzyMatcher.normalize(ArtistParser.parseTitleFeaturedCredit(track.title).baseTitle)
            self.isAlternate = DiscographyClassifier.isAlternateTrack(track)
            self.duration = track.duration
            let parsed = ArtistParser.parseArtists(from: track.artist, customSeparators: customSeparators)
                .filter { !ArtistParser.isGenericArtistName($0) }
                .map { ArtistParser.canonicalArtistKey($0) }
                .filter { !$0.isEmpty }
            self.artists = Set(parsed)
        }

        func matches(_ other: LocalTrackMatchSig) -> Bool {
            guard !baseTitle.isEmpty, baseTitle == other.baseTitle else { return false }
            guard isAlternate == other.isAlternate else { return false }
            if duration > 0 && other.duration > 0 && abs(duration - other.duration) > 5.0 { return false }
            if !artists.isEmpty && !other.artists.isEmpty && artists.isDisjoint(with: other.artists) { return false }
            return true
        }
    }

    /// Suppresses local duplicate albums and Singles/EPs whose tracks are already covered by a fuller album from the same artist.
    nonisolated private static func hideLocalDuplicateAlbums(
        _ albums: [Album],
        customSeparators: [String]
    ) -> (keptAlbums: [Album], suppressedTrackIDs: Set<UUID>) {
        guard albums.count > 1 else { return (albums, []) }

        nonisolated struct Entry {
            let index: Int
            let album: Album
            let artistKeys: Set<String>
            let normTitle: String
            let mergeTitle: String
            let trackSigs: [LocalTrackMatchSig]
            let rank: (Int, Int, Int, Int)
        }

        let entries: [Entry] = albums.enumerated().map { idx, album in
            let artists = ArtistParser.parseArtists(from: album.artist, customSeparators: customSeparators)
                .filter { !ArtistParser.isGenericArtistName($0) }
                .map { ArtistParser.canonicalArtistKey($0) }
                .filter { !$0.isEmpty }
            let trackCount = max(1, album.tracks.count)
            let avgBitrate = Int(album.tracks.reduce(0.0) { $0 + ($1.fileInfo?.bitRate ?? 0) } / Double(trackCount))
            let hasArt = (album.artworkKey?.isEmpty == false) ? 1 : 0
            let hasYear = ((album.resolvedYear ?? album.year ?? 0) > 0) ? 1 : 0
            return Entry(
                index: idx,
                album: album,
                artistKeys: Set(artists),
                normTitle: normalizeAlbumTitleForClustering(album.title),
                mergeTitle: normalizeAlbumTitleForMerge(album.title),
                trackSigs: album.tracks.map { LocalTrackMatchSig($0, customSeparators: customSeparators) },
                rank: (album.tracks.count, hasArt, hasYear, avgBitrate)
            )
        }

        let ordered = entries.sorted { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank > rhs.rank }
            return lhs.index < rhs.index
        }

        var keptIndices = Set<Int>()
        var keptByArtist: [String: [Entry]] = [:]
        var suppressedTrackIDs = Set<UUID>()

        for cand in ordered {
            guard !cand.trackSigs.isEmpty, !cand.artistKeys.isEmpty else {
                keptIndices.insert(cand.index)
                continue
            }

            var seenMain = Set<Int>()
            var isDuplicate = false

            for artistKey in cand.artistKeys {
                guard let candidates = keptByArtist[artistKey] else { continue }
                for main in candidates where seenMain.insert(main.index).inserted {
                    guard main.album.tracks.count >= cand.album.tracks.count else { continue }
                    let sameAlbum = (!cand.normTitle.isEmpty && main.normTitle == cand.normTitle)
                        || (!cand.mergeTitle.isEmpty && main.mergeTitle == cand.mergeTitle)
                    // Require matching album titles when suppressing full albums (7+ tracks) or same-size singles.
                    if (cand.album.tracks.count >= 7 || main.album.tracks.count == 1) && !sameAlbum { continue }
                    if main.album.tracks.count == cand.album.tracks.count && !sameAlbum { continue }

                    let allCovered = cand.trackSigs.allSatisfy { ct in
                        main.trackSigs.contains { mt in ct.matches(mt) }
                    }
                    if allCovered {
                        isDuplicate = true
                        break
                    }
                }
                if isDuplicate { break }
            }

            if isDuplicate {
                for track in cand.album.tracks {
                    suppressedTrackIDs.insert(track.id)
                }
            } else {
                keptIndices.insert(cand.index)
                for artistKey in cand.artistKeys {
                    keptByArtist[artistKey, default: []].append(cand)
                }
            }
        }

        guard !suppressedTrackIDs.isEmpty else { return (albums, []) }
        let keptAlbums = albums.enumerated().compactMap { keptIndices.contains($0.offset) ? $0.element : nil }
        return (keptAlbums, suppressedTrackIDs)
    }

    /// Local-library clustering (METADATA / FOLDER modes). Only receives local tracks.
    nonisolated private static func buildLocalAlbumsAndArtists(
        tracks: [Track],
        joinedArtists: [String],
        manualCollaborativeAlbumIDs: Set<String>,
        verifiedGoodDiffs: [MetadataDiff],
        downloadedMetadataCache: PersistentDownloadedMetadataCache,
        scanMethod: LibraryScanMethod,
        customSeparators: [String] = []
    ) -> AlbumsAndArtistsResult {
        var workingTracks = tracks
        let trackIndexByID: [UUID: Int] = Dictionary(workingTracks.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        var tracksModified = false

        // 1. Initial grouping strictly by Album (plus folder-grouped clustering for "Unknown Album" tracks)
        var albumTitleBuckets: [String: [TrackClusterItem]] = [:]
        var unknownAlbumFolderBuckets: [String: [TrackClusterItem]] = [:]

        func makeClusterItem(for track: Track, cleanFolder: String) -> TrackClusterItem {
            let parsedArtists = ArtistParser.parseArtists(from: track.artist, customSeparators: customSeparators)
                .map { ArtistParser.canonicalArtistKey($0) }
                .filter { !$0.isEmpty }
            let canonAlbArt = track.albumArtist.flatMap { raw -> String? in
                let k = ArtistParser.canonicalArtistKey(raw)
                return k.isEmpty ? nil : k
            }
            return TrackClusterItem(
                track: track,
                canonicalArtists: Set(parsedArtists),
                canonicalAlbumArtist: canonAlbArt,
                cleanFolder: cleanFolder,
                artworkKey: track.artworkKey
            )
        }

        for track in tracks {
            // FOLDER mode groups by the album directory
            if scanMethod == .folderHierarchy, let relPath = track.relativePath {
                let parsed = FolderPathMetadataParser.parse(relativePath: relPath)
                let folderKey = (track.folderID?.uuidString ?? "") + "_" + parsed.albumDirectory
                albumTitleBuckets[folderKey, default: []].append(makeClusterItem(for: track, cleanFolder: folderKey))
                continue
            }

            let trimmedAlbum = track.album.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanFolder = cleanFolderForTrack(url: track.url)

            if trimmedAlbum.isEmpty || trimmedAlbum.lowercased() == "unknown album" || trimmedAlbum.lowercased() == "unknown" {
                let unknownKey = cleanFolder.isEmpty ? "__no_folder__" : cleanFolder
                unknownAlbumFolderBuckets[unknownKey, default: []].append(makeClusterItem(for: track, cleanFolder: cleanFolder))
                continue
            }

            let baseNormAlbum = normalizeAlbumTitleForClustering(trimmedAlbum)
            albumTitleBuckets[baseNormAlbum, default: []].append(makeClusterItem(for: track, cleanFolder: cleanFolder))
        }

        let tBuild = Date()
        var rawAlbumClusters: [[Track]] = []

        func clusterBucket(_ itemsInBucket: [TrackClusterItem], matchFolder: Bool) {
            var subClusters: [[TrackClusterItem]] = []

            for item in itemsInBucket {
                var mergedIndices: [Int] = []
                for (idx, cluster) in subClusters.enumerated() {
                    let isRelated = cluster.contains { other in
                        // 1. Same directory/folder (for named albums)
                        if matchFolder && !item.cleanFolder.isEmpty && item.cleanFolder == other.cleanFolder {
                            return true
                        }
                        // 2. Shared artwork key (for named albums)
                        if matchFolder, let art = item.artworkKey, !art.isEmpty, let otherArt = other.artworkKey, !otherArt.isEmpty, art == otherArt {
                            return true
                        }
                        // 3. Shared album artist
                        if let albArt = item.canonicalAlbumArtist, !albArt.isEmpty, let otherAlb = other.canonicalAlbumArtist, !otherAlb.isEmpty, albArt == otherAlb {
                            return true
                        }
                        // 4. Overlapping artists
                        if !item.canonicalArtists.isDisjoint(with: other.canonicalArtists) {
                            return true
                        }
                        // 5. Cross-match albumArtist <-> track artist
                        if let albArt = item.canonicalAlbumArtist, !albArt.isEmpty, other.canonicalArtists.contains(albArt) {
                            return true
                        }
                        if let otherAlb = other.canonicalAlbumArtist, !otherAlb.isEmpty, item.canonicalArtists.contains(otherAlb) {
                            return true
                        }
                        return false
                    }

                    if isRelated {
                        mergedIndices.append(idx)
                    }
                }

                if mergedIndices.isEmpty {
                    subClusters.append([item])
                } else {
                    var combined: [TrackClusterItem] = [item]
                    for idx in mergedIndices.sorted(by: >) {
                        combined.append(contentsOf: subClusters.remove(at: idx))
                    }
                    subClusters.append(combined)
                }
            }

            rawAlbumClusters.append(contentsOf: subClusters.map { $0.map { $0.track } })
        }

        // Process named album title buckets and folder-grouped "Unknown Album" buckets
        for (_, itemsInBucket) in albumTitleBuckets {
            clusterBucket(itemsInBucket, matchFolder: true)
        }
        for (_, itemsInBucket) in unknownAlbumFolderBuckets {
            clusterBucket(itemsInBucket, matchFolder: false)
        }

        AppLogger.library.debug("REBUILD TIMING: album clustering \(String(format: "%.2f", Date().timeIntervalSince(tBuild)))s")
        var newAlbums: [Album] = []
        newAlbums.reserveCapacity(rawAlbumClusters.count)

        let compilationAlbumArtistTokens: Set<String> = ["various artists", "various artist", "various", "va", "v.a.", "v/a"]

        for groupTracks in rawAlbumClusters {
            guard let first = groupTracks.first else { continue }

            var seenTrackIDs = Set<UUID>()
            var uniqueClusterTracks: [Track] = []
            uniqueClusterTracks.reserveCapacity(groupTracks.count)
            for t in groupTracks {
                if seenTrackIDs.insert(t.id).inserted {
                    uniqueClusterTracks.append(t)
                }
            }

            // Deterministic majority album title (ignoring empty / "Unknown Album")
            var albumTitleCounts: [String: Int] = [:]
            for t in uniqueClusterTracks {
                let trimmed = t.album.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
                let lower = trimmed.lowercased()
                if !trimmed.isEmpty && lower != "unknown album" && lower != "unknown" {
                    albumTitleCounts[trimmed, default: 0] += 1
                }
            }
            let albumTitle: String = albumTitleCounts.max { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value < rhs.value }
                if lhs.key.count != rhs.key.count { return lhs.key.count > rhs.key.count }
                return lhs.key.localizedCaseInsensitiveCompare(rhs.key) == .orderedDescending
            }?.key ?? "Unknown Album"

            // Smart Display Artist determination: deterministic majority non-generic albumArtist, or explicit compilation
            var explicitAlbumArtistCounts: [String: Int] = [:]
            var hasExplicitCompilationTag = false
            for t in uniqueClusterTracks {
                guard let rawAA = t.albumArtist?.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines), !rawAA.isEmpty else { continue }
                let lowerAA = rawAA.lowercased()
                if compilationAlbumArtistTokens.contains(lowerAA) {
                    hasExplicitCompilationTag = true
                    continue
                }
                if !MetadataSanitizer.isUnknownArtist(rawAA) && !ArtistParser.isGenericArtistName(rawAA) {
                    explicitAlbumArtistCounts[rawAA, default: 0] += 1
                }
            }
            let explicitAlbumArtist: String? = explicitAlbumArtistCounts.max { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value < rhs.value }
                return ArtistParser.preferredArtistDisplayName(lhs.key, rhs.key) != lhs.key
            }?.key

            let displayArtist: String
            if explicitAlbumArtist == nil && hasExplicitCompilationTag {
                let distinctPrimaryArtists = Set(uniqueClusterTracks.compactMap { t -> String? in
                    let firstArt = ArtistParser.parseArtists(from: t.artist, customSeparators: customSeparators).first ?? t.artist
                    let k = ArtistParser.canonicalArtistKey(firstArt)
                    return k.isEmpty || ArtistParser.isGenericArtistName(firstArt) ? nil : k
                })
                if distinctPrimaryArtists.count >= 2 {
                    displayArtist = "Various Artists"
                } else {
                    let resolvedArtists = ArtistParser.resolveAlbumArtists(
                        for: uniqueClusterTracks,
                        explicitAlbumArtist: nil,
                        joinedArtists: joinedArtists,
                        customSeparators: customSeparators
                    )
                    displayArtist = ArtistParser.formatDisplayArtist(resolvedArtists)
                }
            } else {
                let resolvedArtists = ArtistParser.resolveAlbumArtists(
                    for: uniqueClusterTracks,
                    explicitAlbumArtist: explicitAlbumArtist,
                    joinedArtists: joinedArtists,
                    customSeparators: customSeparators
                )
                displayArtist = ArtistParser.formatDisplayArtist(resolvedArtists)
            }

            // Propagate artwork consensus across album tracks
            let albumArtworkKey = Album.computeConsensusArtworkKey(
                tracks: uniqueClusterTracks,
                fallbackKey: groupTracks.compactMap({ $0.artworkKey }).first(where: { !$0.isEmpty })
            )

            if let validArtworkKey = albumArtworkKey, !validArtworkKey.isEmpty {
                for i in 0..<uniqueClusterTracks.count {
                    if uniqueClusterTracks[i].artworkKey == nil || uniqueClusterTracks[i].artworkKey?.isEmpty == true {
                        uniqueClusterTracks[i] = uniqueClusterTracks[i].withArtworkKey(validArtworkKey)
                        if let globalIdx = trackIndexByID[uniqueClusterTracks[i].id] {
                            workingTracks[globalIdx] = workingTracks[globalIdx].withArtworkKey(validArtworkKey)
                            tracksModified = true
                        }
                    }
                }
            }

            // Determine release year from track consensus
            let trackYears = uniqueClusterTracks.compactMap { $0.year }.filter { $0 > 0 }
            let yearFrequencies = Dictionary(grouping: trackYears, by: { $0 }).mapValues { $0.count }
            let consensusYear: Int? = {
                if let mostFrequent = yearFrequencies.max(by: { $0.value < $1.value }) {
                    return mostFrequent.key
                }
                return uniqueClusterTracks.compactMap({ $0.year }).first(where: { $0 > 0 }) ?? first.year
            }()

            if let validConsensusYear = consensusYear, validConsensusYear > 0 {
                for i in 0..<uniqueClusterTracks.count {
                    if uniqueClusterTracks[i].year == nil || uniqueClusterTracks[i].year == 0 {
                        uniqueClusterTracks[i] = uniqueClusterTracks[i].withYear(validConsensusYear)
                        if let globalIdx = trackIndexByID[uniqueClusterTracks[i].id] {
                            workingTracks[globalIdx] = workingTracks[globalIdx].withYear(validConsensusYear)
                            tracksModified = true
                        }
                    }
                }
            }

            // Instant Album Artist Consensus Propagation
            let resolvedAlbumArtist = explicitAlbumArtist ?? (displayArtist.isEmpty || MetadataSanitizer.isUnknownArtist(displayArtist) ? nil : displayArtist)
            if let validAlbumArtist = resolvedAlbumArtist, !validAlbumArtist.isEmpty, !MetadataSanitizer.isUnknownArtist(validAlbumArtist) {
                for i in 0..<uniqueClusterTracks.count {
                    let trackArtist = uniqueClusterTracks[i].artist.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trackArtist.isEmpty || MetadataSanitizer.isUnknownArtist(trackArtist) {
                        uniqueClusterTracks[i] = uniqueClusterTracks[i].withArtist(validAlbumArtist)
                        if let globalIdx = trackIndexByID[uniqueClusterTracks[i].id] {
                            workingTracks[globalIdx] = workingTracks[globalIdx].withArtist(validAlbumArtist)
                            tracksModified = true
                        }
                    }
                }
            }

            let sortedAlbumTracks = uniqueClusterTracks.sorted(by: Album.areTracksInOrder)

            let groupKey: String? = {
                if scanMethod == .folderHierarchy, let firstRel = first.relativePath {
                    let parsed = FolderPathMetadataParser.parse(relativePath: firstRel)
                    return (first.folderID?.uuidString ?? "") + "_" + parsed.albumDirectory
                }
                return nil
            }()

            var genreCounts: [String: Int] = [:]
            for t in uniqueClusterTracks {
                if let g = t.genre?.trimmingCharacters(in: .whitespacesAndNewlines), !g.isEmpty {
                    genreCounts[g, default: 0] += 1
                }
            }
            let consensusGenre = genreCounts.max { $0.value < $1.value }?.key ?? first.genre

            let album = Album(
                title: albumTitle,
                artist: displayArtist.isEmpty ? "Unknown Artist" : displayArtist,
                year: consensusYear,
                genre: consensusGenre,
                artworkKey: albumArtworkKey,
                tracks: sortedAlbumTracks,
                groupKey: groupKey
            )
            newAlbums.append(album)
        }

        // Merge colliding album IDs instead of dropping tracks
        var uniqueAlbums: [Album] = []
        var albumIndexByID: [String: Int] = [:]
        uniqueAlbums.reserveCapacity(newAlbums.count)
        for album in newAlbums {
            if let existingIdx = albumIndexByID[album.id] {
                let existing = uniqueAlbums[existingIdx]
                var mergedTracks = existing.tracks
                var seenIDs = Set(mergedTracks.map(\.id))
                for track in album.tracks where seenIDs.insert(track.id).inserted {
                    mergedTracks.append(track)
                }
                uniqueAlbums[existingIdx] = Album(
                    title: existing.title,
                    artist: existing.artist,
                    year: existing.year ?? album.year,
                    genre: existing.genre ?? album.genre,
                    artworkKey: existing.artworkKey ?? album.artworkKey,
                    tracks: mergedTracks,
                    groupKey: existing.groupKey,
                    albumArtistKeys: existing.albumArtistKeys ?? album.albumArtistKeys,
                    featuredArtistKeys: existing.featuredArtistKeys ?? album.featuredArtistKeys,
                    sortName: existing.sortName ?? album.sortName
                )
            } else {
                albumIndexByID[album.id] = uniqueAlbums.count
                uniqueAlbums.append(album)
            }
        }

        // Apply manual collaborative albums if any exist
        if !manualCollaborativeAlbumIDs.isEmpty {
            for i in 0..<uniqueAlbums.count {
                if manualCollaborativeAlbumIDs.contains(uniqueAlbums[i].id) {
                    var distinctArtists: [String] = []
                    var seen = Set<String>()
                    for track in uniqueAlbums[i].tracks {
                        for a in ArtistParser.parseArtists(from: track.artist, customSeparators: customSeparators) {
                            let clean = a.trimmingCharacters(in: .whitespacesAndNewlines)
                            let canon = ArtistParser.canonicalArtistKey(clean)
                            if !canon.isEmpty && !ArtistParser.isGenericArtistName(clean) && seen.insert(canon).inserted {
                                distinctArtists.append(clean)
                            }
                        }
                    }
                    if !distinctArtists.isEmpty {
                        let unified = ArtistParser.formatDisplayArtist(distinctArtists)
                        let albTrackIDs = Set(uniqueAlbums[i].tracks.map { $0.id })
                        for tIdx in 0..<workingTracks.count {
                            if albTrackIDs.contains(workingTracks[tIdx].id) {
                                workingTracks[tIdx] = workingTracks[tIdx].withAlbumArtist(unified)
                                tracksModified = true
                            }
                        }
                        uniqueAlbums[i] = Album(
                            title: uniqueAlbums[i].title,
                            artist: unified,
                            year: uniqueAlbums[i].year,
                            genre: uniqueAlbums[i].genre,
                            artworkKey: uniqueAlbums[i].artworkKey,
                            tracks: uniqueAlbums[i].tracks.map { $0.withAlbumArtist(unified) }
                        )
                    }
                }
            }
        }

        let deduplicated = Self.hideLocalDuplicateAlbums(uniqueAlbums, customSeparators: customSeparators)
        let sortedAlbums = deduplicated.keptAlbums.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }

        AppLogger.library.debug("REBUILD TIMING: albums built \(String(format: "%.2f", Date().timeIntervalSince(tBuild)))s")
        // 2. High-Speed Inverted Index for Track -> Albums
        var trackIDToAlbumsMap: [UUID: [Album]] = [:]
        trackIDToAlbumsMap.reserveCapacity(workingTracks.count)
        for album in sortedAlbums {
            for track in album.tracks {
                trackIDToAlbumsMap[track.id, default: []].append(album)
            }
        }
        let suppressedDuplicateTrackIDs = deduplicated.suppressedTrackIDs.filter { trackIDToAlbumsMap[$0] == nil }

        // 3. Multi-Artist & Title Feature Extraction
        var verifiedArtistNames: [String: String] = [:]
        for diff in verifiedGoodDiffs {
            let parsed = ArtistParser.parseArtists(from: diff.onlineMetadata.artist)
            for a in parsed {
                let k = ArtistParser.canonicalArtistKey(a)
                if !k.isEmpty && !ArtistParser.isGenericArtistName(a) {
                    verifiedArtistNames[k] = a
                }
            }
        }
        for (_, record) in downloadedMetadataCache.recordsByFilePath {
            let parsed = ArtistParser.parseArtists(from: record.onlineMetadata.artist)
            for a in parsed {
                let k = ArtistParser.canonicalArtistKey(a)
                if !k.isEmpty && !ArtistParser.isGenericArtistName(a) {
                    verifiedArtistNames[k] = a
                }
            }
        }

        var artistTracksMap: [String: (variantCounts: [String: Int], tracks: [Track], seenTrackIDs: Set<UUID>)] = [:]

        for track in workingTracks where !suppressedDuplicateTrackIDs.contains(track.id) {
            let trackRawArtist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            let trackCanonical = ArtistParser.canonicalArtistKey(trackRawArtist)
            let albumRawArtist = track.albumArtist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let albumCanonical = ArtistParser.canonicalArtistKey(albumRawArtist)

            var matchedJoinedArtist: String? = nil
            for joinedRule in joinedArtists {
                let joinedCanonical = ArtistParser.canonicalArtistKey(joinedRule)
                if trackCanonical == joinedCanonical || albumCanonical == joinedCanonical {
                    matchedJoinedArtist = joinedRule
                    break
                }
                let joinedParts = ArtistParser.parseArtists(from: joinedRule, customSeparators: customSeparators).map { ArtistParser.canonicalArtistKey($0) }
                if joinedParts.count > 1 {
                    let trackParts = ArtistParser.parseArtists(from: trackRawArtist, customSeparators: customSeparators).map { ArtistParser.canonicalArtistKey($0) }
                    let albumParts = ArtistParser.parseArtists(from: albumRawArtist, customSeparators: customSeparators).map { ArtistParser.canonicalArtistKey($0) }
                    if Set(joinedParts).isSubset(of: Set(trackParts)) || (!albumParts.isEmpty && Set(joinedParts).isSubset(of: Set(albumParts))) {
                        matchedJoinedArtist = joinedRule
                        break
                    }
                }
            }

            let allTrackArtists: [String]
            if let joined = matchedJoinedArtist {
                allTrackArtists = [joined]
            } else {
                allTrackArtists = ArtistParser.allArtists(
                    forTitle: track.title,
                    artist: track.artist,
                    albumArtist: track.albumArtist,
                    customSeparators: customSeparators
                )
            }

            for artistName in allTrackArtists {
                if ArtistParser.isGenericArtistName(artistName) {
                    continue
                }
                let canonicalKey = ArtistParser.canonicalArtistKey(artistName)
                guard !canonicalKey.isEmpty else { continue }

                // Mutate in place so the artist's track array isn't copied on every track (was O(n^2)).
                let emptyEntry: (variantCounts: [String: Int], tracks: [Track], seenTrackIDs: Set<UUID>) = (variantCounts: [:], tracks: [], seenTrackIDs: [])
                if artistTracksMap[canonicalKey, default: emptyEntry].seenTrackIDs.insert(track.id).inserted {
                    artistTracksMap[canonicalKey, default: emptyEntry].tracks.append(track)
                }
                artistTracksMap[canonicalKey, default: emptyEntry].variantCounts[artistName, default: 0] += 1
            }
        }

        AppLogger.library.debug("REBUILD TIMING: artist grouping \(String(format: "%.2f", Date().timeIntervalSince(tBuild)))s")
        // 4. Instantaneous Artist Synthesis using Inverted Track-to-Album Map
        var newArtists: [Artist] = []
        newArtists.reserveCapacity(artistTracksMap.count)

        for (canonicalKey, artistData) in artistTracksMap {
            let sortedVariants = artistData.variantCounts.sorted { lhs, rhs in
                if lhs.value != rhs.value {
                    return lhs.value > rhs.value
                }
                return ArtistParser.preferredArtistDisplayName(lhs.key, rhs.key) == lhs.key
            }
            let localMajorityName = sortedVariants.first?.key ?? verifiedArtistNames[canonicalKey] ?? "Unknown Artist"
            let artistName = !localMajorityName.isEmpty ? localMajorityName : (verifiedArtistNames[canonicalKey] ?? "Unknown Artist")
            if ArtistParser.isGenericArtistName(artistName) {
                continue
            }
            let artistTracks = artistData.tracks

            var seenRelevantAlbumIDs = Set<String>()
            var relevantAlbums: [Album] = []
            for track in artistTracks {
                if let albumsForTrack = trackIDToAlbumsMap[track.id] {
                    for alb in albumsForTrack {
                        if seenRelevantAlbumIDs.insert(alb.id).inserted {
                            relevantAlbums.append(alb)
                        }
                    }
                }
            }

            let artist = Artist(
                name: artistName,
                albums: relevantAlbums,
                tracks: artistTracks,
                joinedArtists: joinedArtists
            )
            newArtists.append(artist)
        }

        let sortedArtists = newArtists.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }

        // 5. Build instantaneous O(1) lookup index with canonical key aliases
        var lookup: [String: Artist] = [:]
        lookup.reserveCapacity(sortedArtists.count * 4)
        for artist in sortedArtists {
            let lower = artist.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let canon = ArtistParser.canonicalArtistKey(artist.name)
            lookup[lower] = artist
            lookup[canon] = artist
            lookup[artist.id] = artist
        }
        for (canonicalKey, artistData) in artistTracksMap {
            if let matched = lookup[canonicalKey] {
                for variant in artistData.variantCounts.keys {
                    let vLower = variant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let vCanon = ArtistParser.canonicalArtistKey(variant)
                    lookup[vLower] = matched
                    lookup[vCanon] = matched
                }
            }
        }

        AppLogger.library.debug("REBUILD TIMING: total \(String(format: "%.2f", Date().timeIntervalSince(tBuild)))s")
        return AlbumsAndArtistsResult(
            tracks: workingTracks,
            albums: sortedAlbums,
            artists: sortedArtists,
            artistLookupIndex: lookup
        )
    }

    @ObservationIgnored private var rebuildTask: Task<Void, Never>? = nil
    @ObservationIgnored private var pendingRebuild: Bool = false
    @ObservationIgnored private var reorganizeGeneration: Int = 0
    @ObservationIgnored private var pendingRepositoryPatchIDs = Set<UUID>()

    /// Rebuilds albums, artists, and indexes off-main-actor in Task.detached with back-to-back coalescing.
    public func rebuildAlbumsAndArtists() {
        if rebuildTask != nil {
            pendingRebuild = true
            return
        }

        let tracksToBuild = self.tracks
        let startTracksGeneration = self.tracksMutationGeneration
        let verifiedGoodDiffs = self.verifiedGoodDiffs
        let downloadedMetadataCache = self.downloadedMetadataCache
        let settingsSnapshot = self.settings
        let persist = !self.isInitialLoading

        rebuildTask = Task { @MainActor [weak self] in
            // Rebuild through the repository (persisted source of truth, off the main actor) so in-memory
            // edits/removals survive relaunch and later change sets.
            // (While the initial load is still running the store may hold only a preview subset, so
            // never replace the repository's tracks then; build locally as before.)
            let res: (tracks: [Track], albums: [Album], artists: [Artist], lookup: [String: Artist])
            if persist {
                let state = await LibraryRepository.shared.replaceAllTracks(
                    tracksToBuild,
                    settings: settingsSnapshot,
                    verifiedGoodDiffs: verifiedGoodDiffs,
                    downloadedMetadataCache: downloadedMetadataCache
                )
                res = (state.tracks, state.albums, state.artists, state.artistLookupIndex)
            } else {
                let built = await Task.detached(priority: .userInitiated) {
                    Self.buildAlbumsAndArtists(
                        tracks: tracksToBuild,
                        joinedArtists: settingsSnapshot.joinedArtists,
                        manualCollaborativeAlbumIDs: settingsSnapshot.manualCollaborativeAlbumIDs,
                        originalAlbumArtistsByTrackID: settingsSnapshot.originalAlbumArtistsByTrackID,
                        verifiedGoodDiffs: verifiedGoodDiffs,
                        downloadedMetadataCache: downloadedMetadataCache,
                        scanMethod: settingsSnapshot.libraryScanMethod,
                        serverSourceOrder: settingsSnapshot.serverSources.map(\.id),
                        albumMergeGroups: settingsSnapshot.albumMergeGroups,
                        customArtistSeparators: settingsSnapshot.customArtistSeparators
                    )
                }.value
                res = (built.tracks, built.albums, built.artists, built.artistLookupIndex)
            }

            guard let self else { return }
            self.rebuildTask = nil

            if self.tracksMutationGeneration != startTracksGeneration {
                // `self.tracks` was mutated while this rebuild ran (e.g. hiding duplicates or syncing);
                // discard stale results so removed/hidden tracks are never restored.
                self.pendingRebuild = false
                self.rebuildAlbumsAndArtists()
                return
            }

            let previousAlbumsByID = self.albumsByID
            self.tracks = res.tracks
            self.albums = res.albums
            self.artists = res.artists
            self.artistLookupIndex = res.lookup
            self.rebuildAlbumLookups()
            self.reconcileRecentAndPinnedItems(previousAlbumsByID: previousAlbumsByID)
            self.invalidateSortedCaches()
            self.enqueueSearchDelta(albums: res.albums, artists: res.artists)
            if persist { self.saveLibrary() }

            if self.pendingRebuild {
                self.pendingRebuild = false
                self.rebuildAlbumsAndArtists()
            }
        }
    }

    /// Patches albums and artists in place for a single-track modification without full library rebuild.
    public func patchTrackInPlace(_ updatedTrack: Track) {
        guard let idx = self.tracks.firstIndex(where: { $0.id == updatedTrack.id }) else { return }
        let oldTrack = self.tracks[idx]

        // 1. Update tracks array (+ O(1) lookup)
        self.tracks[idx] = updatedTrack
        self.tracksByID[updatedTrack.id] = updatedTrack

        // 2. Patch albums in place
        for aIdx in 0..<self.albums.count {
            if let tIdx = self.albums[aIdx].tracks.firstIndex(where: { $0.id == updatedTrack.id }) {
                var updatedAlbumTracks = self.albums[aIdx].tracks
                updatedAlbumTracks[tIdx] = updatedTrack
                self.albums[aIdx] = self.albums[aIdx].withTracks(updatedAlbumTracks)
            }
        }

        // 3. Patch artists in place
        for artIdx in 0..<self.artists.count {
            var artistModified = false
            var updatedArtistTracks = self.artists[artIdx].tracks
            if let tIdx = updatedArtistTracks.firstIndex(where: { $0.id == updatedTrack.id }) {
                updatedArtistTracks[tIdx] = updatedTrack
                artistModified = true
            }

            var updatedArtistAlbums = self.artists[artIdx].albums
            for albIdx in 0..<updatedArtistAlbums.count {
                if let tIdx = updatedArtistAlbums[albIdx].tracks.firstIndex(where: { $0.id == updatedTrack.id }) {
                    var albTracks = updatedArtistAlbums[albIdx].tracks
                    albTracks[tIdx] = updatedTrack
                    updatedArtistAlbums[albIdx] = updatedArtistAlbums[albIdx].withTracks(albTracks)
                    artistModified = true
                }
            }

            if artistModified {
                let oldArtist = self.artists[artIdx]
                self.artists[artIdx] = oldArtist.withContent(
                    albums: updatedArtistAlbums,
                    tracks: updatedArtistTracks,
                    joinedArtists: self.settings.joinedArtists
                )
                self.artistLookupIndex[oldArtist.id] = self.artists[artIdx]
            }
        }

        // 4. Invalidate sorted caches & apply delta to SearchEngine ONLY if searchable metadata changed
        invalidateSortedCaches()
        let searchableMetadataChanged = (oldTrack.title != updatedTrack.title) ||
            (oldTrack.artist != updatedTrack.artist) ||
            (oldTrack.album != updatedTrack.album) ||
            (oldTrack.genre != updatedTrack.genre) ||
            (oldTrack.searchTokens != updatedTrack.searchTokens)

        if searchableMetadataChanged {
            enqueueSearchDelta(updatedTracks: [updatedTrack])
        }

        // 5. Persist the patch through the repository (coalesced; no regrouping)
        schedulePatchPersistence(for: updatedTrack.id)
    }

    /// Coalesces in-place track patches into one repository update so they survive relaunch/rescans.
    private func schedulePatchPersistence(for trackID: UUID) {
        let shouldSchedule = pendingRepositoryPatchIDs.isEmpty
        pendingRepositoryPatchIDs.insert(trackID)
        guard shouldSchedule else { return }

        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self else { return }
            guard !self.isInitialLoading else {
                self.pendingRepositoryPatchIDs.removeAll()
                return
            }
            let ids = self.pendingRepositoryPatchIDs
            self.pendingRepositoryPatchIDs.removeAll()
            let updated = ids.compactMap { self.tracksByID[$0] }
            guard !updated.isEmpty else { return }
            await LibraryRepository.shared.upsertTracksPreservingStructure(
                updated,
                albums: self.albums,
                artists: self.artists,
                lookup: self.artistLookupIndex
            )
            self.saveLibrary()
        }
    }

    public func enqueueSearchDelta(
        insertedTracks: [Track] = [],
        removedTrackIDs: Set<UUID> = [],
        updatedTracks: [Track] = [],
        albums: [Album]? = nil,
        artists: [Artist]? = nil,
        playlists: [Playlist]? = nil
    ) {
        for t in insertedTracks {
            pendingDeltaInsertedTracks[t.id] = t
            pendingDeltaRemovedTrackIDs.remove(t.id)
            pendingDeltaUpdatedTracks.removeValue(forKey: t.id)
        }
        for id in removedTrackIDs {
            pendingDeltaRemovedTrackIDs.insert(id)
            pendingDeltaInsertedTracks.removeValue(forKey: id)
            pendingDeltaUpdatedTracks.removeValue(forKey: id)
        }
        for t in updatedTracks {
            if pendingDeltaInsertedTracks[t.id] != nil {
                pendingDeltaInsertedTracks[t.id] = t
            } else {
                pendingDeltaUpdatedTracks[t.id] = t
            }
        }
        if let albums {
            self.pendingDeltaAlbums = albums
        }
        if let artists {
            self.pendingDeltaArtists = artists
        }
        if let playlists {
            self.pendingDeltaPlaylists = playlists
        }

        searchDeltaDebounceTask?.cancel()
        searchDeltaDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled, let self else { return }

            let inserted = Array(self.pendingDeltaInsertedTracks.values)
            let removed = self.pendingDeltaRemovedTrackIDs
            let updated = Array(self.pendingDeltaUpdatedTracks.values)
            let albums = self.pendingDeltaAlbums
            let artists = self.pendingDeltaArtists
            let playlists = self.pendingDeltaPlaylists

            self.pendingDeltaInsertedTracks.removeAll()
            self.pendingDeltaRemovedTrackIDs.removeAll()
            self.pendingDeltaUpdatedTracks.removeAll()
            self.pendingDeltaAlbums = nil
            self.pendingDeltaArtists = nil
            self.pendingDeltaPlaylists = nil

            self.buildSearchIndex(immediate: false)
            self.searchIndexVersion += 1
            self.invalidateSortedCaches()
        }
    }

    /// Incremental track changes applied to library search index.
    public func applyTrackChanges(
        inserted: [Track] = [],
        updated: [Track] = [],
        removedIDs: Set<UUID> = [],
        updatedAlbums: [Album] = [],
        updatedArtists: [Artist] = []
    ) {
        buildSearchIndex(immediate: false)
        searchIndexVersion += 1
        invalidateSortedCaches()
    }

    /// Asynchronously warms the search engine index.
    public func warmSearchIndex(immediate: Bool = false) {
        buildSearchIndex(immediate: immediate)
    }

    /// Builds or updates the SearchEngine index with debouncing.
    public func buildSearchIndex(immediate: Bool = false) {
        warmSearchIndexDebounceTask?.cancel()
        let searchCtx = SearchContext(
            tracksByID: self.tracksByID,
            albumsByID: self.albumsByID,
            artists: self.artists,
            artistLookupIndex: self.artistLookupIndex,
            playlists: self.playlists,
            joinedArtists: self.settings.joinedArtists
        )
        let pl = self.playlists

        if immediate {
            Task.detached(priority: .userInitiated) {
                let entries = await LibraryRepository.shared.currentSearchEntries
                if !entries.tracks.isEmpty {
                    SearchEngine.shared.updateIndex(searchEntries: entries, playlists: pl, context: searchCtx)
                } else {
                    let tracksCopy = Array(searchCtx.tracksByID.values)
                    let albumsCopy = Array(searchCtx.albumsByID.values)
                    SearchEngine.shared.updateIndex(tracks: tracksCopy, albums: albumsCopy, artists: searchCtx.artists, playlists: pl, context: searchCtx)
                }
            }
            return
        }

        warmSearchIndexDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, let self = self else { return }
            let plCopy = self.playlists
            let ctxCopy = SearchContext(
                tracksByID: self.tracksByID,
                albumsByID: self.albumsByID,
                artists: self.artists,
                artistLookupIndex: self.artistLookupIndex,
                playlists: self.playlists,
                joinedArtists: self.settings.joinedArtists
            )
            Task.detached(priority: .utility) {
                let entries = await LibraryRepository.shared.currentSearchEntries
                if !entries.tracks.isEmpty {
                    SearchEngine.shared.updateIndex(searchEntries: entries, playlists: plCopy, context: ctxCopy)
                } else {
                    let tracksCopy = Array(ctxCopy.tracksByID.values)
                    let albumsCopy = Array(ctxCopy.albumsByID.values)
                    SearchEngine.shared.updateIndex(tracks: tracksCopy, albums: albumsCopy, artists: ctxCopy.artists, playlists: plCopy, context: ctxCopy)
                }
            }
        }
    }

    // Extract primary artist name
    private func extractPrimaryArtistName(from rawArtist: String) -> String {
        // Primary artist name
        var artist = rawArtist.trimmingCharacters(in: .whitespacesAndNewlines)
        // Feature separators
        let featureSeparators = [" feat. ", " feat ", " ft. ", " ft ", " featuring ", " with ", " vs. ", " vs "]
        for sep in featureSeparators {
            if let range = artist.range(of: sep, options: .caseInsensitive) {
                artist = String(artist[..<range.lowerBound])
            }
        }
        return artist.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Sort tracks
    nonisolated public static func sortTracks(_ list: [Track], by option: TrackSortOption, isReversed: Bool, playCounts: [UUID: Int] = [:]) -> [Track] {
        let sorted: [Track]
        switch option {
        case .title:
            sorted = list.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == (isReversed ? .orderedDescending : .orderedAscending) }
        case .artist:
            sorted = list.sorted {
                if $0.artist != $1.artist {
                    return $0.artist.localizedCaseInsensitiveCompare($1.artist) == (isReversed ? .orderedDescending : .orderedAscending)
                }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .album:
            sorted = list.sorted {
                if $0.album != $1.album {
                    return $0.album.localizedCaseInsensitiveCompare($1.album) == (isReversed ? .orderedDescending : .orderedAscending)
                }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .duration:
            sorted = list.sorted { isReversed ? $0.duration > $1.duration : $0.duration < $1.duration }
        case .plays:
            sorted = list.sorted {
                let p0 = playCounts[$0.id] ?? 0
                let p1 = playCounts[$1.id] ?? 0
                if p0 != p1 {
                    return isReversed ? p0 < p1 : p0 > p1
                }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .newest:
            sorted = list.sorted { t1, t2 in
                let d1 = max(t1.dateAdded, t1.fileInfo?.creationDate ?? .distantPast)
                let d2 = max(t2.dateAdded, t2.fileInfo?.creationDate ?? .distantPast)
                if d1 != d2 {
                    return isReversed ? (d1 < d2) : (d1 > d2)
                }
                return t1.title.localizedCaseInsensitiveCompare(t2.title) == .orderedAscending
            }
        }
        return sorted
    }

    /// Unsorted Library track list (current source selection, duplicates hidden when enabled) that the track sort runs on.
    private func trackSortSource() -> [Track] {
        if settings.autoHideDuplicates && !duplicateGroups.isEmpty {
            let hiddenTrackIDs = Set(duplicateGroups.flatMap { $0.duplicateCandidates.map { $0.track.id } })
            return activeTracks.filter { !hiddenTrackIDs.contains($0.id) }
        }
        return activeTracks
    }

    /// Starts the background track sort as soon as the library changes, instead of lazily on the first
    /// read of `filteredTracks`, so the Tracks list is already sorted when the Library is opened.
    private func prewarmTrackSort() {
        guard cachedSortedTracks == nil else { return }
        scheduleBackgroundTrackSort(trackSortSource())
    }

    private func scheduleBackgroundTrackSort(_ sourceList: [Track]) {
        let token = trackSortInvalidation
        guard pendingTrackSortToken != token else { return }
        pendingTrackSortToken = token
        let option = trackSortOption
        let isReversed = isTrackSortReversed
        let counts = playCounts
        Task { [weak self] in
            let sorted = await Task.detached(priority: .userInitiated) {
                LibraryStore.sortTracksUsingPrecomputedKeys(sourceList, by: option, isReversed: isReversed, playCounts: counts)
            }.value
            guard let self, self.trackSortInvalidation == token else { return }
            self.cachedSortedTracks = sorted
            self.lastSortedTracks = sorted
            self.sortedTracksVersion &+= 1
        }
    }

    /// Same ordering as `sortTracks`, but extracts each sort key once up front and sorts indices,
    /// so the comparator never copies `Track` values.
    nonisolated public static func sortTracksUsingPrecomputedKeys(_ list: [Track], by option: TrackSortOption, isReversed: Bool, playCounts: [UUID: Int] = [:]) -> [Track] {
        let primaryOrder: ComparisonResult = isReversed ? .orderedDescending : .orderedAscending
        let titles = list.map(\.title)
        var order = Array(list.indices)
        switch option {
        case .title:
            order.sort { titles[$0].localizedCaseInsensitiveCompare(titles[$1]) == primaryOrder }
        case .artist, .album:
            let keys = option == .artist ? list.map(\.artist) : list.map(\.album)
            order.sort {
                if keys[$0] != keys[$1] {
                    return keys[$0].localizedCaseInsensitiveCompare(keys[$1]) == primaryOrder
                }
                return titles[$0].localizedCaseInsensitiveCompare(titles[$1]) == .orderedAscending
            }
        case .duration:
            let durations = list.map(\.duration)
            order.sort { isReversed ? durations[$0] > durations[$1] : durations[$0] < durations[$1] }
        case .plays:
            let plays = list.map { playCounts[$0.id] ?? 0 }
            order.sort {
                if plays[$0] != plays[$1] {
                    return isReversed ? plays[$0] < plays[$1] : plays[$0] > plays[$1]
                }
                return titles[$0].localizedCaseInsensitiveCompare(titles[$1]) == .orderedAscending
            }
        case .newest:
            let dates = list.map { max($0.dateAdded, $0.fileInfo?.creationDate ?? .distantPast) }
            order.sort {
                if dates[$0] != dates[$1] {
                    return isReversed ? (dates[$0] < dates[$1]) : (dates[$0] > dates[$1])
                }
                return titles[$0].localizedCaseInsensitiveCompare(titles[$1]) == .orderedAscending
            }
        }
        return order.map { list[$0] }
    }

    private func sortTracks(_ list: [Track], by option: TrackSortOption, isReversed: Bool) -> [Track] {
        Self.sortTracks(list, by: option, isReversed: isReversed, playCounts: self.playCounts)
    }

    // Sort artists
    private func sortArtists(_ list: [Artist], by option: ArtistSortOption, isReversed: Bool) -> [Artist] {
        switch option {
        case .name:
            return list.sorted { ($0.sortName ?? $0.name).localizedCaseInsensitiveCompare($1.sortName ?? $1.name) == (isReversed ? .orderedDescending : .orderedAscending) }
        case .most:
            return list.sorted {
                if $0.tracks.count != $1.tracks.count {
                    return isReversed ? ($0.tracks.count < $1.tracks.count) : ($0.tracks.count > $1.tracks.count)
                }
                return ($0.sortName ?? $0.name).localizedCaseInsensitiveCompare($1.sortName ?? $1.name) == .orderedAscending
            }
        case .newest:
            let artistDates = Dictionary(list.map { artist in
                let maxDate = artist.tracks.map { max($0.dateAdded, $0.fileInfo?.creationDate ?? .distantPast) }.max() ?? .distantPast
                return (artist.id, maxDate)
            }, uniquingKeysWith: { max($0, $1) })
            return list.sorted { a1, a2 in
                let d1 = artistDates[a1.id] ?? .distantPast
                let d2 = artistDates[a2.id] ?? .distantPast
                if d1 != d2 {
                    return isReversed ? (d1 < d2) : (d1 > d2)
                }
                return (a1.sortName ?? a1.name).localizedCaseInsensitiveCompare(a2.sortName ?? a2.name) == .orderedAscending
            }
        }
    }

    // Sort albums
    private func sortAlbums(_ list: [Album], by option: AlbumSortOption, isReversed: Bool) -> [Album] {
        switch option {
        case .title:
            return list.sorted { ($0.sortName ?? $0.title).localizedCaseInsensitiveCompare($1.sortName ?? $1.title) == (isReversed ? .orderedDescending : .orderedAscending) }
        case .most:
            return list.sorted {
                if $0.tracks.count != $1.tracks.count {
                    return isReversed ? ($0.tracks.count < $1.tracks.count) : ($0.tracks.count > $1.tracks.count)
                }
                return ($0.sortName ?? $0.title).localizedCaseInsensitiveCompare($1.sortName ?? $1.title) == .orderedAscending
            }
        case .artist:
            return list.sorted {
                if $0.artist != $1.artist {
                    return $0.artist.localizedCaseInsensitiveCompare($1.artist) == (isReversed ? .orderedDescending : .orderedAscending)
                }
                return ($0.sortName ?? $0.title).localizedCaseInsensitiveCompare($1.sortName ?? $1.title) == .orderedAscending
            }
        case .duration:
            return list.sorted {
                if $0.totalDuration != $1.totalDuration {
                    return isReversed ? ($0.totalDuration < $1.totalDuration) : ($0.totalDuration > $1.totalDuration)
                }
                return ($0.sortName ?? $0.title).localizedCaseInsensitiveCompare($1.sortName ?? $1.title) == .orderedAscending
            }
        case .newest:
            let albumDates = Dictionary(list.map { album in
                let maxDate = album.tracks.map { max($0.dateAdded, $0.fileInfo?.creationDate ?? .distantPast) }.max() ?? .distantPast
                return (album.id, maxDate)
            }, uniquingKeysWith: { max($0, $1) })
            return list.sorted { a1, a2 in
                let d1 = albumDates[a1.id] ?? .distantPast
                let d2 = albumDates[a2.id] ?? .distantPast
                if d1 != d2 {
                    return isReversed ? (d1 < d2) : (d1 > d2)
                }
                return (a1.sortName ?? a1.title).localizedCaseInsensitiveCompare(a2.sortName ?? a2.title) == .orderedAscending
            }
        }
    }

    // Sort playlists
    private func sortPlaylists(_ list: [Playlist], by option: PlaylistSortOption, isReversed: Bool) -> [Playlist] {
        switch option {
        case .name:
            return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == (isReversed ? .orderedDescending : .orderedAscending) }
        case .most:
            return list.sorted {
                if $0.trackIDs.count != $1.trackIDs.count {
                    return isReversed ? ($0.trackIDs.count < $1.trackIDs.count) : ($0.trackIDs.count > $1.trackIDs.count)
                }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        }
    }

    // MARK: - Duplicate Resolution Operations

    /// Re-evaluates all indexed tracks to detect duplicate clusters.
    public func recalculateDuplicates() async {
        // Evaluate only local non-excluded tracks (online server sources are strictly excluded)
        let localTracks = tracks.filter { !$0.isJellyfinItem && $0.metadataSource != .server && !isTrackExcludedFromTagEnrichment($0) }
        let groups = await DuplicateDetectionService.shared.analyzeDuplicates(in: localTracks, customSeparators: settings.customArtistSeparators)
        self.duplicateGroups = groups
        saveDuplicates()
    }

    /// Sets the preferred primary track for a given duplicate group.
    public func resolveDuplicate(groupID: String, selectedPrimaryTrackID: UUID) {
        // Ensure preconditions are met before proceeding
        guard let idx = duplicateGroups.firstIndex(where: { $0.id == groupID }) else { return }
        duplicateGroups[idx].selectedPrimaryTrackID = selectedPrimaryTrackID
        saveDuplicates()
    }

    /// Automatically sets all duplicate groups to use their recommended (highest scoring) primary candidate.
    public func autoResolveAllDuplicates() {
        for i in 0..<duplicateGroups.count {
            if let rec = duplicateGroups[i].candidates.first(where: { $0.isRecommended }) {
                duplicateGroups[i].selectedPrimaryTrackID = rec.track.id
            }
        }
        saveDuplicates()
    }

    /// Deletes duplicate files from disk and removes them from the library.
    public func deleteDuplicateTracks(tracksToDelete: [Track]) async -> (successCount: Int, failedCount: Int) {
        // Success count
        var successCount = 0
        // Failed count
        var failedCount = 0
        // Unique identifier for deleted i ds
        var deletedIDs = Set<UUID>()

        for track in tracksToDelete {
            // Strictly local files only: never delete or touch online server tracks
            guard !track.isJellyfinItem && track.metadataSource != .server else {
                continue
            }

            // File system location for file url
            let fileURL = track.url
            // Deleted
            var deleted = false

            do {
                if fileManager.fileExists(atPath: fileURL.path) {
                    #if os(macOS) || os(iOS)
                    try fileManager.trashItem(at: fileURL, resultingItemURL: nil)
                    deleted = true
                    #else
                    try fileManager.removeItem(at: fileURL)
                    deleted = true
                    #endif
                } else {
                    deleted = true
                }
            } catch {
                do {
                    try fileManager.removeItem(at: fileURL)
                    deleted = true
                } catch {
                    AppLogger.storage.error("Failed to delete file at \(fileURL.path): \(error.localizedDescription)")
                    failedCount += 1
                }
            }

            if deleted {
                successCount += 1
                deletedIDs.insert(track.id)
            }
        }

        if !deletedIDs.isEmpty {
            for track in tracksToDelete {
                if !track.isJellyfinItem && track.metadataSource != .server {
                    self.settings.removedTrackPaths.insert(track.url.standardizedFileURL.path)
                }
            }
            self.tracks.removeAll { deletedIDs.contains($0.id) }
            for i in 0..<playlists.count {
                playlists[i].trackIDs.removeAll { deletedIDs.contains($0) }
            }
            rebuildAlbumsAndArtists()
            await recalculateDuplicates()
            self.settings.totalScannedFiles = self.tracks.count
            saveLibrary()
            savePlaylists()
            saveSettings()
            hiddenItemsDidChange()
        }

        return (successCount, failedCount)
    }

    /// Deletes a single audio file from disk and the library.
    public func deleteSingleTrackFile(track: Track) async -> Bool {
        // Res
        let res = await deleteDuplicateTracks(tracksToDelete: [track])
        return res.successCount > 0
    }

    /// Removes a track from the app's library and hides it, while leaving the audio file intact on disk or server.
    public func removeTrackFromLibrary(track: Track) {
        // Keep a copy (metadata + playlist slots) so it can be listed and returned from Settings > Sources > HIDDEN
        recordHiddenTracks([track], album: nil)
        if track.isJellyfinItem || track.metadataSource == .server {
            if let itemId = track.jellyfinItemId ?? JellyfinPlaybackReporter.extractItemId(from: track) {
                self.settings.removedJellyfinItemIDs.insert(itemId)
            }
            JellyfinDownloadManager.shared.deleteDownload(trackId: track.id)
        } else {
            let path = track.url.standardizedFileURL.path
            self.settings.removedTrackPaths.insert(path)
        }
        self.tracks.removeAll { $0.id == track.id }
        for i in 0..<playlists.count {
            playlists[i].trackIDs.removeAll { $0 == track.id }
        }
        rebuildAlbumsAndArtists()
        Task {
            await recalculateDuplicates()
        }
        self.settings.totalScannedFiles = self.tracks.count
        saveLibrary()
        savePlaylists()
        saveSettings()
    }

    /// Hides a track from the library and persists its exclusion so it does not reappear on scans.
    public func hideTrack(_ track: Track) {
        removeTrackFromLibrary(track: track)
    }

    /// Hides every track of an album in one pass (single rebuild and save), persisting the exclusions like `hideTrack`.
    public func hideAlbum(_ album: Album) {
        let albumTracks = album.tracks
        guard !albumTracks.isEmpty else { return }
        // One HIDDEN row for the whole album (RETURN brings back all its tracks)
        recordHiddenTracks(albumTracks, album: album)
        var removedIDs = Set<UUID>()
        for track in albumTracks {
            removedIDs.insert(track.id)
            if track.isJellyfinItem || track.metadataSource == .server {
                if let itemId = track.jellyfinItemId ?? JellyfinPlaybackReporter.extractItemId(from: track) {
                    self.settings.removedJellyfinItemIDs.insert(itemId)
                }
                JellyfinDownloadManager.shared.deleteDownload(trackId: track.id)
            } else {
                self.settings.removedTrackPaths.insert(track.url.standardizedFileURL.path)
            }
        }
        self.tracks.removeAll { removedIDs.contains($0.id) }
        for i in 0..<playlists.count {
            playlists[i].trackIDs.removeAll { removedIDs.contains($0) }
        }
        rebuildAlbumsAndArtists()
        Task {
            await recalculateDuplicates()
        }
        self.settings.totalScannedFiles = self.tracks.count
        saveLibrary()
        savePlaylists()
        saveSettings()
    }

    /// Permanently deletes a track from the remote Jellyfin server, removes local downloads, and purges it from the library.
    public func deleteJellyfinTrack(_ track: Track) async throws {
        // The song's own server only (folderID = source ID); never another linked server.
        let server = settings.serverSources.first(where: { $0.id == track.folderID })
        if let itemId = track.jellyfinItemId ?? JellyfinPlaybackReporter.extractItemId(from: track) {
            // Only Jellyfin exposes item deletion; other servers just hide the item from this library.
            if let server, server.kind == .jellyfin {
                try await JellyfinClient.shared.deleteItem(itemId: itemId, serverLink: server)
            }
            self.settings.removedJellyfinItemIDs.insert(itemId)
            if let server, server.kind == .jellyfin {
                // Really deleted on the server: never listed under HIDDEN
                recordDeletedServerItemID(itemId)
                hiddenItemsDidChange()
            } else {
                // Other servers keep the file, so this is a hide: list it under HIDDEN
                recordHiddenTracks([track], album: nil)
            }
        }
        JellyfinDownloadManager.shared.deleteDownload(trackId: track.id)
        self.tracks.removeAll { $0.id == track.id }
        for i in 0..<playlists.count {
            playlists[i].trackIDs.removeAll { $0 == track.id }
        }
        rebuildAlbumsAndArtists()
        await recalculateDuplicates()
        self.settings.totalScannedFiles = self.tracks.count
        saveLibrary()
        savePlaylists()
        saveSettings()
    }

    // MARK: - Online Metadata Enrichment

    /// Applies verified online metadata and artwork to a track and writes it to file if enabled.
    public func applyOnlineMetadata(
        trackID: UUID,
        onlineMetadata: OnlineTrackMetadata,
        artworkData: Data? = nil,
        preserveLocalTitleAndArtist: Bool = true
    ) async -> Bool {
        // Ensure preconditions are met before proceeding
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { return false }
        // Existing track
        let existingTrack = tracks[index]

        // Multi-artist & feature credit preservation:
        // If local track has multiple artists and online result only has a single artist,
        // do not overwrite and downgrade local multi-artist tags.
        let isLocalMultiArtist = ArtistParser.parseArtists(from: existingTrack.artist).count > 1 ||
                                 existingTrack.artist.lowercased().contains(" & ") ||
                                 existingTrack.artist.lowercased().contains(", ") ||
                                 existingTrack.artist.lowercased().contains(" feat") ||
                                 existingTrack.artist.lowercased().contains(" ft.")
        let isOnlineMultiArtist = ArtistParser.parseArtists(from: onlineMetadata.artist).count > 1

        let shouldPreserveLocalArtist = (preserveLocalTitleAndArtist && !existingTrack.artist.isEmpty && existingTrack.artist.lowercased() != "unknown artist") ||
                                       (isLocalMultiArtist && !isOnlineMultiArtist)

        let finalArtist = shouldPreserveLocalArtist
            ? existingTrack.artist
            : onlineMetadata.artist

        let hasLocalFeatureInTitle = existingTrack.title.lowercased().contains("feat") || existingTrack.title.lowercased().contains("ft.")
        let hasOnlineFeatureInTitle = onlineMetadata.title.lowercased().contains("feat") || onlineMetadata.title.lowercased().contains("ft.")
        let shouldPreserveLocalTitle = (preserveLocalTitleAndArtist || (hasLocalFeatureInTitle && !hasOnlineFeatureInTitle)) &&
                                       !existingTrack.title.isEmpty && !existingTrack.title.lowercased().hasPrefix("track")

        let finalTitle = shouldPreserveLocalTitle
            ? existingTrack.title
            : onlineMetadata.title

        // Deluxe vs Normal album resolution based on local data:
        let isLocalTrackDeluxe = DeluxeAlbumDetector.isDeluxe(text: existingTrack.album) || DeluxeAlbumDetector.isLocalTrackFromDeluxe(localTrack: existingTrack)
        let editionPref = DeluxeAlbumDetector.resolveEditionPreference(localTrack: existingTrack)
        let isOnlineDeluxe = DeluxeAlbumDetector.isDeluxe(text: onlineMetadata.album)
        let effectiveOnlineAlbum: String
        if isLocalTrackDeluxe && !isOnlineDeluxe {
            // NEVER overwrite a local Deluxe album with a non-deluxe album name
            effectiveOnlineAlbum = existingTrack.album
        } else {
            switch editionPref {
            case .normal:
                effectiveOnlineAlbum = isOnlineDeluxe
                    ? DeluxeAlbumDetector.cleanToStandardAlbumName(onlineMetadata.album)
                    : onlineMetadata.album
            case .deluxe, .unspecified:
                effectiveOnlineAlbum = onlineMetadata.album
            }
        }

        // Single detection: if the track is a single, name the album as the track name!
        let isSingleRelease = MetadataDiff.isSingleRelease(online: onlineMetadata, localAlbum: existingTrack.album, title: finalTitle)

        // If local track already has a valid album and online candidate is a compilation, preserve local album
        let isLocalAlbumValid = !existingTrack.album.isEmpty &&
                                existingTrack.album.lowercased() != "unknown album" &&
                                !existingTrack.album.lowercased().hasSuffix(" - single") &&
                                !existingTrack.album.lowercased().hasSuffix(" (single)") &&
                                existingTrack.album.lowercased() != "single" &&
                                existingTrack.album.lowercased() != existingTrack.title.lowercased()

        // Final album
        var finalAlbum: String
        if isSingleRelease {
            finalAlbum = finalTitle // Single album name is track title!
        } else if isLocalAlbumValid {
            // Strict preservation: NEVER overwrite existing valid album
            finalAlbum = existingTrack.album
        } else if isLocalTrackDeluxe && !isOnlineDeluxe {
            finalAlbum = existingTrack.album
        } else if !effectiveOnlineAlbum.isEmpty && effectiveOnlineAlbum.lowercased() != "unknown album" {
            finalAlbum = effectiveOnlineAlbum
        } else {
            finalAlbum = existingTrack.album
        }

        // Route remixes to [Main Album] (Remixes) and live to [Main Album] (Live)
        if MetadataSanitizer.isRemixOrAlternateVersion(title: finalTitle, album: finalAlbum) {
            finalAlbum = MetadataSanitizer.remixAlbumName(forStandardAlbum: finalAlbum)
        } else if MetadataSanitizer.isLiveRecording(title: finalTitle, album: finalAlbum) {
            finalAlbum = MetadataSanitizer.liveAlbumName(forStandardAlbum: finalAlbum)
        }

        // Final artwork key: only update if missing locally or if the album changed
        let isLocalAlbumChanged = existingTrack.album.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != finalAlbum.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hasLocalArtwork = existingTrack.artworkKey != nil && !existingTrack.artworkKey!.isEmpty

        var finalArtworkKey = existingTrack.artworkKey
        let albumArtKey = ArtworkCacheService.albumArtworkKey(artist: finalArtist, album: finalAlbum)
        if let art = artworkData, !art.isEmpty {
            await ArtworkCacheService.shared.saveArtwork(data: art, key: albumArtKey)
            finalArtworkKey = albumArtKey
        } else if (!hasLocalArtwork || isLocalAlbumChanged), let artURL = onlineMetadata.artworkURL {
            if let downloaded = await MusicMetadataService.shared.downloadArtworkData(from: artURL) {
                await ArtworkCacheService.shared.saveArtwork(data: downloaded, key: albumArtKey)
                finalArtworkKey = albumArtKey
            }
        }

        // Fallback transfer: preserve local tags when online values are missing or zero
        let finalYear = (onlineMetadata.releaseYear ?? 0) > 0
            ? onlineMetadata.releaseYear
            : existingTrack.year

        // Final genre: fill missing genre if online has one, normalized to canonical taxonomy
        let finalGenreRaw: String?
        if let localG = existingTrack.genre, !localG.isEmpty && localG != "Unknown Genre" && localG != "—" {
            finalGenreRaw = localG
        } else if let g = onlineMetadata.genre, !g.isEmpty && g != "Unknown Genre" && g != "—" {
            finalGenreRaw = g
        } else {
            finalGenreRaw = existingTrack.genre
        }
        let finalGenre = MetadataSanitizer.normalizeGenre(finalGenreRaw) ?? finalGenreRaw

        // Track number management:
        // Always preserve local track number as ground truth. Never overwrite local track numbers with online numbers.
        let originalTrackNumber = existingTrack.originalTrackNumber ?? existingTrack.trackNumber
        let finalOriginalTrackNumber: Int?
        let finalDeluxeTrackNumber: Int?
        let finalTrackNumber: Int?

        let isLocalDeluxe = (editionPref == .deluxe || isOnlineDeluxe)
        if let localNum = existingTrack.trackNumber, localNum > 0 {
            finalOriginalTrackNumber = originalTrackNumber
            finalDeluxeTrackNumber = existingTrack.deluxeTrackNumber
            finalTrackNumber = localNum
        } else if let onlineNum = onlineMetadata.trackNumber, onlineNum > 0 {
            finalOriginalTrackNumber = originalTrackNumber ?? onlineNum
            finalDeluxeTrackNumber = isLocalDeluxe ? onlineNum : existingTrack.deluxeTrackNumber
            finalTrackNumber = onlineNum
        } else {
            finalOriginalTrackNumber = originalTrackNumber
            finalDeluxeTrackNumber = existingTrack.deluxeTrackNumber
            finalTrackNumber = nil
        }

        // Final total tracks
        let finalTotalTracks = (onlineMetadata.totalTracks ?? 0) > 0
            ? onlineMetadata.totalTracks
            : existingTrack.totalTracks

        // Final disc number
        let finalDiscNumber = (onlineMetadata.discNumber ?? 0) > 0
            ? onlineMetadata.discNumber
            : existingTrack.discNumber

        // Updated track
        let updatedTrack = Track(
            id: existingTrack.id,
            title: finalTitle,
            artist: finalArtist,
            album: finalAlbum,
            albumArtist: onlineMetadata.albumArtist ?? existingTrack.albumArtist,
            composer: existingTrack.composer,
            performer: existingTrack.performer,
            genre: finalGenre,
            year: finalYear,
            trackNumber: finalTrackNumber,
            originalTrackNumber: finalOriginalTrackNumber,
            deluxeTrackNumber: finalDeluxeTrackNumber,
            totalTracks: finalTotalTracks,
            discNumber: finalDiscNumber,
            discTotal: existingTrack.discTotal,
            duration: existingTrack.duration,
            url: existingTrack.url,
            artworkKey: finalArtworkKey,
            dateAdded: existingTrack.dateAdded,
            fileInfo: existingTrack.fileInfo,
            lyrics: existingTrack.lyrics,
            isAlternate: existingTrack.isAlternate,
            folderID: existingTrack.folderID,
            relativePath: existingTrack.relativePath,
            metadataSource: existingTrack.metadataSource,
            tagSnapshot: existingTrack.tagSnapshot,
            jellyfinItemId: existingTrack.jellyfinItemId,
            jellyfinAlbumId: existingTrack.jellyfinAlbumId,
            serverCoverArtId: existingTrack.serverCoverArtId,
            serverCredits: existingTrack.serverCredits
        )

        tracks[index] = updatedTrack

        // Write directly to file if enabled
        if settings.writeMetadataToAudioFiles {
            _ = await AudioFileMetadataWriter.shared.writeMetadata(
                to: existingTrack.url,
                title: updatedTrack.title,
                artist: updatedTrack.artist,
                album: updatedTrack.album,
                albumArtist: updatedTrack.albumArtist,
                year: updatedTrack.year,
                genre: updatedTrack.genre,
                trackNumber: updatedTrack.trackNumber,
                totalTracks: updatedTrack.totalTracks,
                discNumber: updatedTrack.discNumber,
                artworkData: artworkData
            )
        }

        // Move enriched record to verified good diffs
        let diff = MetadataDiff(
            localTrack: updatedTrack,
            onlineMetadata: onlineMetadata,
            preserveLocalTitleAndArtist: preserveLocalTitleAndArtist
        )
        self.enrichmentDiffs.removeAll { $0.id == trackID }
        self.unmatchedTrackIDs.remove(trackID)
        self.verifiedGoodDiffs.removeAll { $0.id == trackID }
        if (updatedTrack.year ?? 0) >= 1900 {
            self.verifiedGoodDiffs.append(diff)
        } else {
            self.unmatchedTrackIDs.insert(trackID)
        }
        self.saveEnrichmentCache()

        // Permanently record in downloaded metadata cache
        self.cacheDownloadedMetadata(
            track: updatedTrack,
            onlineMetadata: onlineMetadata,
            artworkKey: finalArtworkKey,
            wasApplied: true
        )

        self.patchTrackInPlace(updatedTrack)
        saveLibrary()

        return true
    }

    /// Applies customized metadata with granular per-field locking (allowing user to choose which tags to overwrite vs preserve).
    public func applyCustomizedMetadata(
        trackID: UUID,
        onlineMetadata: OnlineTrackMetadata,
        lockedFields: Set<MetadataField>,
        artworkData: Data? = nil
    ) async -> Bool {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { return false }
        let existingTrack = tracks[index]

        let finalTitle = lockedFields.contains(.title) ? existingTrack.title : onlineMetadata.title
        let finalArtist = lockedFields.contains(.artist) ? existingTrack.artist : onlineMetadata.artist
        let rawAlbum = lockedFields.contains(.album) ? existingTrack.album : (onlineMetadata.album.isEmpty ? existingTrack.album : onlineMetadata.album)
        let isTrackRemix = MetadataSanitizer.isRemixOrAlternateVersion(title: finalTitle, album: rawAlbum)
        let isTrackLive = MetadataSanitizer.isLiveRecording(title: finalTitle, album: rawAlbum)
        let finalAlbum: String
        if isTrackRemix {
            finalAlbum = MetadataSanitizer.remixAlbumName(forStandardAlbum: rawAlbum)
        } else if isTrackLive {
            finalAlbum = MetadataSanitizer.liveAlbumName(forStandardAlbum: rawAlbum)
        } else {
            finalAlbum = rawAlbum
        }
        let finalAlbumArtist = lockedFields.contains(.artist) ? existingTrack.albumArtist : (onlineMetadata.albumArtist ?? onlineMetadata.artist)
        let finalYear = lockedFields.contains(.year) ? existingTrack.year : (onlineMetadata.releaseYear ?? existingTrack.year)
        let finalGenre = lockedFields.contains(.genre) ? existingTrack.genre : (onlineMetadata.genre ?? existingTrack.genre)
        let finalTrackNumber = lockedFields.contains(.trackNumber) ? existingTrack.trackNumber : (onlineMetadata.trackNumber ?? existingTrack.trackNumber)
        let finalDiscNumber = lockedFields.contains(.trackNumber) ? existingTrack.discNumber : (onlineMetadata.discNumber ?? existingTrack.discNumber)
        let finalTotalTracks = lockedFields.contains(.trackNumber) ? existingTrack.totalTracks : (onlineMetadata.totalTracks ?? existingTrack.totalTracks)

        // Artwork resolution
        var finalArtworkKey = existingTrack.artworkKey
        var finalArtworkData = artworkData
        if !lockedFields.contains(.artwork) {
            let albumArtKey = ArtworkCacheService.albumArtworkKey(artist: finalArtist, album: finalAlbum)
            if let art = artworkData, !art.isEmpty {
                await ArtworkCacheService.shared.saveArtwork(data: art, key: albumArtKey)
                finalArtworkKey = albumArtKey
            } else if let artURL = onlineMetadata.artworkURL {
                if let downloaded = await MusicMetadataService.shared.downloadArtworkData(from: artURL) {
                    await ArtworkCacheService.shared.saveArtwork(data: downloaded, key: albumArtKey)
                    finalArtworkKey = albumArtKey
                    finalArtworkData = downloaded
                }
            }
        }

        let updatedTrack = Track(
            id: existingTrack.id,
            title: finalTitle,
            artist: finalArtist,
            album: finalAlbum,
            albumArtist: finalAlbumArtist,
            composer: existingTrack.composer,
            performer: existingTrack.performer,
            genre: finalGenre,
            year: finalYear,
            trackNumber: finalTrackNumber,
            originalTrackNumber: existingTrack.originalTrackNumber ?? finalTrackNumber,
            deluxeTrackNumber: existingTrack.deluxeTrackNumber,
            totalTracks: finalTotalTracks,
            discNumber: finalDiscNumber,
            discTotal: existingTrack.discTotal,
            duration: existingTrack.duration,
            url: existingTrack.url,
            artworkKey: finalArtworkKey,
            dateAdded: existingTrack.dateAdded,
            fileInfo: existingTrack.fileInfo,
            lyrics: existingTrack.lyrics,
            isAlternate: existingTrack.isAlternate,
            folderID: existingTrack.folderID,
            relativePath: existingTrack.relativePath,
            metadataSource: existingTrack.metadataSource,
            tagSnapshot: existingTrack.tagSnapshot,
            jellyfinItemId: existingTrack.jellyfinItemId,
            jellyfinAlbumId: existingTrack.jellyfinAlbumId,
            serverCoverArtId: existingTrack.serverCoverArtId,
            serverCredits: existingTrack.serverCredits
        )

        tracks[index] = updatedTrack

        // Write directly to file if enabled
        if settings.writeMetadataToAudioFiles {
            _ = await AudioFileMetadataWriter.shared.writeMetadata(
                to: existingTrack.url,
                title: updatedTrack.title,
                artist: updatedTrack.artist,
                album: updatedTrack.album,
                albumArtist: updatedTrack.albumArtist,
                year: updatedTrack.year,
                genre: updatedTrack.genre,
                trackNumber: updatedTrack.trackNumber,
                totalTracks: updatedTrack.totalTracks,
                discNumber: updatedTrack.discNumber,
                artworkData: finalArtworkData
            )
        }

        let diff = MetadataDiff(
            localTrack: updatedTrack,
            onlineMetadata: onlineMetadata,
            preserveLocalTitleAndArtist: lockedFields.contains(.title) && lockedFields.contains(.artist)
        )
        self.enrichmentDiffs.removeAll { $0.id == trackID }
        self.unmatchedTrackIDs.remove(trackID)
        self.verifiedGoodDiffs.removeAll { $0.id == trackID }
        if (updatedTrack.year ?? 0) >= 1900 {
            self.verifiedGoodDiffs.append(diff)
        } else {
            self.unmatchedTrackIDs.insert(trackID)
        }
        self.saveEnrichmentCache()

        self.cacheDownloadedMetadata(
            track: updatedTrack,
            onlineMetadata: onlineMetadata,
            artworkKey: finalArtworkKey,
            wasApplied: true
        )

        self.patchTrackInPlace(updatedTrack)
        saveLibrary()

        return true
    }

    /// Applies an online album and its child cuts to all matched child tracks (including discovered/reassigned tracks).
    public func applyOnlineAlbumToAlbum(
        album: Album?,
        onlineAlbum: OnlineAlbumItem,
        onlineTracks: [OnlineTrackMetadata],
        preserveLocalTitleAndArtist: Bool = true,
        specificTracksToApply: [Track]? = nil,
        specificAssignments: [DisambiguationMatcher.AlbumCutAssignment]? = nil,
        unmatchedActions: [UUID: UnmatchedTrackAction]? = nil
    ) async -> Bool {
        // 1. Download artwork if available
        var artworkKey: String? = nil
        var artworkData: Data? = nil
        if let artURL = onlineAlbum.artworkURL {
            if let data = await MusicMetadataService.shared.downloadArtworkData(from: artURL), !data.isEmpty {
                let key = ArtworkCacheService.albumArtworkKey(artist: onlineAlbum.artistName, album: onlineAlbum.title)
                await ArtworkCacheService.shared.saveArtwork(data: data, key: key)
                artworkKey = key
                artworkData = data
            }
        }

        // Determine assignments: use verified specific assignments if passed, or run bipartite matching
        let assignments: [DisambiguationMatcher.AlbumCutAssignment]
        if let specific = specificAssignments, !specific.isEmpty {
            assignments = specific
        } else {
            let candidatePool: [Track]
            if let specificTracks = specificTracksToApply, !specificTracks.isEmpty {
                candidatePool = specificTracks
            } else if let alb = album, !alb.tracks.isEmpty {
                candidatePool = alb.tracks
            } else {
                candidatePool = self.tracks
            }

            let (computed, _) = DisambiguationMatcher.matchAlbumTracklistToCandidates(
                onlineTracks: onlineTracks,
                albumTitle: onlineAlbum.title,
                albumArtist: onlineAlbum.artistName,
                candidateTracks: candidatePool
            )
            assignments = computed
        }

        var processedTrackIDs: Set<UUID> = []
        var trackIndexMap: [UUID: Int] = [:]
        for (i, t) in tracks.enumerated() {
            trackIndexMap[t.id] = i
        }

        var fileTaggingQueue: [(url: URL, track: Track, artworkData: Data?)] = []

        // Process matched official cuts
        for assignment in assignments {
            guard let localTrack = assignment.localTrack,
                  let trackIndex = trackIndexMap[localTrack.id],
                  trackIndex < tracks.count else { continue }

            let existingTrack = tracks[trackIndex]
            let cut = assignment.cut

            let hasLocalFeatureInTitle = existingTrack.title.lowercased().contains("feat") || existingTrack.title.lowercased().contains("ft.")
            let hasOnlineFeatureInTitle = cut.title.lowercased().contains("feat") || cut.title.lowercased().contains("ft.")
            let shouldPreserveLocalTitle = (preserveLocalTitleAndArtist || (hasLocalFeatureInTitle && !hasOnlineFeatureInTitle)) &&
                                           !existingTrack.title.isEmpty && !existingTrack.title.lowercased().hasPrefix("track")
            let finalTitle = shouldPreserveLocalTitle ? existingTrack.title : cut.title

            let cutArtist = !cut.artist.isEmpty ? cut.artist : onlineAlbum.artistName
            let finalArtist: String = {
                if !preserveLocalTitleAndArtist {
                    return cutArtist
                }
                // If local artist is empty or unknown, adopt the official online artist
                if existingTrack.artist.isEmpty || MetadataSanitizer.isUnknownArtist(existingTrack.artist) {
                    return cutArtist
                }
                // If local artist has feature / multiple artists (e.g. "Artist A feat. Artist B"), preserve the collaborative credit
                let parsedArtists = ArtistParser.parseArtists(from: existingTrack.artist)
                if parsedArtists.count > 1 {
                    return existingTrack.artist
                }
                // If local artist matched the old album artist and has no features, update to the new album artist
                if let alb = album, existingTrack.artist.localizedCaseInsensitiveCompare(alb.artist) == .orderedSame {
                    return cutArtist
                }
                return existingTrack.artist
            }()

            let finalAlbum = onlineAlbum.title
            let finalYear = onlineAlbum.releaseYear ?? cut.releaseYear ?? existingTrack.year
            let finalGenre = onlineAlbum.genre ?? cut.genre ?? existingTrack.genre
            let finalTrackNumber = (existingTrack.trackNumber ?? 0) > 0 ? existingTrack.trackNumber : cut.trackNumber
            let finalTotalTracks = onlineAlbum.trackCount ?? cut.totalTracks ?? existingTrack.totalTracks
            let finalArtworkKey = artworkKey ?? existingTrack.artworkKey

            let updatedTrack = Track(
                id: existingTrack.id,
                title: finalTitle,
                artist: finalArtist,
                album: finalAlbum,
                albumArtist: onlineAlbum.artistName,
                genre: finalGenre,
                year: finalYear,
                trackNumber: finalTrackNumber,
                originalTrackNumber: existingTrack.originalTrackNumber ?? finalTrackNumber,
                deluxeTrackNumber: existingTrack.deluxeTrackNumber,
                totalTracks: finalTotalTracks,
                discNumber: cut.discNumber ?? existingTrack.discNumber,
                duration: existingTrack.duration,
                url: existingTrack.url,
                artworkKey: finalArtworkKey,
                dateAdded: existingTrack.dateAdded,
                fileInfo: existingTrack.fileInfo,
                lyrics: existingTrack.lyrics,
                isAlternate: false
            )

            tracks[trackIndex] = updatedTrack
            processedTrackIDs.insert(existingTrack.id)

            if existingTrack.canReadLocalBytes && existingTrack.url.isFileURL && !existingTrack.isJellyfinItem {
                fileTaggingQueue.append((url: existingTrack.url, track: updatedTrack, artworkData: artworkData))
            }

            let synthesizedMetadata = OnlineTrackMetadata(
                id: cut.id,
                title: finalTitle,
                artist: finalArtist,
                album: finalAlbum,
                albumArtist: onlineAlbum.artistName,
                releaseDate: onlineAlbum.releaseDate,
                releaseYear: finalYear,
                genre: finalGenre,
                trackNumber: finalTrackNumber,
                totalTracks: finalTotalTracks,
                discNumber: cut.discNumber ?? 1,
                duration: existingTrack.duration,
                artworkURL: onlineAlbum.artworkURL,
                previewURL: cut.previewURL,
                sourceAPI: onlineAlbum.sourceAPI,
                isCompilation: false
            )

            self.cacheDownloadedMetadata(
                track: updatedTrack,
                onlineMetadata: synthesizedMetadata,
                artworkKey: finalArtworkKey,
                wasApplied: true,
                autoSave: false
            )
        }

        // Process remaining unmatched local tracks in the album
        if let alb = album {
            let candidateLibraryAlbums = self.albums
            for localTrack in alb.tracks {
                guard !processedTrackIDs.contains(localTrack.id),
                      let trackIndex = trackIndexMap[localTrack.id],
                      trackIndex < tracks.count else { continue }

                let existingTrack = tracks[trackIndex]

                let action: UnmatchedTrackAction
                if let preAction = unmatchedActions?[localTrack.id] {
                    action = preAction
                } else {
                    action = await AlbumOrganizationService.shared.resolveUnmatchedTrack(
                        track: existingTrack,
                        currentAlbum: alb,
                        onlineAlbum: onlineAlbum,
                        onlineCuts: onlineTracks,
                        libraryAlbums: candidateLibraryAlbums
                    )
                }

                let updatedTrack: Track
                switch action {
                case .moveToAlternates:
                    let rawAlbum = onlineAlbum.title
                    let finalAlbum: String
                    if MetadataSanitizer.isRemixOrAlternateVersion(title: existingTrack.title, album: rawAlbum) {
                        finalAlbum = MetadataSanitizer.remixAlbumName(forStandardAlbum: rawAlbum)
                    } else if MetadataSanitizer.isLiveRecording(title: existingTrack.title, album: rawAlbum) {
                        finalAlbum = MetadataSanitizer.liveAlbumName(forStandardAlbum: rawAlbum)
                    } else {
                        finalAlbum = rawAlbum
                    }
                    let finalArtworkKey = artworkKey ?? existingTrack.artworkKey
                    let finalYear = onlineAlbum.releaseYear ?? existingTrack.year
                    let finalArtist: String = {
                        if !preserveLocalTitleAndArtist {
                            return onlineAlbum.artistName
                        }
                        if existingTrack.artist.isEmpty || MetadataSanitizer.isUnknownArtist(existingTrack.artist) {
                            return onlineAlbum.artistName
                        }
                        let parsedArtists = ArtistParser.parseArtists(from: existingTrack.artist)
                        if parsedArtists.count > 1 {
                            return existingTrack.artist
                        }
                        if let alb = album, existingTrack.artist.localizedCaseInsensitiveCompare(alb.artist) == .orderedSame {
                            return onlineAlbum.artistName
                        }
                        return existingTrack.artist
                    }()

                    updatedTrack = Track(
                        id: existingTrack.id,
                        title: existingTrack.title,
                        artist: finalArtist,
                        album: finalAlbum,
                        albumArtist: onlineAlbum.artistName,
                        genre: onlineAlbum.genre ?? existingTrack.genre,
                        year: finalYear,
                        trackNumber: existingTrack.trackNumber,
                        originalTrackNumber: existingTrack.originalTrackNumber,
                        deluxeTrackNumber: existingTrack.deluxeTrackNumber,
                        totalTracks: onlineAlbum.trackCount ?? existingTrack.totalTracks,
                        discNumber: existingTrack.discNumber,
                        duration: existingTrack.duration,
                        url: existingTrack.url,
                        artworkKey: finalArtworkKey,
                        dateAdded: existingTrack.dateAdded,
                        fileInfo: existingTrack.fileInfo,
                        lyrics: existingTrack.lyrics,
                        isAlternate: true
                    )
                    if existingTrack.canReadLocalBytes && existingTrack.url.isFileURL && !existingTrack.isJellyfinItem {
                        fileTaggingQueue.append((url: existingTrack.url, track: updatedTrack, artworkData: artworkData))
                    }

                case .moveToAlbum(
                    let targetAlbumTitle,
                    let targetArtist,
                    let actionYear,
                    let actionGenre,
                    let actionArtworkKey,
                    let actionArtworkURL,
                    let actionTrackNumber,
                    let actionTotalTracks,
                    let actionDiscNumber,
                    _
                ):
                    let matchingAlbum = candidateLibraryAlbums.first(where: {
                        FuzzyMatcher.normalize($0.title) == FuzzyMatcher.normalize(targetAlbumTitle)
                    })
                    let finalAlbum = targetAlbumTitle
                    let finalArtist = !targetArtist.isEmpty ? targetArtist : (matchingAlbum?.artist ?? existingTrack.artist)
                    let finalAlbumArtist: String = {
                        if let matching = matchingAlbum {
                            if let trackAlbumArtist = matching.tracks.compactMap({ $0.albumArtist }).first(where: { !$0.isEmpty }) {
                                return trackAlbumArtist
                            }
                            return matching.artist
                        }
                        if !targetArtist.isEmpty {
                            return targetArtist
                        }
                        return existingTrack.albumArtist ?? existingTrack.artist
                    }()
                    let finalYear = matchingAlbum?.year ?? actionYear ?? existingTrack.year
                    let finalGenre = matchingAlbum?.genre ?? actionGenre ?? existingTrack.genre
                    let finalTrackNumber = actionTrackNumber ?? existingTrack.trackNumber
                    let finalTotalTracks = matchingAlbum?.tracks.count ?? actionTotalTracks ?? existingTrack.totalTracks
                    let finalDiscNumber = actionDiscNumber ?? existingTrack.discNumber
                    let targetArtworkKey = matchingAlbum?.artworkKey ?? actionArtworkKey ?? existingTrack.artworkKey

                    var targetArtworkData: Data? = nil
                    if let key = targetArtworkKey {
                        targetArtworkData = await ArtworkCacheService.shared.loadArtwork(key: key)
                    }
                    if targetArtworkData == nil, let artURL = actionArtworkURL {
                        if let downloaded = await MusicMetadataService.shared.downloadArtworkData(from: artURL), !downloaded.isEmpty {
                            let key = targetArtworkKey ?? ArtworkCacheService.albumArtworkKey(artist: finalAlbumArtist, album: finalAlbum)
                            await ArtworkCacheService.shared.saveArtwork(data: downloaded, key: key)
                            targetArtworkData = downloaded
                        }
                    }

                    let isAlt = MetadataSanitizer.isRemixOrAlternateVersion(title: existingTrack.title, album: targetAlbumTitle) ||
                                MetadataSanitizer.isLiveRecording(title: existingTrack.title, album: targetAlbumTitle)

                    updatedTrack = Track(
                        id: existingTrack.id,
                        title: existingTrack.title,
                        artist: finalArtist,
                        album: finalAlbum,
                        albumArtist: finalAlbumArtist,
                        genre: finalGenre,
                        year: finalYear,
                        trackNumber: finalTrackNumber,
                        originalTrackNumber: existingTrack.originalTrackNumber ?? finalTrackNumber,
                        deluxeTrackNumber: existingTrack.deluxeTrackNumber,
                        totalTracks: finalTotalTracks,
                        discNumber: finalDiscNumber,
                        duration: existingTrack.duration,
                        url: existingTrack.url,
                        artworkKey: targetArtworkKey,
                        dateAdded: existingTrack.dateAdded,
                        fileInfo: existingTrack.fileInfo,
                        lyrics: existingTrack.lyrics,
                        isAlternate: isAlt
                    )
                    if existingTrack.canReadLocalBytes && existingTrack.url.isFileURL && !existingTrack.isJellyfinItem {
                        fileTaggingQueue.append((url: existingTrack.url, track: updatedTrack, artworkData: targetArtworkData))
                    }

                case .keepInMain:
                    let rawAlbum = onlineAlbum.title
                    let finalArtworkKey = artworkKey ?? existingTrack.artworkKey
                    let finalYear = onlineAlbum.releaseYear ?? existingTrack.year
                    let finalArtist: String = {
                        if !preserveLocalTitleAndArtist {
                            return onlineAlbum.artistName
                        }
                        if existingTrack.artist.isEmpty || MetadataSanitizer.isUnknownArtist(existingTrack.artist) {
                            return onlineAlbum.artistName
                        }
                        let parsedArtists = ArtistParser.parseArtists(from: existingTrack.artist)
                        if parsedArtists.count > 1 {
                            return existingTrack.artist
                        }
                        if let alb = album, existingTrack.artist.localizedCaseInsensitiveCompare(alb.artist) == .orderedSame {
                            return onlineAlbum.artistName
                        }
                        return existingTrack.artist
                    }()

                    updatedTrack = Track(
                        id: existingTrack.id,
                        title: existingTrack.title,
                        artist: finalArtist,
                        album: rawAlbum,
                        albumArtist: onlineAlbum.artistName,
                        genre: onlineAlbum.genre ?? existingTrack.genre,
                        year: finalYear,
                        trackNumber: existingTrack.trackNumber,
                        originalTrackNumber: existingTrack.originalTrackNumber,
                        deluxeTrackNumber: existingTrack.deluxeTrackNumber,
                        totalTracks: onlineAlbum.trackCount ?? existingTrack.totalTracks,
                        discNumber: existingTrack.discNumber,
                        duration: existingTrack.duration,
                        url: existingTrack.url,
                        artworkKey: finalArtworkKey,
                        dateAdded: existingTrack.dateAdded,
                        fileInfo: existingTrack.fileInfo,
                        lyrics: existingTrack.lyrics,
                        isAlternate: false
                    )
                    if existingTrack.canReadLocalBytes && existingTrack.url.isFileURL && !existingTrack.isJellyfinItem {
                        fileTaggingQueue.append((url: existingTrack.url, track: updatedTrack, artworkData: artworkData))
                    }
                }

                tracks[trackIndex] = updatedTrack
                processedTrackIDs.insert(existingTrack.id)
            }
        }

        // Clean up diff lists
        self.enrichmentDiffs.removeAll { processedTrackIDs.contains($0.id) }
        self.unmatchedTrackIDs.subtract(processedTrackIDs)
        self.saveEnrichmentCache()

        // Batch write metadata to files on background queue if enabled
        if settings.writeMetadataToAudioFiles && !fileTaggingQueue.isEmpty {
            for item in fileTaggingQueue {
                _ = await AudioFileMetadataWriter.shared.writeMetadata(
                    to: item.url,
                    title: item.track.title,
                    artist: item.track.artist,
                    album: item.track.album,
                    albumArtist: item.track.albumArtist,
                    year: item.track.year,
                    genre: item.track.genre,
                    trackNumber: item.track.trackNumber,
                    totalTracks: item.track.totalTracks,
                    discNumber: item.track.discNumber,
                    artworkData: item.artworkData
                )
            }
        }

        rebuildAlbumsAndArtists()
        await recalculateDuplicates()
        saveLibrary()
        self.saveDownloadedMetadataCache()

        // Sync currently playing track in player service if updated
        if let sharedPlayer = AudioPlayerService.shared,
           let currentPlaying = sharedPlayer.currentTrack,
           let updated = self.tracks.first(where: { $0.id == currentPlaying.id }) {
            sharedPlayer.syncTrackMetadata(updatedTrack: updated)
        }

        return true
    }

    /// Dismisses a pending metadata enrichment diff, keeping the local track as-is.
    public func dismissEnrichmentDiff(diffID: UUID) {
        self.enrichmentDiffs.removeAll { $0.id == diffID }
        self.saveEnrichmentCache()
    }

    /// High-performance batch enrichment engine with parallel artwork deduplication, single-pass in-memory updates, and single-transaction disk save.
    public func applyBatchOnlineMetadata(
        diffs: [MetadataDiff],
        preserveLocalTitleAndArtist: Bool = true,
        onProgress: ((Double, String) -> Void)? = nil,
        onCountProgress: ((Int, Int) -> Void)? = nil
    ) async -> Int {
        // Ensure preconditions are met before proceeding
        guard !diffs.isEmpty else { return 0 }

        self.isEnrichingMetadata = true
        self.enrichProcessedCount = 0
        self.enrichTotalCount = diffs.count
        self.enrichProgress = 0.0
        self.enrichStatusText = "Preparing batch enrichment for \(diffs.count) tracks..."

        // Ensure root linked folder security-scoped access is active across all file writes
        let rootFolderURL = SecurityScopedBookmark.shared.resolveAndAccessBookmark()
        // Flag indicating if root accessing
        let isRootAccessing = rootFolderURL?.startAccessingSecurityScopedResource() ?? false
        // Cleanup upon exiting scope
        defer {
            if isRootAccessing, let root = rootFolderURL {
                root.stopAccessingSecurityScopedResource()
            }
            self.isEnrichingMetadata = false
            self.enrichProcessedCount = 0
            self.enrichTotalCount = 0
        }

        // Total
        let total = diffs.count
        onCountProgress?(0, total)
        onProgress?(0.02, "Preparing batch enrichment for \(total) tracks...")

        // MARK: - Step 1: Parallel Artwork Deduplication by Album Key
        var artworkURLsByAlbumKey: [String: URL] = [:]
        for diff in diffs {
            // File path location
            if let artURL = diff.onlineMetadata.artworkURL {
                // Flag indicating if local deluxe
                let isLocalDeluxe = DeluxeAlbumDetector.isLocalTrackFromDeluxe(localTrack: diff.localTrack)
                // Flag indicating if online deluxe
                let isOnlineDeluxe = DeluxeAlbumDetector.isDeluxe(text: diff.onlineMetadata.album)
                // Effective online
                let effectiveOnline = (!isLocalDeluxe && isOnlineDeluxe)
                    ? DeluxeAlbumDetector.cleanToStandardAlbumName(diff.onlineMetadata.album)
                    : diff.onlineMetadata.album

                // Final artist
                let finalArtist = (preserveLocalTitleAndArtist && !diff.localTrack.artist.isEmpty && diff.localTrack.artist.lowercased() != "unknown artist") ? diff.localTrack.artist : diff.onlineMetadata.artist
                // Flag indicating if local album valid
                let isLocalAlbumValid = !diff.localTrack.album.isEmpty && diff.localTrack.album.lowercased() != "unknown album" && !diff.localTrack.album.lowercased().hasSuffix(" - single") && !diff.localTrack.album.lowercased().hasSuffix(" (single)") && diff.localTrack.album.lowercased() != "single"
                // Final album
                let finalAlbum = (isLocalAlbumValid && (diff.onlineMetadata.isCompilation || diff.onlineMetadata.isSingle)) ? diff.localTrack.album : (!effectiveOnline.isEmpty ? effectiveOnline : diff.localTrack.album)
                // Album key
                let albumKey = ArtworkCacheService.albumArtworkKey(artist: finalArtist, album: finalAlbum)
                if artworkURLsByAlbumKey[albumKey] == nil {
                    artworkURLsByAlbumKey[albumKey] = artURL
                }
            }
        }

        // MARK: - Step 1: Bounded Parallel Artwork Download (Saves directly to disk, 0 RAM retention)
        var downloadedArtworkKeys = Set<String>()
        if !artworkURLsByAlbumKey.isEmpty {
            let uniqueList = Array(artworkURLsByAlbumKey)
            let totalUniqueArt = uniqueList.count
            var downloadedCount = 0
            onProgress?(0.05, "Step 1/3: Downloading album artwork (0/\(totalUniqueArt))...")

            let maxArtWorkers = 4
            var artIndex = 0

            await withTaskGroup(of: (String, Bool).self) { group in
                while artIndex < totalUniqueArt && artIndex < maxArtWorkers {
                    let (key, url) = uniqueList[artIndex]
                    artIndex += 1
                    group.addTask {
                        if let data = await MusicMetadataService.shared.downloadArtworkData(from: url), !data.isEmpty {
                            await ArtworkCacheService.shared.saveArtwork(data: data, key: key)
                            return (key, true)
                        }
                        return (key, false)
                    }
                }

                for await (key, success) in group {
                    if success {
                        downloadedArtworkKeys.insert(key)
                    }
                    downloadedCount += 1
                    let p = 0.05 + (Double(downloadedCount) / Double(max(1, totalUniqueArt))) * 0.30
                    onProgress?(p, "Downloading artwork (\(downloadedCount)/\(totalUniqueArt))...")

                    if artIndex < totalUniqueArt {
                        let (nextKey, nextUrl) = uniqueList[artIndex]
                        artIndex += 1
                        group.addTask {
                            if let nextData = await MusicMetadataService.shared.downloadArtworkData(from: nextUrl), !nextData.isEmpty {
                                await ArtworkCacheService.shared.saveArtwork(data: nextData, key: nextKey)
                                return (nextKey, true)
                            }
                            return (nextKey, false)
                        }
                    }
                }
            }
        } else {
            onProgress?(0.35, "Artwork verification complete.")
        }

        // MARK: - Step 2: Single-Pass In-Memory Track Mutation with Smooth Progress Yielding
        var enrichedCount = 0
        var fileTaggingQueue: [(url: URL, track: Track, artworkKey: String?)] = []
        var processedTrackIDs = Set<UUID>()
        var newVerifiedGood: [MetadataDiff] = []

        var trackIndexMap: [UUID: Int] = [:]
        for (i, t) in tracks.enumerated() {
            trackIndexMap[t.id] = i
        }

        for (idx, diff) in diffs.enumerated() {
            guard let trackIndex = trackIndexMap[diff.localTrack.id], trackIndex < tracks.count else { continue }
            let existingTrack = tracks[trackIndex]
            let onlineMetadata = diff.onlineMetadata

            // Multi-artist & feature credit preservation:
            let isLocalMultiArtist = ArtistParser.parseArtists(from: existingTrack.artist).count > 1 ||
                                     existingTrack.artist.lowercased().contains(" & ") ||
                                     existingTrack.artist.lowercased().contains(", ") ||
                                     existingTrack.artist.lowercased().contains(" feat") ||
                                     existingTrack.artist.lowercased().contains(" ft.")
            let isOnlineMultiArtist = ArtistParser.parseArtists(from: onlineMetadata.artist).count > 1

            let shouldPreserveLocalArtist = (preserveLocalTitleAndArtist && !existingTrack.artist.isEmpty && existingTrack.artist.lowercased() != "unknown artist") ||
                                           (isLocalMultiArtist && !isOnlineMultiArtist)

            let finalArtist = shouldPreserveLocalArtist
                ? existingTrack.artist
                : onlineMetadata.artist

            let hasLocalFeatureInTitle = existingTrack.title.lowercased().contains("feat") || existingTrack.title.lowercased().contains("ft.")
            let hasOnlineFeatureInTitle = onlineMetadata.title.lowercased().contains("feat") || onlineMetadata.title.lowercased().contains("ft.")
            let shouldPreserveLocalTitle = (preserveLocalTitleAndArtist || (hasLocalFeatureInTitle && !hasOnlineFeatureInTitle)) &&
                                           !existingTrack.title.isEmpty && !existingTrack.title.lowercased().hasPrefix("track")

            let finalTitle = shouldPreserveLocalTitle
                ? existingTrack.title
                : onlineMetadata.title

            // Deluxe vs Normal album resolution based on local data:
            let isLocalTrackDeluxe = DeluxeAlbumDetector.isDeluxe(text: existingTrack.album) || DeluxeAlbumDetector.isLocalTrackFromDeluxe(localTrack: existingTrack)
            let editionPref = DeluxeAlbumDetector.resolveEditionPreference(localTrack: existingTrack)
            let isOnlineDeluxe = DeluxeAlbumDetector.isDeluxe(text: onlineMetadata.album)
            let effectiveOnline: String
            if isLocalTrackDeluxe && !isOnlineDeluxe {
                effectiveOnline = existingTrack.album
            } else {
                switch editionPref {
                case .normal:
                    effectiveOnline = isOnlineDeluxe
                        ? DeluxeAlbumDetector.cleanToStandardAlbumName(onlineMetadata.album)
                        : onlineMetadata.album
                case .deluxe, .unspecified:
                    effectiveOnline = onlineMetadata.album
                }
            }

            // Single detection: if the track is a single, name the album as the track name!
            let isSingleRelease = MetadataDiff.isSingleRelease(online: onlineMetadata, localAlbum: existingTrack.album, title: finalTitle)

            let isLocalAlbumValid = !existingTrack.album.isEmpty &&
                                    existingTrack.album.lowercased() != "unknown album" &&
                                    !existingTrack.album.lowercased().hasSuffix(" - single") &&
                                    !existingTrack.album.lowercased().hasSuffix(" (single)") &&
                                    existingTrack.album.lowercased() != "single" &&
                                    existingTrack.album.lowercased() != existingTrack.title.lowercased()

            var finalAlbum: String
            if isSingleRelease {
                finalAlbum = finalTitle
            } else if isLocalAlbumValid {
                // Strict preservation: NEVER overwrite existing valid album
                finalAlbum = existingTrack.album
            } else if isLocalTrackDeluxe && !isOnlineDeluxe {
                finalAlbum = existingTrack.album
            } else if !effectiveOnline.isEmpty && effectiveOnline.lowercased() != "unknown album" {
                finalAlbum = effectiveOnline
            } else {
                finalAlbum = existingTrack.album
            }

            // Route remixes to [Main Album] (Remixes) and live to [Main Album] (Live)
            if MetadataSanitizer.isRemixOrAlternateVersion(title: finalTitle, album: finalAlbum) {
                finalAlbum = MetadataSanitizer.remixAlbumName(forStandardAlbum: finalAlbum)
            } else if MetadataSanitizer.isLiveRecording(title: finalTitle, album: finalAlbum) {
                finalAlbum = MetadataSanitizer.liveAlbumName(forStandardAlbum: finalAlbum)
            }

            // Final artwork key: only update if missing locally or if the album changed
            let isLocalAlbumChanged = existingTrack.album.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != finalAlbum.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let hasLocalArtwork = existingTrack.artworkKey != nil && !existingTrack.artworkKey!.isEmpty

            let albumKey = ArtworkCacheService.albumArtworkKey(artist: finalArtist, album: finalAlbum)
            var hasArtworkAvailable = downloadedArtworkKeys.contains(albumKey)
            if !hasArtworkAvailable {
                hasArtworkAvailable = await ArtworkCacheService.shared.hasArtwork(key: albumKey)
            }
            var finalArtworkKey = existingTrack.artworkKey
            var artworkKeyForTagging: String? = nil
            if (!hasLocalArtwork || isLocalAlbumChanged) && hasArtworkAvailable {
                finalArtworkKey = albumKey
                artworkKeyForTagging = albumKey
            }

            let finalYear = (onlineMetadata.releaseYear ?? 0) > 0
                ? onlineMetadata.releaseYear
                : existingTrack.year

            let finalGenreRaw: String?
            if let localG = existingTrack.genre, !localG.isEmpty && localG != "Unknown Genre" && localG != "—" {
                finalGenreRaw = localG
            } else if let g = onlineMetadata.genre, !g.isEmpty && g != "Unknown Genre" && g != "—" {
                finalGenreRaw = g
            } else {
                finalGenreRaw = existingTrack.genre
            }
            let finalGenre = MetadataSanitizer.normalizeGenre(finalGenreRaw) ?? finalGenreRaw

            // Track number management:
            // Always preserve local track number as ground truth. Never overwrite local track numbers with online numbers.
            let originalTrackNumber = existingTrack.originalTrackNumber ?? existingTrack.trackNumber
            let finalOriginalTrackNumber: Int?
            let finalDeluxeTrackNumber: Int?
            let finalTrackNumber: Int?

            let isLocalDeluxe = (editionPref == .deluxe || isOnlineDeluxe)
            if let localNum = existingTrack.trackNumber, localNum > 0 {
                finalOriginalTrackNumber = originalTrackNumber
                finalDeluxeTrackNumber = existingTrack.deluxeTrackNumber
                finalTrackNumber = localNum
            } else if let onlineNum = onlineMetadata.trackNumber, onlineNum > 0 {
                finalOriginalTrackNumber = originalTrackNumber ?? onlineNum
                finalDeluxeTrackNumber = isLocalDeluxe ? onlineNum : existingTrack.deluxeTrackNumber
                finalTrackNumber = onlineNum
            } else {
                finalOriginalTrackNumber = originalTrackNumber
                finalDeluxeTrackNumber = existingTrack.deluxeTrackNumber
                finalTrackNumber = nil
            }

            let finalTotalTracks = (onlineMetadata.totalTracks ?? 0) > 0
                ? onlineMetadata.totalTracks
                : existingTrack.totalTracks

            let finalDiscNumber = (onlineMetadata.discNumber ?? 0) > 0
                ? onlineMetadata.discNumber
                : existingTrack.discNumber

            let updatedTrack = Track(
                id: existingTrack.id,
                title: finalTitle,
                artist: finalArtist,
                album: finalAlbum,
                albumArtist: onlineMetadata.albumArtist ?? existingTrack.albumArtist,
                genre: finalGenre,
                year: finalYear,
                trackNumber: finalTrackNumber,
                originalTrackNumber: finalOriginalTrackNumber,
                deluxeTrackNumber: finalDeluxeTrackNumber,
                totalTracks: finalTotalTracks,
                discNumber: finalDiscNumber,
                duration: existingTrack.duration,
                url: existingTrack.url,
                artworkKey: finalArtworkKey,
                dateAdded: existingTrack.dateAdded,
                fileInfo: existingTrack.fileInfo,
                lyrics: existingTrack.lyrics
            )

            tracks[trackIndex] = updatedTrack
            processedTrackIDs.insert(diff.localTrack.id)
            enrichedCount += 1
            if existingTrack.canReadLocalBytes && existingTrack.url.isFileURL && !existingTrack.isJellyfinItem {
                fileTaggingQueue.append((url: existingTrack.url, track: updatedTrack, artworkKey: artworkKeyForTagging))
            }

            // In-memory cache update only (autoSave: false)
            self.cacheDownloadedMetadata(
                track: updatedTrack,
                onlineMetadata: onlineMetadata,
                artworkKey: finalArtworkKey,
                wasApplied: true,
                autoSave: false
            )

            let updatedDiff = MetadataDiff(
                localTrack: updatedTrack,
                onlineMetadata: onlineMetadata,
                preserveLocalTitleAndArtist: preserveLocalTitleAndArtist
            )
            if (updatedTrack.year ?? 0) >= 1900 {
                newVerifiedGood.append(updatedDiff)
            } else {
                self.unmatchedTrackIDs.insert(updatedTrack.id)
            }

            let progressVal = 0.35 + (Double(idx + 1) / Double(total)) * 0.40
            if !settings.writeMetadataToAudioFiles {
                self.enrichProcessedCount = idx + 1
                onCountProgress?(idx + 1, total)
            }
            if idx % 10 == 0 || idx == total - 1 {
                onProgress?(progressVal, "Step 2/3: Applying metadata (\(idx + 1)/\(total)): \(finalTitle)")
                await Task.yield()
            }
        }

        // MARK: - Step 2.5: Lossless Audio File Tag Writing with Bounded Worker Pool & On-Demand Artwork Loading
        if settings.writeMetadataToAudioFiles && !fileTaggingQueue.isEmpty {
            let taggingTotal = fileTaggingQueue.count
            var taggingDone = 0
            self.enrichTotalCount = taggingTotal
            self.enrichProcessedCount = 0
            onCountProgress?(0, taggingTotal)
            onProgress?(0.75, "Step 3/3: Embedding tags into audio files on disk (0/\(taggingTotal))...")

            let maxTagWorkers = 4
            var queueIndex = 0

            await withTaskGroup(of: Void.self) { group in
                while queueIndex < taggingTotal && queueIndex < maxTagWorkers {
                    let item = fileTaggingQueue[queueIndex]
                    queueIndex += 1
                    group.addTask {
                        let artData: Data?
                        if let artKey = item.artworkKey {
                            artData = await ArtworkCacheService.shared.loadArtwork(key: artKey)
                        } else {
                            artData = nil
                        }
                        _ = await AudioFileMetadataWriter.shared.writeMetadata(
                            to: item.url,
                            title: item.track.title,
                            artist: item.track.artist,
                            album: item.track.album,
                            albumArtist: item.track.albumArtist,
                            year: item.track.year,
                            genre: item.track.genre,
                            trackNumber: item.track.trackNumber,
                            totalTracks: item.track.totalTracks,
                            discNumber: item.track.discNumber,
                            artworkData: artData
                        )
                    }
                }

                for await _ in group {
                    taggingDone += 1
                    self.enrichProcessedCount = taggingDone
                    self.enrichTotalCount = taggingTotal
                    onCountProgress?(taggingDone, taggingTotal)
                    let p = 0.75 + (Double(taggingDone) / Double(max(1, taggingTotal))) * 0.15
                    let activeTrackName = taggingDone <= fileTaggingQueue.count ? fileTaggingQueue[taggingDone - 1].track.title : ""
                    onProgress?(p, "Writing audio tags (\(taggingDone)/\(taggingTotal)): \(activeTrackName)")

                    if queueIndex < taggingTotal {
                        let nextItem = fileTaggingQueue[queueIndex]
                        queueIndex += 1
                        group.addTask {
                            let nextArtData: Data?
                            if let nextArtKey = nextItem.artworkKey {
                                nextArtData = await ArtworkCacheService.shared.loadArtwork(key: nextArtKey)
                            } else {
                                nextArtData = nil
                            }
                            _ = await AudioFileMetadataWriter.shared.writeMetadata(
                                to: nextItem.url,
                                title: nextItem.track.title,
                                artist: nextItem.track.artist,
                                album: nextItem.track.album,
                                albumArtist: nextItem.track.albumArtist,
                                year: nextItem.track.year,
                                genre: nextItem.track.genre,
                                trackNumber: nextItem.track.trackNumber,
                                totalTracks: nextItem.track.totalTracks,
                                discNumber: nextItem.track.discNumber,
                                artworkData: nextArtData
                            )
                        }
                    }
                }
            }
        }

        // MARK: - Step 3: Single Transaction Library & Cache Persistence
        onProgress?(0.92, "Rebuilding albums and updating discographies...")
        rebuildAlbumsAndArtists()
        await recalculateDuplicates()

        onProgress?(0.96, "Saving library database...")
        saveLibrary()
        saveEnrichmentCache()
        saveDownloadedMetadataCache()

        // Clean up diff lists and update verified good tracks only AFTER file tagging and persistence are complete
        self.enrichmentDiffs.removeAll { processedTrackIDs.contains($0.id) }
        self.unmatchedTrackIDs.subtract(processedTrackIDs)
        self.verifiedGoodDiffs.removeAll { processedTrackIDs.contains($0.id) }
        self.verifiedGoodDiffs.append(contentsOf: newVerifiedGood)

        // MARK: - Step 4: Verification & Resource Cleanup (Purge memory cache)
        onProgress?(0.99, "Verifying applied changes and finalizing...")
        fileTaggingQueue.removeAll(keepingCapacity: false)
        await MusicMetadataService.shared.clearCache()
        await ArtworkCacheService.shared.clearMemoryCache()

        AppLogger.metadata.info("[Enrichment Complete] Successfully enriched \(enrichedCount) tracks with verified online metadata.")
        onProgress?(1.0, "Enrichment complete! Successfully enriched \(enrichedCount) tracks.")
        return enrichedCount
    }

    /// Checks metadata for all tracks in a specific album and returns their side-by-side diffs.
    public func checkMetadataForAlbum(album: Album, source: MetadataAPIOption = .all) async -> [MetadataDiff] {
        // Catalog songs
        let catalogSongs = await MusicMetadataService.shared.searchAlbumSongs(
            album: album.title,
            artist: album.artist,
            source: source
        )

        // Diffs
        var diffs: [MetadataDiff] = []
        for local in album.tracks {
            // Sig
            let sig = MetadataSanitizer.sanitize(track: local)
            if let best = DisambiguationMatcher.bestMatch(for: sig, in: catalogSongs ?? []) {
                // Diff
                let diff = MetadataDiff(localTrack: local, onlineMetadata: best, preserveLocalTitleAndArtist: true)
                diffs.append(diff)
            } else if let single = await MusicMetadataService.shared.findExactMatch(for: local, source: source) {
                // Diff
                let diff = MetadataDiff(localTrack: local, onlineMetadata: single, preserveLocalTitleAndArtist: true)
                diffs.append(diff)
            }
        }
        return diffs
    }

    /// Finds local tracks matching an online album and generates side-by-side enrichment diffs.
    public func checkMetadataForOnlineAlbum(title: String, artist: String, source: MetadataAPIOption = .all) async -> [MetadataDiff] {
        // Target tracks
        var targetTracks: [Track] = []
        if let localAlbum = findAlbum(title: title, artist: artist) {
            targetTracks = localAlbum.tracks
        } else {
            // Clean title
            let cleanTitle = FuzzyMatcher.normalize(title)
            // Clean artist
            let cleanArtist = FuzzyMatcher.normalize(artist)
            targetTracks = tracks.filter { track in
                // T album
                let tAlbum = FuzzyMatcher.normalize(track.album)
                // T artist
                let tArtist = FuzzyMatcher.normalize(track.artist)
                return (tAlbum == cleanTitle || tAlbum.contains(cleanTitle) || cleanTitle.contains(tAlbum)) &&
                       (tArtist == cleanArtist || tArtist.contains(cleanArtist) || cleanArtist.contains(tArtist))
            }
        }

        // Ensure preconditions are met before proceeding
        guard !targetTracks.isEmpty else { return [] }

        // Catalog songs
        let catalogSongs = await MusicMetadataService.shared.searchAlbumSongs(
            album: title,
            artist: artist,
            source: source
        )

        // Diffs
        var diffs: [MetadataDiff] = []
        for local in targetTracks {
            // Sig
            let sig = MetadataSanitizer.sanitize(track: local)
            if let best = DisambiguationMatcher.bestMatch(for: sig, in: catalogSongs ?? []) {
                // Diff
                let diff = MetadataDiff(localTrack: local, onlineMetadata: best, preserveLocalTitleAndArtist: true)
                diffs.append(diff)
            } else if let single = await MusicMetadataService.shared.findExactMatch(for: local, source: source) {
                // Diff
                let diff = MetadataDiff(localTrack: local, onlineMetadata: single, preserveLocalTitleAndArtist: true)
                diffs.append(diff)
            }
        }
        return diffs
    }


    /// Finds all local tracks by an artist, including fuzzy/case-insensitive/punctuation duplicates (e.g., "J Cole", "J. COLE", "j. cole").
    public func findTracksForArtistDiscography(artistName: String) -> [Track] {
        let normalizedTarget = FuzzyMatcher.normalize(artistName)
        guard !normalizedTarget.isEmpty else { return [] }
        return tracks.filter { track in
            let normalizedTrackArtist = track.normalizedArtist
            if normalizedTrackArtist == normalizedTarget { return true }
            if track.artist.localizedCaseInsensitiveCompare(artistName) == .orderedSame { return true }
            // Check similarity score for minor variations / punctuation differences
            let score = FuzzyMatcher.evaluateScore(cleanText: normalizedTrackArtist, cleanQuery: normalizedTarget)
            return score >= 85
        }
    }

    /// Triggers a multi-source (iTunes + Deezer + MusicBrainz) discography scan specifically for all tracks of an artist.
    public func scanArtistDiscographyMetadata(artistName: String, source: MetadataAPIOption = .all) {
        let targetArtist = findArtist(name: artistName) ?? artists.first(where: {
            $0.name.localizedCaseInsensitiveCompare(artistName) == .orderedSame ||
            ArtistParser.canonicalArtistKey($0.name) == ArtistParser.canonicalArtistKey(artistName)
        })

        // Strictly isolate artist's own albums and exclude featured-on albums!
        let ownAlbums: [Album] = {
            if let target = targetArtist {
                return target.albums.filter {
                    !$0.isFeaturedAlbum(for: artistName, joinedArtists: settings.joinedArtists)
                }
            } else {
                return albums.filter {
                    $0.isLeadOrCollaborativeAlbum(for: artistName, joinedArtists: settings.joinedArtists) &&
                    !$0.isFeaturedAlbum(for: artistName, joinedArtists: settings.joinedArtists)
                }
            }
        }()

        guard !ownAlbums.isEmpty else { return }

        isScanningArtistDiscography = true
        isDiscographyScanComplete = false
        activeDiscographyScanArtistName = artistName
        discographyScanProgress = 0.0
        discographyScanStatusText = "Scanning discography for \(artistName)..."
        discographyScanResult = nil

        let totalAlbumsCount = Double(ownAlbums.count)
        let allLibraryTracks = self.tracks
        let allLibraryAlbums = self.albums

        Task(priority: .userInitiated) { [weak self] in
            guard let self = self else { return }

            var scannedAlbumItems: [DiscographyAlbumReviewItem] = []
            scannedAlbumItems.reserveCapacity(ownAlbums.count)

            for (index, localAlbum) in ownAlbums.enumerated() {
                let progressFraction = Double(index) / totalAlbumsCount
                await MainActor.run {
                    self.discographyScanProgress = progressFraction
                    self.discographyScanStatusText = "Scanning (\(index + 1)/\(ownAlbums.count)): \"\(localAlbum.title)\"..."
                }

                // 1. Search online albums for this specific album (exact path as AlbumMetadataSheet)
                let searchQuery = "\(localAlbum.artist) \(localAlbum.title)".trimmingCharacters(in: .whitespacesAndNewlines)
                let candidateAlbums = await MusicMetadataService.shared.searchOnlineAlbums(query: searchQuery, source: source)

                let onlineAlbumCandidate: OnlineAlbumItem?
                if let first = candidateAlbums.first {
                    onlineAlbumCandidate = first
                } else {
                    let fallbackCandidates = await MusicMetadataService.shared.searchOnlineAlbums(query: localAlbum.title, source: source)
                    onlineAlbumCandidate = fallbackCandidates.first(where: {
                        let candArtist = FuzzyMatcher.normalize($0.artistName)
                        let artNorm = FuzzyMatcher.normalize(artistName)
                        return candArtist == artNorm || candArtist.contains(artNorm) || artNorm.contains(candArtist)
                    }) ?? fallbackCandidates.first
                }

                guard let bestOnlineAlbum = onlineAlbumCandidate else {
                    continue
                }

                // 2. Fetch track cuts for this online album
                let cuts = await MusicMetadataService.shared.fetchOnlineAlbumCuts(albumItem: bestOnlineAlbum)
                guard !cuts.isEmpty else { continue }

                // 3. Optimal bipartite matching with candidate tracks
                let (assignments, unmatchedTracks) = await Task.detached(priority: .userInitiated) { () -> ([DisambiguationMatcher.AlbumCutAssignment], [Track]) in
                    let localIDs = Set(localAlbum.tracks.map { $0.id })
                    var cutTitles = Set<String>()
                    for cut in cuts {
                        cutTitles.insert(FuzzyMatcher.normalize(cut.title))
                        let sig = MetadataSanitizer.buildSignature(title: cut.title, artist: cut.artist, album: cut.album)
                        cutTitles.insert(FuzzyMatcher.normalize(sig.coreTitle))
                    }

                    let cleanAlbumArtist = FuzzyMatcher.normalize(localAlbum.artist)
                    let cleanOnlineArtist = FuzzyMatcher.normalize(bestOnlineAlbum.artistName)

                    var candidateTracks = localAlbum.tracks
                    var seenIDs = localIDs

                    for track in allLibraryTracks {
                        guard !seenIDs.contains(track.id) else { continue }
                        let tTitle = FuzzyMatcher.normalize(track.title)
                        let sig = MetadataSanitizer.sanitize(track: track)
                        let tCoreTitle = FuzzyMatcher.normalize(sig.coreTitle)
                        guard cutTitles.contains(tTitle) || cutTitles.contains(tCoreTitle) else { continue }

                        let tArtist = FuzzyMatcher.normalize(track.artist)
                        let isArtistMatch = (!cleanAlbumArtist.isEmpty && (tArtist == cleanAlbumArtist || tArtist.contains(cleanAlbumArtist) || cleanAlbumArtist.contains(tArtist))) ||
                                            (!cleanOnlineArtist.isEmpty && (tArtist == cleanOnlineArtist || tArtist.contains(cleanOnlineArtist) || cleanOnlineArtist.contains(tArtist)))

                        if isArtistMatch {
                            candidateTracks.append(track)
                            seenIDs.insert(track.id)
                        }
                    }

                    let (matched, _) = DisambiguationMatcher.matchAlbumTracklistToCandidates(
                        onlineTracks: cuts,
                        albumTitle: bestOnlineAlbum.title,
                        albumArtist: bestOnlineAlbum.artistName,
                        candidateTracks: candidateTracks
                    )

                    var matchedInAlbum: Set<UUID> = []
                    for a in matched {
                        guard let local = a.localTrack else { continue }
                        if localAlbum.tracks.contains(where: { $0.id == local.id }) {
                            matchedInAlbum.insert(local.id)
                        }
                    }
                    let unmatched = localAlbum.tracks.filter { !matchedInAlbum.contains($0.id) }
                    return (matched, unmatched)
                }.value

                // 4. Resolve unmatched tracks (alternates / other album moves / keep in main)
                var unmatchedActions: [UUID: UnmatchedTrackAction] = [:]
                if !unmatchedTracks.isEmpty {
                    let resolvedActions = await AlbumOrganizationService.shared.resolveAllUnmatchedTracks(
                        tracks: unmatchedTracks,
                        currentAlbum: localAlbum,
                        onlineAlbum: bestOnlineAlbum,
                        onlineCuts: cuts,
                        libraryAlbums: allLibraryAlbums
                    )
                    for (id, action) in resolvedActions {
                        unmatchedActions[id] = action
                    }
                }

                // 5. Categorize album
                let itemCategory: DiscographyReviewCategory
                switch localAlbum.releaseSection {
                case .alternates: itemCategory = .alternates
                case .singlesAndEPs: itemCategory = .singles
                case .albums, .featuredOn: itemCategory = .albums
                }

                let reviewItem = DiscographyAlbumReviewItem(
                    album: localAlbum,
                    selectedOnlineAlbum: bestOnlineAlbum,
                    onlineCuts: cuts,
                    assignments: assignments,
                    unmatchedTracks: unmatchedTracks,
                    unmatchedActions: unmatchedActions,
                    category: itemCategory
                )
                scannedAlbumItems.append(reviewItem)
            }

            // Categorize into final result
            var studioAlbums: [DiscographyAlbumReviewItem] = []
            var singles: [DiscographyAlbumReviewItem] = []
            var alternates: [DiscographyAlbumReviewItem] = []

            for item in scannedAlbumItems {
                switch item.category {
                case .albums:
                    studioAlbums.append(item)
                case .singles:
                    singles.append(item)
                case .alternates:
                    alternates.append(item)
                }
            }

            let sortBlock: (DiscographyAlbumReviewItem, DiscographyAlbumReviewItem) -> Bool = { lhs, rhs in
                let yL = lhs.album.resolvedYear ?? lhs.album.year ?? 0
                let yR = rhs.album.resolvedYear ?? rhs.album.year ?? 0
                if yL != yR { return yL > yR }
                return lhs.album.title.localizedCaseInsensitiveCompare(rhs.album.title) == .orderedAscending
            }
            studioAlbums.sort(by: sortBlock)
            singles.sort(by: sortBlock)
            alternates.sort(by: sortBlock)

            let finalResult = DiscographyScanResult(
                artistName: artistName,
                albums: studioAlbums,
                singles: singles,
                alternates: alternates
            )

            await MainActor.run {
                self.discographyScanResult = finalResult
                self.discographyScanProgress = 1.0
                self.discographyScanStatusText = "Scan Complete • \(finalResult.totalMatchesCount) Albums Matched"
                self.isScanningArtistDiscography = false
                self.isDiscographyScanComplete = true
            }
        }
    }

    /// Applies and commits the reviewed multi-source discography scan result to local audio tracks and files on disk.
    public func commitDiscographyScanResult(
        _ result: DiscographyScanResult,
        onProgress: (@Sendable (Double, String) -> Void)? = nil
    ) async {
        let allItems = result.albums + result.singles + result.alternates
        guard !allItems.isEmpty else {
            onProgress?(1.0, "No albums to update.")
            return
        }

        let total = Double(allItems.count)
        var appliedCount = 0

        for (index, item) in allItems.enumerated() {
            let progressFraction = Double(index) / total
            onProgress?(progressFraction, "Applying album (\(index + 1)/\(allItems.count)): \"\(item.album.title)\"...")

            // Compute active assignments based on rejected/accepted track IDs and locks
            var activeAssignments: [DisambiguationMatcher.AlbumCutAssignment] = []
            for assignment in item.assignments {
                guard let local = assignment.localTrack else { continue }
                guard !item.lockedTrackIDs.contains(local.id) else { continue }
                let isLocalInAlbum = item.album.tracks.contains(where: { $0.id == local.id })
                if isLocalInAlbum {
                    if !item.rejectedTrackIDs.contains(local.id) {
                        activeAssignments.append(assignment)
                    }
                } else {
                    if item.acceptedTrackIDs.contains(local.id) {
                        activeAssignments.append(assignment)
                    }
                }
            }

            let targetTracks = activeAssignments.compactMap { $0.localTrack }
            let tracksToApply = targetTracks.isEmpty ? item.album.tracks : targetTracks

            // Filter unmatched actions to exclude locked tracks
            var activeUnmatchedActions = item.unmatchedActions
            for lockedID in item.lockedTrackIDs {
                activeUnmatchedActions.removeValue(forKey: lockedID)
            }

            let success = await applyOnlineAlbumToAlbum(
                album: item.album,
                onlineAlbum: item.selectedOnlineAlbum,
                onlineTracks: item.onlineCuts,
                preserveLocalTitleAndArtist: false,
                specificTracksToApply: tracksToApply,
                specificAssignments: activeAssignments,
                unmatchedActions: activeUnmatchedActions
            )

            if success {
                appliedCount += 1
            }
        }

        onProgress?(1.0, "Successfully updated \(appliedCount) albums.")
    }

    /// Launches an isolated background metadata scan off the main thread.
    public func startBackgroundMetadataScan(for customTracks: [Track]? = nil, forceRecheck: Bool = false) {
        // Ensure preconditions are met before proceeding
        guard !isBackgroundCheckingMetadata else { return }
        let rawTracks = customTracks ?? self.tracks
        let tracksToScan = rawTracks.filter { !isTrackExcludedFromTagEnrichment($0) }
        guard !tracksToScan.isEmpty else { return }

        isBackgroundCheckingMetadata = true
        isBackgroundCheckingMetadataPaused = false
        backgroundCheckProgress = 0.0
        backgroundCheckScannedCount = 0
        backgroundCheckTotalCount = tracksToScan.count
        backgroundCheckStatusText = "Initializing metadata scan..."

        // Immediately index any tracks with complete tags so they're recognized as Good right away
        self.indexCompleteTracksIntoVerifiedGood()

        // Diffs
        let diffs = self.enrichmentDiffs
        // Good
        let good = self.verifiedGoodDiffs
        // Unmatched
        let unmatched = self.unmatchedTrackIDs
        // File system location for storage url
        let storageURL = self.storageDirectoryURL

        Task { [weak self] in
            await BackgroundMetadataScanner.shared.startScan(
                tracks: tracksToScan,
                existingDiffs: diffs,
                existingGood: good,
                existingUnmatched: unmatched,
                forceRecheck: forceRecheck,
                storageDirectoryURL: storageURL,
                onProgress: { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self = self else { return }
                        self.backgroundCheckProgress = progress.progress
                        self.backgroundCheckScannedCount = progress.scannedCount
                        self.backgroundCheckTotalCount = progress.totalCount
                        self.backgroundCheckStatusText = progress.statusText
                        if !progress.enrichmentDiffs.isEmpty || !progress.verifiedGoodDiffs.isEmpty || !progress.unmatchedTrackIDs.isEmpty {
                            self.enrichmentDiffs = progress.enrichmentDiffs
                            self.verifiedGoodDiffs = progress.verifiedGoodDiffs
                            self.unmatchedTrackIDs = progress.unmatchedTrackIDs
                        }
                    }
                },
                onComplete: { [weak self] result in
                    Task { @MainActor [weak self] in
                        guard let self = self else { return }
                        self.enrichmentDiffs = result.enrichmentDiffs
                        self.verifiedGoodDiffs = result.verifiedGoodDiffs
                        self.unmatchedTrackIDs = result.unmatchedTrackIDs
                        self.isBackgroundCheckingMetadata = false
                        self.isBackgroundCheckingMetadataPaused = false
                        self.backgroundCheckProgress = 1.0
                        self.backgroundCheckScannedCount = self.backgroundCheckTotalCount
                        self.backgroundCheckStatusText = "Library analysis complete."
                        self.saveEnrichmentCache()
                    }
                }
            )
        }
    }

    /// Pauses any currently active background scan.
    public func pauseBackgroundMetadataScan() {
        Task {
            await BackgroundMetadataScanner.shared.pause()
            await MainActor.run {
                self.isBackgroundCheckingMetadataPaused = true
            }
        }
    }

    /// Resumes a paused background scan.
    public func resumeBackgroundMetadataScan() {
        Task {
            await BackgroundMetadataScanner.shared.resume()
            await MainActor.run {
                self.isBackgroundCheckingMetadataPaused = false
            }
        }
    }

    /// Cancels any currently active background scan.
    public func cancelBackgroundMetadataScan() {
        Task {
            await BackgroundMetadataScanner.shared.cancel()
            await MainActor.run {
                self.isBackgroundCheckingMetadata = false
                self.isBackgroundCheckingMetadataPaused = false
                self.saveEnrichmentCache()
            }
        }
    }

    /// Triggers a full rescan of all metadata from scratch.
    public func rescanAllMetadata() {
        startBackgroundMetadataScan(forceRecheck: false)
    }

    /// Audits all library tracks and immediately indexes any tracks whose tags are filled in the app's cache into `verifiedGoodDiffs`.
    public func indexCompleteTracksIntoVerifiedGood() {
        let currentTracks = self.tracks.filter { !self.isTrackExcludedFromTagEnrichment($0) }
        let currentExistingIDs = Set(verifiedGoodDiffs.map { $0.localTrack.id })
        let currentDiffIDs = Set(enrichmentDiffs.map { $0.localTrack.id })

        Task.detached(priority: .background) { [weak self] in
            var newGood: [MetadataDiff] = []
            var existingIDs = currentExistingIDs

            for track in currentTracks {
                if existingIDs.contains(track.id) || currentDiffIDs.contains(track.id) {
                    continue
                }

                var effectiveTrack = track
                var isComplete = effectiveTrack.isComplete7CoreTags

                // If artwork key is nil, check if album artwork is available in the app's cache
                if !isComplete && effectiveTrack.artworkKey == nil {
                    let albumKey = ArtworkCacheService.albumArtworkKey(artist: effectiveTrack.artist, album: effectiveTrack.album)
                    if ArtworkCacheService.hasCachedArtworkFile(key: albumKey) {
                        effectiveTrack = effectiveTrack.withArtworkKey(albumKey)
                        isComplete = effectiveTrack.isComplete7CoreTags
                    }
                }

                if isComplete {
                    let syntheticOnline = OnlineTrackMetadata(
                        id: "local_verified_\(effectiveTrack.id)",
                        title: effectiveTrack.title,
                        artist: effectiveTrack.artist,
                        album: effectiveTrack.album,
                        albumArtist: effectiveTrack.albumArtist,
                        releaseDate: nil,
                        releaseYear: effectiveTrack.year,
                        genre: effectiveTrack.genre,
                        trackNumber: effectiveTrack.trackNumber,
                        totalTracks: effectiveTrack.totalTracks,
                        discNumber: effectiveTrack.discNumber,
                        duration: effectiveTrack.duration,
                        artworkURL: nil,
                        previewURL: nil,
                        sourceAPI: "Cache Tags Verified",
                        isCompilation: false
                    )
                    let diff = MetadataDiff(localTrack: effectiveTrack, onlineMetadata: syntheticOnline, preserveLocalTitleAndArtist: true)
                    newGood.append(diff)
                    existingIDs.insert(effectiveTrack.id)
                }
            }

            if !newGood.isEmpty {
                let goodToAppend = newGood
                await MainActor.run { [weak self] in
                    guard let self = self else { return }
                    self.verifiedGoodDiffs.append(contentsOf: goodToAppend)
                    let addedIDs = Set(goodToAppend.map { $0.localTrack.id })
                    self.unmatchedTrackIDs.subtract(addedIDs)
                    self.saveEnrichmentCache()
                    AppLogger.metadata.info("[LibraryStore] Indexed \(goodToAppend.count) complete cached tracks directly into Verified Good.")
                }
            }
        }
    }

    // MARK: - Manual Collaborative Albums

    /// Checks if an album is manually designated as a collaborative album.
    public func isCollaborativeAlbum(_ album: Album) -> Bool {
        if settings.manualCollaborativeAlbumIDs.contains(album.id) {
            return true
        }
        let trackIDStrings = album.tracks.map { $0.id.uuidString }
        if !trackIDStrings.isEmpty && trackIDStrings.allSatisfy({ settings.originalAlbumArtistsByTrackID[$0] != nil }) {
            return true
        }
        return false
    }

    /// Toggles the collaborative status of an album.
    public func toggleCollaborativeAlbum(_ album: Album) {
        if isCollaborativeAlbum(album) {
            revertCollaborativeAlbum(album)
        } else {
            makeCollaborativeAlbum(album)
        }
    }

    /// Marks an album as collaborative, setting all artists in each track as album artists, and persisting the original values.
    public func makeCollaborativeAlbum(_ album: Album) {
        settings.manualCollaborativeAlbumIDs.insert(album.id)

        // Find all tracks in the library belonging to this album
        let albumTrackIDs = Set(album.tracks.map { $0.id })
        guard !albumTrackIDs.isEmpty else { return }

        // Find all artists present across the album tracks (ONLY track.artist, strictly excluding title features!)
        var distinctArtists: [String] = []
        var seenArtists = Set<String>()
        for track in album.tracks {
            let artistsOnTrack = ArtistParser.parseArtists(from: track.artist)
            for artist in artistsOnTrack {
                let clean = artist.trimmingCharacters(in: .whitespacesAndNewlines)
                let canon = ArtistParser.canonicalArtistKey(clean)
                if !canon.isEmpty && !ArtistParser.isGenericArtistName(clean) && seenArtists.insert(canon).inserted {
                    distinctArtists.append(clean)
                }
            }
        }
        guard !distinctArtists.isEmpty else { return }
        let unifiedAlbumArtist = ArtistParser.formatDisplayArtist(distinctArtists)

        for i in 0..<tracks.count {
            if albumTrackIDs.contains(tracks[i].id) {
                let trackIDStr = tracks[i].id.uuidString
                // Preserve original album artist if not already stored
                if settings.originalAlbumArtistsByTrackID[trackIDStr] == nil {
                    settings.originalAlbumArtistsByTrackID[trackIDStr] = tracks[i].albumArtist ?? "__NIL__"
                }

                // Set all album tracks uniformly to the unified album artist
                tracks[i] = tracks[i].withAlbumArtist(unifiedAlbumArtist)
            }
        }

        rebuildAlbumsAndArtists()

        // Also track the newly generated album ID so lookup by ID remains instant
        if let firstTrackID = album.tracks.first?.id,
           let newAlbum = self.albums.first(where: { $0.tracks.contains(where: { $0.id == firstTrackID }) }) {
            settings.manualCollaborativeAlbumIDs.insert(newAlbum.id)
        }

        saveLibrary()
        saveSettings()
    }

    /// Reverts an album back to default, restoring original album artists for each track.
    public func revertCollaborativeAlbum(_ album: Album) {
        settings.manualCollaborativeAlbumIDs.remove(album.id)

        let albumTrackIDs = Set(album.tracks.map { $0.id })
        for i in 0..<tracks.count {
            if albumTrackIDs.contains(tracks[i].id) {
                let trackIDStr = tracks[i].id.uuidString
                if let original = settings.originalAlbumArtistsByTrackID[trackIDStr] {
                    tracks[i] = tracks[i].withAlbumArtist(original == "__NIL__" ? nil : original)
                    settings.originalAlbumArtistsByTrackID.removeValue(forKey: trackIDStr)
                }
            }
        }

        rebuildAlbumsAndArtists()

        // Remove any new/reverted IDs from manualCollaborativeAlbumIDs
        if let firstTrackID = album.tracks.first?.id,
           let revertedAlbum = self.albums.first(where: { $0.tracks.contains(where: { $0.id == firstTrackID }) }) {
            settings.manualCollaborativeAlbumIDs.remove(revertedAlbum.id)
        }

        saveLibrary()
        saveSettings()
    }

    // MARK: - Album Merges

    /// Other albums that share punctuation-preserving artist+title with `album` or matching edition-normalized title
    /// within the same release section and compatible album artists (excludes self / already-merged members).
    public func mergeCandidates(for album: Album) -> [Album] {
        var candidates: [Album] = []
        var seenIDs = Set<String>()
        seenIDs.insert(album.id)

        // 1. Exact identity key matches (fast path)
        for sibling in albumsSharingIdentityKey(album.identityKey) where seenIDs.insert(sibling.id).inserted {
            candidates.append(sibling)
        }

        // 2. Edition-normalized title and artist compatibility match across active albums
        let normTitle = Self.normalizeAlbumTitleForMerge(album.title)
        if !normTitle.isEmpty && normTitle != "unknown album" {
            let albumCanonical = ArtistParser.canonicalArtistKey(album.artist)
            let isUnknown = MetadataSanitizer.isUnknownArtist(album.artist)
            let albumParsedArtists = ArtistParser.parseArtists(from: album.artist)
                .filter { !MetadataSanitizer.isUnknownArtist($0) && $0.lowercased() != "various artists" }
            let albumFirstArtist = albumParsedArtists.first.map { ArtistParser.canonicalArtistKey($0) }
            let albumArtistSet = Set(albumParsedArtists.map { ArtistParser.canonicalArtistKey($0) })
            let albumTrackAlbumArtists = Set(
                album.tracks.compactMap { $0.albumArtist?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty && !MetadataSanitizer.isUnknownArtist($0) && $0.lowercased() != "various artists" }
                    .map { ArtistParser.canonicalArtistKey($0) }
            )

            for other in albums where !seenIDs.contains(other.id) {
                guard Self.normalizeAlbumTitleForMerge(other.title) == normTitle else { continue }
                guard !isUnknown, !MetadataSanitizer.isUnknownArtist(other.artist) else { continue }

                let otherCanonical = ArtistParser.canonicalArtistKey(other.artist)
                var isMatch = !albumCanonical.isEmpty && (albumCanonical == otherCanonical)

                if !isMatch {
                    let otherParsedArtists = ArtistParser.parseArtists(from: other.artist)
                        .filter { !MetadataSanitizer.isUnknownArtist($0) && $0.lowercased() != "various artists" }
                    let otherFirstArtist = otherParsedArtists.first.map { ArtistParser.canonicalArtistKey($0) }
                    let otherArtistSet = Set(otherParsedArtists.map { ArtistParser.canonicalArtistKey($0) })

                    // Shared primary/lead artist (e.g. "Drake" vs "Drake feat. Nicki Minaj")
                    if let firstA = albumFirstArtist, let firstB = otherFirstArtist, !firstA.isEmpty, firstA == firstB {
                        isMatch = true
                    }
                    // Subset/superset artist containment
                    else if (!albumArtistSet.isEmpty && otherArtistSet.isSuperset(of: albumArtistSet)) ||
                            (!otherArtistSet.isEmpty && albumArtistSet.isSuperset(of: otherArtistSet)) {
                        isMatch = true
                    }
                    // Explicit track album-artist match
                    else if !albumTrackAlbumArtists.isEmpty {
                        let otherTrackAlbumArtists = Set(
                            other.tracks.compactMap { $0.albumArtist?.trimmingCharacters(in: .whitespacesAndNewlines) }
                                .filter { !$0.isEmpty && !MetadataSanitizer.isUnknownArtist($0) && $0.lowercased() != "various artists" }
                                .map { ArtistParser.canonicalArtistKey($0) }
                        )
                        if !albumTrackAlbumArtists.isDisjoint(with: otherTrackAlbumArtists) {
                            isMatch = true
                        }
                    }
                }

                if isMatch && seenIDs.insert(other.id).inserted {
                    candidates.append(other)
                }
            }
        }

        guard !candidates.isEmpty else { return [] }
        let mergedAway = Set(settings.albumMergeGroups.flatMap { group -> [String] in
            // Members other than primary are gone from `albums`; still exclude ids already tied to this album's group.
            if group.primaryID == album.id || group.memberIDs.contains(album.id) {
                return group.memberIDs.filter { $0 != album.id }
            }
            return []
        })
        return candidates.filter { !mergedAway.contains($0.id) }
            .sorted { lhs, rhs in
                if lhs.tracks.count != rhs.tracks.count { return lhs.tracks.count > rhs.tracks.count }
                return lhs.id < rhs.id
            }
    }

    /// Whether the MERGE ALBUM? pill should show (manual mode only; dismissals ignored in automatic mode).
    public func shouldSuggestAlbumMerge(for album: Album) -> Bool {
        guard settings.albumMergeMode == .manually else { return false }
        let candidates = mergeCandidates(for: album)
        guard !candidates.isEmpty else { return false }
        let key = AlbumMergeGroup.suggestionKey(albumIDs: [album.id] + candidates.map(\.id))
        return !settings.dismissedAlbumMergeKeys.contains(key)
    }

    /// True when automatic mode should merge this album's candidates on open.
    public func shouldAutoMergeAlbum(for album: Album) -> Bool {
        settings.albumMergeMode == .automatically && !autoMergeCandidates(for: album).isEmpty
    }

    /// Candidates eligible for automatic merge (excludes pairs explicitly unmerged/dismissed by the user).
    public func autoMergeCandidates(for album: Album) -> [Album] {
        let candidates = mergeCandidates(for: album)
        guard !candidates.isEmpty else { return [] }
        return candidates.filter { candidate in
            let pairKey = AlbumMergeGroup.suggestionKey(albumIDs: [album.id, candidate.id])
            let groupKey = AlbumMergeGroup.suggestionKey(albumIDs: [album.id] + candidates.map(\.id))
            return !settings.dismissedAlbumMergeKeys.contains(pairKey) && !settings.dismissedAlbumMergeKeys.contains(groupKey)
        }
    }

    public func dismissAlbumMergeSuggestion(for album: Album) {
        let candidates = mergeCandidates(for: album)
        guard !candidates.isEmpty else { return }
        let key = AlbumMergeGroup.suggestionKey(albumIDs: [album.id] + candidates.map(\.id))
        settings.dismissedAlbumMergeKeys.insert(key)
        saveSettings()
    }

    /// Merges `otherIDs` into `primary` (current album). Persists so rebuild/resync keeps them together.
    public func mergeAlbums(into primary: Album, otherIDs: [String]) {
        let others = Array(Set(otherIDs)).filter { $0 != primary.id }
        guard !others.isEmpty else { return }
        for otherID in others {
            let pairKey = AlbumMergeGroup.suggestionKey(albumIDs: [primary.id, otherID])
            settings.dismissedAlbumMergeKeys.remove(pairKey)
        }
        var memberIDs = Set(others + [primary.id])

        // Collect releases (albumID, artworkKey, year) and artworks
        var releases: [MergedAlbumRelease] = []
        var artworkKeys: [String] = []

        let primaryReleaseArt = Self.preferredMergedArtworkKey(among: [primary.artworkKey] + primary.tracks.map(\.artworkKey))
        releases.append(MergedAlbumRelease(albumID: primary.id, artworkKey: primaryReleaseArt, year: primary.year))
        if let primaryArt = primaryReleaseArt, !primaryArt.isEmpty {
            artworkKeys.append(primaryArt)
        }

        for otherID in others {
            if let otherAlbum = albumsByID[otherID] ?? albums.first(where: { $0.id == otherID }) {
                let otherTrackArts = otherAlbum.tracks.map(\.artworkKey)
                let otherArt = Self.preferredMergedArtworkKey(among: [otherAlbum.artworkKey] + otherTrackArts)
                releases.append(MergedAlbumRelease(albumID: otherAlbum.id, artworkKey: otherArt, year: otherAlbum.year))
                if let art = otherArt, !art.isEmpty, !artworkKeys.contains(art) {
                    artworkKeys.append(art)
                }
            }
        }

        // Fold any existing groups that touch these ids into the new primary group.
        var remaining: [AlbumMergeGroup] = []
        var preservedPreferredYear: Int? = nil
        var preservedPreferredArtworkKey: String? = nil
        for group in settings.albumMergeGroups {
            let overlap = memberIDs.intersection(Set(group.memberIDs + [group.primaryID]))
            if overlap.isEmpty {
                remaining.append(group)
            } else {
                memberIDs.formUnion(group.memberIDs)
                memberIDs.insert(group.primaryID)
                if preservedPreferredYear == nil, let py = group.preferredYear {
                    preservedPreferredYear = py
                }
                if preservedPreferredArtworkKey == nil, let pk = group.preferredArtworkKey, !pk.isEmpty {
                    preservedPreferredArtworkKey = pk
                }
                for key in group.availableArtworkKeys where !artworkKeys.contains(key) {
                    artworkKeys.append(key)
                }
                for rel in group.memberReleases where !releases.contains(where: { $0.albumID == rel.albumID }) {
                    releases.append(rel)
                }
            }
        }
        // Only lock preferredArtworkKey if a previously pinned working key exists; otherwise applyAlbumMergeGroups resolves dynamically.
        let group = AlbumMergeGroup(
            primaryID: primary.id,
            memberIDs: Array(memberIDs),
            preferredArtworkKey: preservedPreferredArtworkKey,
            availableArtworkKeys: artworkKeys,
            preferredYear: preservedPreferredYear,
            memberReleases: releases
        )
        remaining.append(group)
        settings.albumMergeGroups = remaining
        // Dismiss this suggestion key so pill stays gone after merge.
        let key = AlbumMergeGroup.suggestionKey(albumIDs: Array(memberIDs))
        settings.dismissedAlbumMergeKeys.insert(key)
        saveSettings()
        // Instant UI: apply merges in-place
        applyPersistedAlbumMergesLocally()
        if settings.hideServerAlbumDuplicates,
           let merged = albums.first(where: { $0.id == primary.id }) {
            hideVisibleServerDuplicateTracks(among: merged.tracks, normalizeEditionTitles: true)
        }
        saveLibrary()
    }

    /// True when this album is the primary of a persisted merge group with at least one other member still relevant.
    public func hasUndoableAlbumMerge(_ album: Album) -> Bool {
        settings.albumMergeGroups.contains { $0.primaryID == album.id && $0.memberIDs.count > 1 }
    }

    /// True when this album is part of an active merge group with multiple members.
    public func isMergedAlbum(_ album: Album) -> Bool {
        settings.albumMergeGroups.contains { group in
            (group.primaryID == album.id || group.memberIDs.contains(album.id)) && group.memberIDs.count > 1
        }
    }

    /// Reconstructs the merged member albums (excluding primary) for display in the unmerge sheet.
    public func mergedMemberAlbums(for album: Album) -> [Album] {
        guard let group = settings.albumMergeGroups.first(where: {
            ($0.primaryID == album.id || $0.memberIDs.contains(album.id)) && $0.memberIDs.count > 1
        }) else { return [] }
        let otherIDs = group.memberIDs.filter { $0 != group.primaryID }
        guard !otherIDs.isEmpty else { return [] }

        let rebuilt = Self.buildAlbumsAndArtists(
            tracks: album.tracks,
            joinedArtists: settings.joinedArtists,
            manualCollaborativeAlbumIDs: settings.manualCollaborativeAlbumIDs,
            originalAlbumArtistsByTrackID: settings.originalAlbumArtistsByTrackID,
            verifiedGoodDiffs: verifiedGoodDiffs,
            downloadedMetadataCache: downloadedMetadataCache,
            scanMethod: settings.libraryScanMethod,
            serverSourceOrder: settings.serverSources.map(\.id),
            albumMergeGroups: []
        )
        let byID = Dictionary(rebuilt.albums.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return otherIDs.map { memberID in
            if let exact = byID[memberID] { return exact }
            let release = group.memberReleases.first(where: { $0.albumID == memberID })
            return Album(
                title: album.title,
                artist: album.artist,
                year: release?.year ?? album.year,
                genre: album.genre,
                artworkKey: release?.artworkKey ?? album.artworkKey,
                tracks: [],
                groupKey: memberID
            )
        }
    }

    /// All distinct album artwork keys for the merged releases in this group.
    public func mergedArtworkKeys(for album: Album) -> [String] {
        var result: [String] = []
        if let group = settings.albumMergeGroups.first(where: { $0.primaryID == album.id || $0.memberIDs.contains(album.id) }) {
            for key in group.availableArtworkKeys where !key.isEmpty && !result.contains(key) {
                result.append(key)
            }
        }
        if let current = album.artworkKey, !current.isEmpty, !result.contains(current) {
            result.append(current)
        }
        for track in album.tracks {
            if let key = track.artworkKey, !key.isEmpty, !result.contains(key) {
                result.append(key)
            }
        }
        return result
    }

    /// Distinct releases available for this merged album (with artwork and year).
    public func mergedReleases(for album: Album) -> [MergedAlbumRelease] {
        var results: [MergedAlbumRelease] = []
        var seenKeys = Set<String>()

        if let group = settings.albumMergeGroups.first(where: { $0.primaryID == album.id || $0.memberIDs.contains(album.id) }) {
            for rel in group.memberReleases {
                let key = (rel.artworkKey ?? "") + "_" + String(rel.year ?? 0)
                if seenKeys.insert(key).inserted {
                    results.append(rel)
                }
            }
            // Fallback for groups created before memberReleases was tracked
            for artKey in group.availableArtworkKeys where !artKey.isEmpty {
                if !results.contains(where: { $0.artworkKey == artKey }) {
                    let matchedYear = album.tracks.first(where: { $0.artworkKey == artKey })?.year ?? album.year
                    let key = artKey + "_" + String(matchedYear ?? 0)
                    if seenKeys.insert(key).inserted {
                        results.append(MergedAlbumRelease(albumID: UUID().uuidString, artworkKey: artKey, year: matchedYear))
                    }
                }
            }
        }

        // Ensure current album's artwork and year is represented if missing
        if let currentArt = album.artworkKey, !results.contains(where: { $0.artworkKey == currentArt }) {
            results.insert(MergedAlbumRelease(albumID: album.id, artworkKey: currentArt, year: album.year), at: 0)
        }

        return results
    }

    /// Explicitly pinned release year for this merged album, if set.
    public func preferredYear(for album: Album) -> Int? {
        settings.albumMergeGroups.first(where: { $0.primaryID == album.id || $0.memberIDs.contains(album.id) })?.preferredYear
    }

    /// Toggles the preferred release year override for a merged album.
    public func toggleMergedAlbumYear(year: Int, for album: Album) {
        var modified = false
        var updatedGroups: [AlbumMergeGroup] = []
        for var group in settings.albumMergeGroups {
            if group.primaryID == album.id || group.memberIDs.contains(album.id) {
                if group.preferredYear == year {
                    group.preferredYear = nil
                } else {
                    group.preferredYear = year
                }
                modified = true
            }
            updatedGroups.append(group)
        }
        guard modified else { return }
        settings.albumMergeGroups = updatedGroups
        saveSettings()
        applyPersistedAlbumMergesLocally()
        saveLibrary()
    }

    /// Updates the preferred artwork for a merged album and propagates it to the album and all its tracks.
    public func setMergedAlbumArtwork(key: String, for album: Album) {
        var modified = false
        var updatedGroups: [AlbumMergeGroup] = []
        for var group in settings.albumMergeGroups {
            if group.primaryID == album.id || group.memberIDs.contains(album.id) {
                group.preferredArtworkKey = key
                if !group.availableArtworkKeys.contains(key) {
                    group.availableArtworkKeys.append(key)
                }
                modified = true
            }
            updatedGroups.append(group)
        }
        guard modified else { return }
        settings.albumMergeGroups = updatedGroups
        saveSettings()
        applyPersistedAlbumMergesLocally()
        saveLibrary()
        if let current = AudioPlayerService.shared?.currentTrack,
           albumArtworkKeyByTrackID[current.id] == key || album.tracks.contains(where: { $0.id == current.id }) {
            AudioPlayerService.shared?.refreshNowPlayingArtwork()
        }
    }

    /// Unmerges a specific member album from a merged album group.
    public func unmergeAlbum(id otherID: String, from primaryAlbum: Album) {
        unmergeAlbums(ids: [otherID], from: primaryAlbum)
    }

    /// Unmerges multiple member albums from a merged album group efficiently.
    public func unmergeAlbums(ids otherIDs: [String], from primaryAlbum: Album) {
        let idSet = Set(otherIDs)
        guard !idSet.isEmpty else { return }
        var modified = false
        var updatedGroups: [AlbumMergeGroup] = []
        for var group in settings.albumMergeGroups {
            if group.primaryID == primaryAlbum.id || group.memberIDs.contains(primaryAlbum.id) {
                group.memberIDs.removeAll { idSet.contains($0) }
                if group.memberIDs.count > 1 {
                    updatedGroups.append(group)
                }
                modified = true
            } else {
                updatedGroups.append(group)
            }
        }
        guard modified else { return }
        settings.albumMergeGroups = updatedGroups
        for otherID in otherIDs {
            let pairKey = AlbumMergeGroup.suggestionKey(albumIDs: [primaryAlbum.id, otherID])
            settings.dismissedAlbumMergeKeys.insert(pairKey)
        }
        saveSettings()
        // Fast local regroup from tracks — updates albums/artists immediately without blocking SQLite
        rebuildAlbumStructureLocallyFromTracks()
        saveLibrary()
    }

    public func undoAlbumMerge(for album: Album) {
        let before = settings.albumMergeGroups.count
        settings.albumMergeGroups.removeAll { $0.primaryID == album.id }
        guard settings.albumMergeGroups.count != before else { return }
        saveSettings()
        // Instant UI: regroup from tracks with the updated merge list (undo cannot use apply-only).
        rebuildAlbumStructureLocallyFromTracks()
        rebuildAlbumsAndArtists()
        saveLibrary()
    }

    /// Cheap sync path for merge: apply `settings.albumMergeGroups` onto the live album/artist graphs.
    private func applyPersistedAlbumMergesLocally() {
        let base = AlbumsAndArtistsResult(
            tracks: tracks,
            albums: albums,
            artists: artists,
            artistLookupIndex: artistLookupIndex
        )
        let merged = Self.applyAlbumMergeGroups(
            settings.albumMergeGroups,
            to: base,
            joinedArtists: settings.joinedArtists
        )
        publishAlbumStructureLocally(
            albums: merged.albums,
            artists: merged.artists,
            lookup: merged.artistLookupIndex
        )
    }

    /// Sync regroup from tracks (needed for undo / when merges were removed).
    private func rebuildAlbumStructureLocallyFromTracks() {
        let built = Self.buildAlbumsAndArtists(
            tracks: tracks,
            joinedArtists: settings.joinedArtists,
            manualCollaborativeAlbumIDs: settings.manualCollaborativeAlbumIDs,
            originalAlbumArtistsByTrackID: settings.originalAlbumArtistsByTrackID,
            verifiedGoodDiffs: verifiedGoodDiffs,
            downloadedMetadataCache: downloadedMetadataCache,
            scanMethod: settings.libraryScanMethod,
            serverSourceOrder: settings.serverSources.map(\.id),
            albumMergeGroups: settings.albumMergeGroups
        )
        publishAlbumStructureLocally(
            albums: built.albums,
            artists: built.artists,
            lookup: built.artistLookupIndex
        )
    }

    /// Publishes albums/artists/lookups immediately so album pages refresh without waiting on async rebuild.
    private func publishAlbumStructureLocally(
        albums newAlbums: [Album],
        artists newArtists: [Artist],
        lookup: [String: Artist]
    ) {
        self.albums = newAlbums
        self.artists = newArtists
        self.artistLookupIndex = lookup
        rebuildAlbumLookups()
        invalidateSortedCaches()
        reconcileRecentAndPinnedItems()
        #if os(iOS)
        ArtistDetailView.invalidateDiscographyCache()
        #endif
        // album(forID:) prefers libraryView — patch it now so AlbumDetailView.currentAlbum updates instantly.
        let snap = LibraryViewBuilder.build(makeLibraryViewInput())
        publishLibraryView(snap)
        libraryContentGeneration &+= 1

        Task.detached(priority: .utility) {
            await LibraryRepository.shared.updateStructure(
                albums: newAlbums,
                artists: newArtists,
                lookup: lookup
            )
        }
    }

    /// Re-checks a single verified good track against online database.
    public func recheckVerifiedGoodTrack(_ track: Track) async -> Bool {
        verifiedGoodDiffs.removeAll { $0.id == track.id }
        // Match
        let match = await MusicMetadataService.shared.findExactMatch(for: track)
        if let match = match {
            // Diff
            let diff = MetadataDiff(localTrack: track, onlineMetadata: match, preserveLocalTitleAndArtist: true)
            if diff.fieldsEnrichedCount > 0 {
                enrichmentDiffs.removeAll { $0.id == track.id }
                enrichmentDiffs.append(diff)
            } else {
                verifiedGoodDiffs.append(diff)
            }
            saveEnrichmentCache()
            cacheDownloadedMetadata(track: track, onlineMetadata: match, wasApplied: false)
            return true
        } else {
            unmatchedTrackIDs.insert(track.id)
            saveEnrichmentCache()
            return false
        }
    }

    /// Re-checks all verified good tracks in the background queue.
    public func recheckAllVerifiedGoodTracks() {
        let tracksToRecheck = verifiedGoodDiffs.map { $0.localTrack }
        guard !tracksToRecheck.isEmpty else { return }
        self.verifiedGoodDiffs.removeAll()
        saveEnrichmentCache()
        startBackgroundMetadataScan(for: tracksToRecheck, forceRecheck: true)
    }

    /// Re-checks a single unmatched track against online database.
    public func recheckUnmatchedTrack(_ track: Track) async -> Bool {
        unmatchedTrackIDs.remove(track.id)
        // Match
        let match = await MusicMetadataService.shared.findExactMatch(for: track)
        if let match = match {
            // Diff
            let diff = MetadataDiff(localTrack: track, onlineMetadata: match, preserveLocalTitleAndArtist: true)
            if diff.fieldsEnrichedCount > 0 {
                enrichmentDiffs.removeAll { $0.id == track.id }
                enrichmentDiffs.append(diff)
            } else {
                verifiedGoodDiffs.removeAll { $0.id == track.id }
                verifiedGoodDiffs.append(diff)
            }
            saveEnrichmentCache()
            cacheDownloadedMetadata(track: track, onlineMetadata: match, wasApplied: false)
            return true
        } else {
            unmatchedTrackIDs.insert(track.id)
            saveEnrichmentCache()
            return false
        }
    }

    /// Re-checks a single track against a specific online provider (Apple Music, Deezer, MusicBrainz).
    /// If an exact match is found, updates `enrichmentDiffs` or `verifiedGoodDiffs` and caches the metadata.
    /// Returns the newly found `OnlineTrackMetadata` if matched.
    public func recheckTrackWithSpecificAPI(track: Track, source: MetadataAPIOption) async -> OnlineTrackMetadata? {
        let match = await MusicMetadataService.shared.findExactMatch(for: track, source: source)
        if let match = match {
            let diff = MetadataDiff(localTrack: track, onlineMetadata: match, preserveLocalTitleAndArtist: true)
            enrichmentDiffs.removeAll { $0.localTrack.id == track.id }
            verifiedGoodDiffs.removeAll { $0.localTrack.id == track.id }
            unmatchedTrackIDs.remove(track.id)

            if diff.fieldsEnrichedCount > 0 {
                enrichmentDiffs.append(diff)
            } else {
                verifiedGoodDiffs.append(diff)
            }
            saveEnrichmentCache()
            cacheDownloadedMetadata(track: track, onlineMetadata: match, wasApplied: false)
            return match
        }
        return nil
    }

    /// Re-checks all currently unmatched / ignored tracks in the background queue.
    public func recheckAllUnmatchedTracks() {
        let unmatchedList = unmatchedTracks
        guard !unmatchedList.isEmpty else { return }
        self.unmatchedTrackIDs.removeAll()
        saveEnrichmentCache()
        startBackgroundMetadataScan(for: unmatchedList, forceRecheck: true)
    }

    /// Automatically scans and enriches all tracks missing artwork or release metadata.
    public func enrichAllMissingMetadata() async {
        // Ensure preconditions are met before proceeding
        guard !tracks.isEmpty else { return }
        self.isEnrichingMetadata = true
        self.enrichProgress = 0.0
        self.enrichStatusText = "Scanning library for missing metadata..."

        // Candidates
        let candidates = tracks.filter { !isTrackExcludedFromTagEnrichment($0) && ($0.artworkKey == nil || $0.year == nil || $0.trackNumber == nil) }
        // Total
        let total = candidates.count
        self.enrichTotalCount = total
        self.enrichProcessedCount = 0

        defer {
            self.isEnrichingMetadata = false
            self.enrichProcessedCount = 0
            self.enrichTotalCount = 0
        }

        // Ensure preconditions are met before proceeding
        guard total > 0 else {
            self.enrichProgress = 1.0
            self.enrichStatusText = "All tracks already have complete metadata and artwork."
            return
        }

        // Enriched count
        var enrichedCount = 0
        for (idx, track) in candidates.enumerated() {
            self.enrichProcessedCount = idx + 1
            self.enrichProgress = Double(idx + 1) / Double(total)
            self.enrichStatusText = "Enriching (\(idx + 1)/\(total)): \(track.title)"

            // Exact match
            let exactMatch = await MusicMetadataService.shared.findExactMatch(for: track)
            if let bestMatch = exactMatch {
                // Art data
                var artData: Data? = nil
                // File path location
                if let artURL = bestMatch.artworkURL, track.artworkKey == nil {
                    artData = await MusicMetadataService.shared.downloadArtworkData(from: artURL)
                }

                // Success
                let success = await applyOnlineMetadata(
                    trackID: track.id,
                    onlineMetadata: bestMatch,
                    artworkData: artData
                )
                if success { enrichedCount += 1 }
            }

            try? await Task.sleep(nanoseconds: 60_000_000)
        }

        self.enrichProgress = 1.0
        self.enrichStatusText = "Enrichment complete. Updated \(enrichedCount) tracks."
    }

    // MARK: - Persistence Engine

    // File path location
    private var libraryFileURL: URL { storageDirectoryURL.appendingPathComponent("library.json") }
    // Cached pre-computed albums for instant cold boot
    private var albumsFileURL: URL { storageDirectoryURL.appendingPathComponent("albums.json") }
    // Cached pre-computed artists for instant cold boot
    private var artistsFileURL: URL { storageDirectoryURL.appendingPathComponent("artists.json") }
    // Recently played album IDs
    private var recentAlbumsFileURL: URL { storageDirectoryURL.appendingPathComponent("recent_albums.json") }
    // Recently played track IDs from Search Library
    private var recentSearchTracksFileURL: URL { storageDirectoryURL.appendingPathComponent("recent_search_tracks.json") }
    // File path location
    private var playlistsFileURL: URL { storageDirectoryURL.appendingPathComponent("playlists.json") }
    // File path location
    private var playCountsFileURL: URL { storageDirectoryURL.appendingPathComponent("playcounts.json") }
    // File path location
    private var playbackPositionsFileURL: URL { storageDirectoryURL.appendingPathComponent("playback_positions.json") }
    // File path location
    private var pinsFileURL: URL { storageDirectoryURL.appendingPathComponent("pins.json") }
    // File path location
    private var settingsFileURL: URL { storageDirectoryURL.appendingPathComponent("settings.json") }
    // File path location
    private var duplicatesFileURL: URL { storageDirectoryURL.appendingPathComponent("duplicates.json") }
    // File path location
    private var enrichmentFileURL: URL { storageDirectoryURL.appendingPathComponent("enrichment_diffs.json") }
    // File path location
    private var verifiedGoodFileURL: URL { storageDirectoryURL.appendingPathComponent("verified_good_diffs.json") }
    // File path location
    private var unmatchedFileURL: URL { storageDirectoryURL.appendingPathComponent("unmatched_tracks.json") }
    // File path location for persistent downloaded metadata cache
    private var downloadedMetadataCacheFileURL: URL { storageDirectoryURL.appendingPathComponent("downloaded_metadata_cache.json") }
    // File path location for multi-mode organization state (METADATA vs FOLDER)
    private var organizationModesFileURL: URL { storageDirectoryURL.appendingPathComponent("organization_modes.json") }
    private var librarySnapshotURL: URL { storageDirectoryURL.appendingPathComponent("library.snapshot") }

    public func computeSettingsHash() -> String {
        let joinedPart = settings.joinedArtists.sorted().joined(separator: "|")
        let colPart = settings.manualCollaborativeAlbumIDs.sorted().joined(separator: "|")
        let methodPart = settings.libraryScanMethod.rawValue
        let mergePart = settings.albumMergeGroups
            .map { "\($0.primaryID):\($0.memberIDs.sorted().joined(separator: ","))" }
            .sorted()
            .joined(separator: ";")
        // v7: split multi-artist server album-artist credits so collaborative albums appear in both artists' Albums.
        let input = "v7_\(joinedPart)_\(colPart)_\(methodPart)_\(mergePart)"
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.compactMap { String(format: "%02x", $0) }.joined()
    }

    // Fast-boot binary PropertyList cache URLs (up to 10x faster deserialization than JSON)
    private var libraryBinaryCacheURL: URL { storageDirectoryURL.appendingPathComponent("library.cache") }
    private var libraryPreviewCacheURL: URL { storageDirectoryURL.appendingPathComponent("library_preview.cache") }
    private var libraryChunksDirectoryURL: URL { storageDirectoryURL.appendingPathComponent("library_chunks", isDirectory: true) }
    private var libraryChunksManifestURL: URL { storageDirectoryURL.appendingPathComponent("library_chunks_manifest.json") }
    private var albumsBinaryCacheURL: URL { storageDirectoryURL.appendingPathComponent("albums.cache") }
    private var artistsBinaryCacheURL: URL { storageDirectoryURL.appendingPathComponent("artists.cache") }
    private var playlistsBinaryCacheURL: URL { storageDirectoryURL.appendingPathComponent("playlists.cache") }
    private var playCountsBinaryCacheURL: URL { storageDirectoryURL.appendingPathComponent("playcounts.cache") }
    private var playbackPositionsBinaryCacheURL: URL { storageDirectoryURL.appendingPathComponent("playback_positions.cache") }
    private var recentAlbumsCacheURL: URL { storageDirectoryURL.appendingPathComponent("recent_albums.cache") }
    private var pinnedItemsCacheURL: URL { storageDirectoryURL.appendingPathComponent("pinned_items.cache") }
    private var folderStatsCacheURL: URL { storageDirectoryURL.appendingPathComponent("folder_stats.cache") }
    private var folderStatsFileURL: URL { storageDirectoryURL.appendingPathComponent("folder_stats.json") }

    // Isolated Jellyfin per-server caches for instant offline restore
    public func jellyfinServerCacheURL(for serverID: UUID) -> URL {
        storageDirectoryURL.appendingPathComponent("jellyfin_server_\(serverID.uuidString).cache")
    }
    public func jellyfinServerJSONURL(for serverID: UUID) -> URL {
        storageDirectoryURL.appendingPathComponent("jellyfin_server_\(serverID.uuidString).json")
    }

    /// Fast in-process loader that reads precompiled binary property list cache (<10ms)
    /// and gracefully falls back to legacy JSON if binary cache does not exist yet.
    nonisolated public static func loadFast<T: Decodable>(
        from binaryURL: URL,
        fallbackJSONURL: URL,
        onDecodedFallback: (@Sendable (T) -> Void)? = nil
    ) -> T? {
        // 1. Ultra-fast binary PropertyList cache
        if let data = try? Data(contentsOf: binaryURL) {
            let decoder = PropertyListDecoder()
            if let decoded = try? decoder.decode(T.self, from: data) {
                return decoded
            }
        }
        // 2. Fallback to standard JSON
        if let data = try? Data(contentsOf: fallbackJSONURL) {
            let decoder = JSONDecoder()
            if let decoded = try? decoder.decode(T.self, from: data) {
                onDecodedFallback?(decoded)
                return decoded
            }
        }
        return nil
    }

    /// Fast dual-tier persistence: writes binary PropertyList cache for instant cold-boot loading,
    /// alongside standard JSON for durability and compatibility.
    nonisolated public static func saveFast<T: Encodable>(
        _ value: T,
        to binaryURL: URL,
        jsonURL: URL
    ) {
        let plistEncoder = PropertyListEncoder()
        plistEncoder.outputFormat = .binary
        if let binData = try? plistEncoder.encode(value) {
            try? binData.write(to: binaryURL, options: .atomic)
        }
        if let jsonData = try? JSONEncoder().encode(value) {
            try? jsonData.write(to: jsonURL, options: .atomic)
        }
    }

    /// Ultra-fast parallel loader that decodes chunked binary property lists across all CPU hardware cores in parallel (<35ms for 30k+ tracks).
    nonisolated public static func loadChunks(from directoryURL: URL, manifestURL: URL) -> [Track]? {
        guard let mData = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder().decode(LibraryChunksManifest.self, from: mData),
              manifest.chunkCount > 0 else {
            return nil
        }

        var chunkResults: [[Track]?] = Array(repeating: nil, count: manifest.chunkCount)

        DispatchQueue.concurrentPerform(iterations: manifest.chunkCount) { chunkIdx in
            let chunkFile = directoryURL.appendingPathComponent("chunk_\(chunkIdx).cache")
            let decoder = PropertyListDecoder()
            if let data = try? Data(contentsOf: chunkFile),
               let tracks = try? decoder.decode([Track].self, from: data) {
                chunkResults[chunkIdx] = tracks
            }
        }

        var allTracks: [Track] = []
        allTracks.reserveCapacity(manifest.totalTracks)
        for tracks in chunkResults {
            if let t = tracks {
                allTracks.append(contentsOf: t)
            }
        }
        return allTracks.isEmpty ? nil : allTracks
    }

    /// Parallel binary chunk persistence that splits tracks into bite-sized binary plists across CPU hardware cores (<40ms for 30k+ tracks).
    nonisolated public static func saveChunks(_ tracks: [Track], to directoryURL: URL, manifestURL: URL) {
        let chunkSize = 2500
        let total = tracks.count
        guard total > 0 else {
            try? FileManager.default.removeItem(at: manifestURL)
            try? FileManager.default.removeItem(at: directoryURL)
            return
        }
        if !FileManager.default.fileExists(atPath: directoryURL.path) {
            try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        }
        let chunkCount = (total + chunkSize - 1) / chunkSize

        DispatchQueue.concurrentPerform(iterations: chunkCount) { chunkIdx in
            let start = chunkIdx * chunkSize
            let end = min(start + chunkSize, total)
            let slice = Array(tracks[start..<end])
            let chunkFile = directoryURL.appendingPathComponent("chunk_\(chunkIdx).cache")
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            if let binData = try? encoder.encode(slice) {
                try? binData.write(to: chunkFile, options: .atomic)
            }
        }

        // Clean up any stale chunk files beyond chunkCount
        var staleIdx = chunkCount
        while true {
            let staleFile = directoryURL.appendingPathComponent("chunk_\(staleIdx).cache")
            if FileManager.default.fileExists(atPath: staleFile.path) {
                try? FileManager.default.removeItem(at: staleFile)
                staleIdx += 1
            } else {
                break
            }
        }

        let manifest = LibraryChunksManifest(totalTracks: total, chunkCount: chunkCount, chunkSize: chunkSize)
        if let mData = try? JSONEncoder().encode(manifest) {
            try? mData.write(to: manifestURL, options: .atomic)
        }
    }

    // Save downloaded metadata cache non-blockingly
    public func saveDownloadedMetadataCache() {
        let cacheToSave = self.downloadedMetadataCache
        let url = self.downloadedMetadataCacheFileURL
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(cacheToSave) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    // Load downloaded metadata cache
    public func loadDownloadedMetadataCache() {
        if let data = try? Data(contentsOf: downloadedMetadataCacheFileURL),
           let loaded = try? JSONDecoder().decode(PersistentDownloadedMetadataCache.self, from: data) {
            self.downloadedMetadataCache = loaded
            AppLogger.storage.info("Loaded \(loaded.recordsByFilePath.count) downloaded metadata records from cache.")
        }
    }

    /// Removes every persisted album merge and dismissed MERGE ALBUM? pill, then regroups the library.
    public func clearAllAlbumMerges() {
        let hadMerges = !settings.albumMergeGroups.isEmpty
        let hadDismissals = !settings.dismissedAlbumMergeKeys.isEmpty
        guard hadMerges || hadDismissals else { return }
        settings.albumMergeGroups = []
        settings.dismissedAlbumMergeKeys = []
        saveSettings()
        if hadMerges {
            rebuildAlbumStructureLocallyFromTracks()
            rebuildAlbumsAndArtists()
            saveLibrary()
        }
        AppLogger.storage.info("Cleared all album merges and dismissed merge suggestions.")
    }


    // MARK: - Server HIDE DUPLICATES (navigate-time track hide — does not merge albums)

    public func setHideServerAlbumDuplicates(_ enabled: Bool) {
        guard settings.hideServerAlbumDuplicates != enabled else { return }
        settings.hideServerAlbumDuplicates = enabled
        if !enabled {
            settings.hideServerDuplicateExemptAlbumIDs = []
            settings.hideServerDuplicateExemptTrackIDs = []
            clearAutomaticHiddenDuplicates(restoreTracks: true)
        }
        saveSettings()
    }

    nonisolated(unsafe) private static let serverDupNoiseRegexes: [NSRegularExpression] = {
        let patterns = [
            #"\s*[\(\[](?:explicit|clean)(?:\s+(?:version|edition))?[\)\]]"#,
            #"\s*[\(\[](?:(?:\d{4}\s+)?remaster(?:ed)?(?:\s+\d{4})?(?:\s+(?:version|edition))?)[\)\]]"#,
            #"\s*[\(\[](?:album\s+version|single\s+version|lp\s+version|original\s+version|bonus\s+track|digital\s+master|apple\s+digital\s+master|mastered|mono|stereo|deluxe(?:\s+(?:edition|version))?)[\)\]]"#,
            #"\s+-\s+(?:explicit|clean|(?:\d{4}\s+)?remaster(?:ed)?(?:\s+\d{4})?|album\s+version|single\s+version|bonus\s+track)\s*$"#
        ]
        return patterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }()

    nonisolated private static func stripNonMusicalTitleNoise(_ title: String) -> String {
        var current = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !current.isEmpty else { return "" }
        var changed = true
        while changed {
            changed = false
            for regex in serverDupNoiseRegexes {
                let range = NSRange(location: 0, length: current.utf16.count)
                let next = regex.stringByReplacingMatches(in: current, options: [], range: range, withTemplate: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if next != current && !next.isEmpty {
                    current = next
                    changed = true
                }
            }
        }
        return current
    }

    nonisolated private static func extractServerDuplicateTitle(_ rawTitle: String) -> (normalizedBase: String, featured: ArtistParser.TitleFeaturedCreditInfo) {
        let preStripped = stripNonMusicalTitleNoise(rawTitle)
        let creditInfo = ArtistParser.parseTitleFeaturedCredit(preStripped)
        let cleanBase = stripNonMusicalTitleNoise(creditInfo.baseTitle)
        let normalized = FuzzyMatcher.normalize(cleanBase)
        let fallback = ServerCredits.nameKey(cleanBase)
        return (normalized.isEmpty ? fallback : normalized, creditInfo)
    }

    nonisolated private static func serverArtistTokenSet(for track: Track) -> Set<String> {
        let raw = ArtistParser.allArtists(
            forTitle: track.title,
            artist: track.artist,
            albumArtist: track.albumArtist
        )
        let keys = raw
            .filter { !ArtistParser.isGenericArtistName($0) && !MetadataSanitizer.isUnknownArtist($0) }
            .map { ArtistParser.canonicalArtistKey($0) }
            .filter { !$0.isEmpty }
        return Set(keys)
    }

    /// Among currently visible/loaded online tracks, hide server duplicates (same base title + compatible artist).
    /// Local tracks are never modified by this option.
    /// Keeps the best quality/metadata copy. Set `normalizeEditionTitles` to `true` only when all `tracks` belong
    /// to a single album container (such as `AlbumDetailView` or after an album merge) so distinct editions on an
    /// artist page do not hide each other's tracks.
    public func hideVisibleServerDuplicateTracks(among tracks: [Track], normalizeEditionTitles: Bool = false) {
        guard settings.hideServerAlbumDuplicates else { return }
        let serverTracks = tracks.filter { $0.isJellyfinItem || $0.metadataSource == .server }
        guard serverTracks.count >= 2 else { return }

        // Deduplicate input tracks by ID to prevent duplicate collisions
        var uniqueServerTracks: [Track] = []
        var seenIDs = Set<UUID>()
        for track in serverTracks {
            if seenIDs.insert(track.id).inserted {
                uniqueServerTracks.append(track)
            }
        }
        guard uniqueServerTracks.count >= 2 else { return }

        // Group by base duplicate key
        var buckets: [String: [Track]] = [:]
        for track in uniqueServerTracks {
            buckets[Self.serverDuplicateTrackKey(track, normalizeEditionTitles: normalizeEditionTitles), default: []].append(track)
        }

        var losers: [Track] = []
        for (_, group) in buckets where group.count >= 2 {
            // Further partition into truly compatible clusters (checking artist, featured-credit, and duration compatibility)
            var clusters: [[Track]] = []
            for track in group {
                var added = false
                for i in 0..<clusters.count {
                    if let first = clusters[i].first,
                       Self.areServerTracksFeaturedCompatible(first, track, normalizeEditionTitles: normalizeEditionTitles) {
                        clusters[i].append(track)
                        added = true
                        break
                    }
                }
                if !added {
                    clusters.append([track])
                }
            }

            for cluster in clusters where cluster.count >= 2 {
                let ranked = cluster.sorted { Self.isBetterServerDuplicate(lhs: $0, rhs: $1) }
                losers.append(contentsOf: ranked.dropFirst())
            }
        }
        guard !losers.isEmpty else { return }

        // Skip tracks explicitly exempted via RETURN from an automatic HIDDEN row.
        let exemptTrackIDs = settings.hideServerDuplicateExemptTrackIDs
        let toHide = losers.filter { !exemptTrackIDs.contains($0.id) }
        guard !toHide.isEmpty else { return }
        hideAutomaticDuplicateTracks(toHide)
    }

    nonisolated private static func duplicateAlbumKey(for albumTitle: String, normalizeEditionTitles: Bool) -> String {
        guard normalizeEditionTitles else {
            return ServerCredits.nameKey(albumTitle)
        }
        let normalized = normalizeAlbumTitleForMerge(albumTitle)
        return ServerCredits.nameKey(normalized.isEmpty ? albumTitle : normalized)
    }

    nonisolated private static func serverDuplicateTrackKey(_ track: Track, normalizeEditionTitles: Bool) -> String {
        let baseTitle = extractServerDuplicateTitle(track.title).normalizedBase
        if normalizeEditionTitles {
            // Within a single album container, tracks may have differing albumArtist or edition-suffixed album tags.
            return baseTitle
        }
        let album = duplicateAlbumKey(for: track.album, normalizeEditionTitles: false)
        return "\(album)|\(baseTitle)"
    }

    nonisolated private static func areServerTracksFeaturedCompatible(_ t1: Track, _ t2: Track, normalizeEditionTitles: Bool) -> Bool {
        let info1 = extractServerDuplicateTitle(t1.title)
        let info2 = extractServerDuplicateTitle(t2.title)
        guard !info1.normalizedBase.isEmpty, info1.normalizedBase == info2.normalizedBase else { return false }

        if !normalizeEditionTitles {
            guard duplicateAlbumKey(for: t1.album, normalizeEditionTitles: false)
                    == duplicateAlbumKey(for: t2.album, normalizeEditionTitles: false) else { return false }
        }

        // Prevent hiding different songs on a compilation album that happen to share a title.
        let artists1 = serverArtistTokenSet(for: t1)
        let artists2 = serverArtistTokenSet(for: t2)
        if !artists1.isEmpty && !artists2.isEmpty && artists1.isDisjoint(with: artists2) {
            return false
        }

        // Guard against hiding genuinely different-length cuts (e.g. radio edit vs long extended/medley).
        if t1.duration > 0 && t2.duration > 0 && abs(t1.duration - t2.duration) > 15.0 {
            return false
        }

        let c1 = info1.featured
        let c2 = info2.featured

        // If both have featured credits in title, verify they don't credit conflicting artists.
        if c1.hasFeaturedCredit && c2.hasFeaturedCredit {
            let s1 = Set(c1.featuredArtists.map { ArtistParser.canonicalArtistKey($0) })
            let s2 = Set(c2.featuredArtists.map { ArtistParser.canonicalArtistKey($0) })
            return !s1.isDisjoint(with: s2) || s1 == s2
        }

        // If one has title credit and one does not
        if c1.hasFeaturedCredit != c2.hasFeaturedCredit {
            let plainTrack = c1.hasFeaturedCredit ? t2 : t1
            let featuredInfo = c1.hasFeaturedCredit ? c1 : c2

            // Check if plainTrack has these featured artists in metadata
            let plainArtists = serverArtistTokenSet(for: plainTrack)
            let guestKeys = Set(featuredInfo.featuredArtists.map { ArtistParser.canonicalArtistKey($0) })
            if !guestKeys.isDisjoint(with: plainArtists) {
                return true
            }

            // Inside a single album container, compatible lead artist + matching duration (<= 5 s) is the same recording
            // even across bonus discs or differing/missing track numbers.
            if normalizeEditionTitles && t1.duration > 0 && t2.duration > 0 && abs(t1.duration - t2.duration) <= 5.0 {
                return true
            }

            // Fallback across separate albums: matching track/disc number and duration within 3 seconds
            let d1 = t1.discNumber ?? 1
            let d2 = t2.discNumber ?? 1
            let n1 = t1.trackNumber ?? 0
            let n2 = t2.trackNumber ?? 0
            if d1 == d2 && n1 > 0 && n1 == n2 && abs(t1.duration - t2.duration) <= 3.0 {
                return true
            }
            return false
        }

        // Neither has featured credits in title: same song on same album
        return true
    }

    nonisolated private static func isBetterServerDuplicate(lhs: Track, rhs: Track) -> Bool {
        // 1. Measurable Audio Quality
        let losslessExts = ["FLAC", "ALAC", "WAV", "AIFF", "AIF", "APE", "WV"]
        let lhsExt = (lhs.fileInfo?.fileExtension ?? "").uppercased()
        let rhsExt = (rhs.fileInfo?.fileExtension ?? "").uppercased()
        let lhsLossless = losslessExts.contains(lhsExt)
        let rhsLossless = losslessExts.contains(rhsExt)
        if lhsLossless != rhsLossless { return lhsLossless }

        let lhsDepth = lhs.serverCredits?.bitDepth ?? 0
        let rhsDepth = rhs.serverCredits?.bitDepth ?? 0
        if lhsDepth > 0 && rhsDepth > 0 && lhsDepth != rhsDepth {
            return lhsDepth > rhsDepth
        }

        let lhsRate = lhs.fileInfo?.sampleRate ?? 0
        let rhsRate = rhs.fileInfo?.sampleRate ?? 0
        if lhsRate > 0 && rhsRate > 0 && lhsRate != rhsRate {
            return lhsRate > rhsRate
        }

        let lhsBitrate = lhs.fileInfo?.bitRate ?? 0
        let rhsBitrate = rhs.fileInfo?.bitRate ?? 0
        if lhsBitrate > 0 && rhsBitrate > 0 && lhsBitrate != rhsBitrate {
            return lhsBitrate > rhsBitrate
        }

        // 2. Artist credits in metadata over title-only featuring credits
        let lhsTitleCredit = ArtistParser.parseTitleFeaturedCredit(lhs.title).hasFeaturedCredit
        let rhsTitleCredit = ArtistParser.parseTitleFeaturedCredit(rhs.title).hasFeaturedCredit
        let lhsMetaCredits = (lhs.serverCredits?.artists.count ?? 0) > 1 || (ArtistParser.parseArtists(from: lhs.artist).count > 1)
        let rhsMetaCredits = (rhs.serverCredits?.artists.count ?? 0) > 1 || (ArtistParser.parseArtists(from: rhs.artist).count > 1)

        if lhsMetaCredits != rhsMetaCredits {
            return lhsMetaCredits
        }
        if lhsTitleCredit != rhsTitleCredit {
            return !lhsTitleCredit // clean title preferred when metadata has the credits
        }

        // 3. Richer valid metadata
        func validFieldCount(_ t: Track) -> Int {
            var c = 0
            if let n = t.trackNumber, n > 0 { c += 1 }
            if let d = t.discNumber, d > 0 { c += 1 }
            if let y = t.year, y > 0 { c += 1 }
            if let g = t.genre, !g.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { c += 1 }
            if let aa = t.albumArtist, !aa.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { c += 1 }
            if let art = t.artworkKey, !art.isEmpty { c += 1 }
            if let lyr = t.lyrics, !lyr.isEmpty { c += 1 }
            return c
        }
        let lhsFields = validFieldCount(lhs)
        let rhsFields = validFieldCount(rhs)
        if lhsFields != rhsFields {
            return lhsFields > rhsFields
        }

        // 4. Stable tie-breaker
        return lhs.id.uuidString < rhs.id.uuidString
    }

    /// Persists losers as automatic HIDDEN rows and removes them from the live library (one rebuild).
    private func hideAutomaticDuplicateTracks(_ tracks: [Track]) {
        ensureHiddenItemsLoaded()
        // Already auto-hidden?
        let already = Set(hiddenItems.filter { $0.kind == .autoDuplicate }.flatMap { $0.records.map(\.track.id) })
        let fresh = tracks.filter { !already.contains($0.id) }
        let allTargetIDs = Set(tracks.map(\.id))
        let hasLingering = self.tracks.contains { allTargetIDs.contains($0.id) }
        guard !fresh.isEmpty || hasLingering else { return }

        let now = Date()
        for track in fresh {
            let item = HiddenLibraryItem(
                id: "autoDupTrack:\(track.id.uuidString)",
                kind: .autoDuplicate,
                hiddenDate: now,
                title: track.title,
                subtitle: "\(track.artist) · \(track.album)",
                artworkKey: track.artworkKey,
                records: [HiddenTrackRecord(track: track, playlistSlots: [], blockedPath: nil)],
                serverItemID: hiddenServerItemID(for: track)
            )
            hiddenItems.removeAll { $0.id == item.id }
            hiddenItems.insert(item, at: 0)
            if let itemId = hiddenServerItemID(for: track) {
                settings.removedJellyfinItemIDs.insert(itemId)
            }
            JellyfinDownloadManager.shared.deleteDownload(trackId: track.id)
        }
        // Ensure lingering tracks that were already in hiddenItems also stay blocked on sync.
        for track in tracks where already.contains(track.id) {
            if let itemId = hiddenServerItemID(for: track) {
                settings.removedJellyfinItemIDs.insert(itemId)
            }
        }
        self.tracks.removeAll { allTargetIDs.contains($0.id) }
        for i in 0..<playlists.count {
            playlists[i].trackIDs.removeAll { allTargetIDs.contains($0) }
        }
        if !fresh.isEmpty {
            hiddenItemsDidChange()
        }
        saveSettings()
        savePlaylists()
        rebuildAlbumsAndArtists()
        saveLibrary()
    }

    private func clearAutomaticHiddenDuplicates(restoreTracks: Bool) {
        ensureHiddenItemsLoaded()
        let autos = hiddenItems.filter { $0.kind == .autoDuplicate }
        guard !autos.isEmpty else { return }
        if restoreTracks {
            for item in autos {
                for record in item.records {
                    if let itemId = hiddenServerItemID(for: record.track) {
                        settings.removedJellyfinItemIDs.remove(itemId)
                    }
                }
                restoreHiddenRecords(item.records)
            }
            saveSettings()
        }
        hiddenItems.removeAll { $0.kind == .autoDuplicate }
        hiddenItemsDidChange()
        if restoreTracks {
            rebuildAlbumsAndArtists()
            saveLibrary()
        }
    }

    // Manually clear downloaded metadata cache
    public func clearDownloadedMetadataCache() {
        self.downloadedMetadataCache = PersistentDownloadedMetadataCache()
        self.enrichmentDiffs = []
        self.verifiedGoodDiffs = []
        self.unmatchedTrackIDs = []

        try? fileManager.removeItem(at: downloadedMetadataCacheFileURL)
        saveEnrichmentCache()
        AppLogger.storage.info("Manually cleared downloaded metadata cache.")
    }

    // Manually clear artwork cache
    public func clearArtworkCache() {
        Task.detached(priority: .utility) {
            await ArtworkCacheService.shared.clearCache()
        }
        AppLogger.storage.info("Manually cleared artwork cache.")
    }

    /// Completely resets the entire app library: stops playback, unlinks all local folders and servers,
    /// clears all tracks, albums, artists, playlists, pins, play counts, playback positions, search history,
    /// duplicates, enrichment caches, downloads, artwork cache, server credentials, and deletes all persisted files.
    public func clearEverything() {
        // 1. Stop playback and clear audio queue
        AudioPlayerService.shared?.stopAndClear()

        // 2. Disconnect and sign out of all server sources
        let serversToDrop = self.settings.serverSources
        for server in serversToDrop {
            Task { await ServerSyncCoordinator.shared.cancel(sourceID: server.id) }
            Task { await ServerTranscodeCache.shared.removeAll(for: server.id) }
            Task { await SessionStreamCache.shared.removeAll(for: server.id) }
            Task {
                await ServerProviderRegistry.provider(for: server)?.signOut()
                _ = ServerCredentialStore.deleteCredentials(for: server)
                ServerSessionCache.shared.removeSession(for: server.id)
            }
        }
        ServerArtworkRegistry.shared.removeAll()

        // 3. Stop accessing and clear local folder security bookmarks
        SecurityScopedBookmark.shared.clearSavedBookmark()
        for f in self.settings.linkedFolders {
            SecurityScopedBookmark.shared.stopAccessing(folderID: f.id)
        }

        // 4. Delete downloads and artwork cache
        JellyfinDownloadManager.shared.deleteAllDownloads()
        Task.detached(priority: .utility) {
            await ArtworkCacheService.shared.clearCache()
        }

        // 5. Reset all in-memory store state
        self.tracks = []
        self.tracksByID = [:]
        self.albums = []
        self.albumsByID = [:]
        self.artists = []
        self.artistLookupIndex = [:]
        self.playlists = []
        self.pinnedItemsCache = []
        self.pinnedItemIDs = []
        self.pinnedAlbumIDs = []
        self.recentAlbumIDs = []
        self.recentAlbumsCache = []
        self.recentSearchPlayedTrackIDs = []
        self.playCounts = [:]
        self.playbackPositions = [:]
        self.duplicateGroups = []
        self.enrichmentDiffs = []
        self.verifiedGoodDiffs = []
        self.unmatchedTrackIDs = []
        self.downloadedMetadataCache = PersistentDownloadedMetadataCache()
        self.cachedFolderStats = [:]
        self.jellyfinServerErrors = [:]
        self.jellyfinLastSyncDates = [:]
        self.scanStatusText = ""
        self.scanProgress = 0.0
        self.isScanning = false
        self.currentlyScanningFolderID = nil
        self.searchIndexVersion &+= 1

        // 6. Reset settings sources, tracks, and scan dates
        self.settings.linkedFolders = []
        self.settings.linkedFolderName = nil
        self.settings.disabledFolderIDs = []
        self.settings.lastScanDate = nil
        self.settings.totalScannedFiles = 0
        self.settings.serverSources = []
        self.settings.removedJellyfinItemIDs = []
        self.settings.removedTrackPaths = []
        self.settings.manualCollaborativeAlbumIDs = []
        clearHiddenItems()
        self.settings.originalAlbumArtistsByTrackID = [:]
        saveSettings()

        // 7. Clear LibraryRepository actor state and delete library files
        let sDir = self.storageDirectoryURL
        Task {
            await LibraryRepository.shared.clearAll(storageDir: sDir)
        }

        // 8. Delete all persisted cache/json files in storageDirectoryURL (except clean settings.json)
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            if let files = try? fm.contentsOfDirectory(at: sDir, includingPropertiesForKeys: nil) {
                for file in files {
                    if file.lastPathComponent != "settings.json" {
                        try? fm.removeItem(at: file)
                    }
                }
            }
        }

        // 9. Rebuild empty search index
        buildSearchIndex(immediate: true)
        searchModel.search(query: "")

        AppLogger.storage.info("Completely cleared all sources, tracks, albums, artworks, and app data.")
    }

    // Record an album played for LATEST PLAYS
    public func recordAlbumPlayed(albumID: String) {
        guard !albumID.isEmpty else { return }
        var updated = recentAlbumIDs.filter { $0 != albumID }
        updated.insert(albumID, at: 0)
        if updated.count > 25 {
            updated = Array(updated.prefix(25))
        }
        self.recentAlbumIDs = updated

        if let album = album(forID: albumID) ?? albumsByID[albumID] ?? albums.first(where: { $0.id == albumID }) {
            var updatedAlbums = recentAlbumsCache.filter { $0.id != albumID }
            updatedAlbums.insert(album, at: 0)
            if updatedAlbums.count > 25 {
                updatedAlbums = Array(updatedAlbums.prefix(25))
            }
            self.recentAlbumsCache = updatedAlbums
        }
        saveRecentAlbums()
    }

    // Record track played and update its album in LATEST PLAYS
    public func recordTrackPlayed(_ track: Track) {
        if let album = findAlbum(for: track) {
            recordAlbumPlayed(albumID: album.id)
        } else {
            let cleanArtist = (track.albumArtist ?? track.artist).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let cleanTitle = track.album.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let y = track.year, y > 0 {
                recordAlbumPlayed(albumID: "\(cleanArtist)_\(cleanTitle)_\(y)")
            } else {
                recordAlbumPlayed(albumID: "\(cleanArtist)_\(cleanTitle)")
            }
        }
    }

    // Save recent albums asynchronously
    public func saveRecentAlbums() {
        let ids = self.recentAlbumIDs
        let albums = self.recentAlbumsCache
        let url = self.recentAlbumsFileURL
        let cacheUrl = self.recentAlbumsCacheURL
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(ids) {
                try? data.write(to: url, options: .atomic)
            }
            if let jsonData = try? JSONEncoder().encode(albums) {
                try? jsonData.write(to: cacheUrl, options: .atomic)
            }
        }
    }

    /// Records a track played from the Search Library page and persists to disk.
    public func recordSearchPlayedTrack(_ track: Track) {
        recentSearchPlayedTrackIDs.removeAll { $0 == track.id }
        recentSearchPlayedTrackIDs.insert(track.id, at: 0)
        if recentSearchPlayedTrackIDs.count > 50 {
            recentSearchPlayedTrackIDs = Array(recentSearchPlayedTrackIDs.prefix(50))
        }
        saveRecentSearchPlayedTracks()
    }

    /// Clears recently played tracks history from Search Library.
    public func clearRecentSearchPlayedTracks() {
        recentSearchPlayedTrackIDs.removeAll()
        saveRecentSearchPlayedTracks()
    }

    /// Persists recently played tracks from Search Library asynchronously.
    public func saveRecentSearchPlayedTracks() {
        let ids = self.recentSearchPlayedTrackIDs
        let url = self.recentSearchTracksFileURL
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(ids) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    /// Stores or rewrites a downloaded online track metadata record across multiple lookup indices.
    public func cacheDownloadedMetadata(
        track: Track,
        onlineMetadata: OnlineTrackMetadata,
        artworkKey: String? = nil,
        wasApplied: Bool = false,
        autoSave: Bool = true
    ) {
        let sig = computeTrackSignature(artist: track.artist, title: track.title, duration: track.duration)
        let fileSig = computeFileSignature(fileName: track.url.lastPathComponent, size: track.fileInfo?.fileSizeBytes ?? 0)
        let path = track.url.standardizedFileURL.path

        // If old record exists for this file path with a different signature, clean up old signature mapping
        if let existing = downloadedMetadataCache.recordsByFilePath[path],
           !existing.localTrackSignature.isEmpty,
           existing.localTrackSignature != sig {
            downloadedMetadataCache.recordsBySignature.removeValue(forKey: existing.localTrackSignature)
        }

        let record = CachedTrackMetadataRecord(
            onlineMetadata: onlineMetadata,
            localTrackSignature: sig,
            filePath: path,
            fileName: track.url.lastPathComponent,
            fileSizeBytes: track.fileInfo?.fileSizeBytes ?? 0,
            cachedArtworkKey: artworkKey ?? track.artworkKey,
            downloadedAt: Date(),
            wasApplied: wasApplied,
            appliedTitle: wasApplied ? track.title : nil,
            appliedArtist: wasApplied ? track.artist : nil,
            appliedAlbum: wasApplied ? track.album : nil,
            appliedAlbumArtist: wasApplied ? track.albumArtist : nil,
            appliedGenre: wasApplied ? track.genre : nil,
            appliedYear: wasApplied ? track.year : nil,
            appliedTrackNumber: wasApplied ? track.trackNumber : nil,
            appliedOriginalTrackNumber: wasApplied ? track.originalTrackNumber : nil,
            appliedDeluxeTrackNumber: wasApplied ? track.deluxeTrackNumber : nil,
            appliedTotalTracks: wasApplied ? track.totalTracks : nil,
            appliedDiscNumber: wasApplied ? track.discNumber : nil
        )

        downloadedMetadataCache.recordsByFilePath[path] = record
        if !sig.isEmpty {
            downloadedMetadataCache.recordsBySignature[sig] = record
        }
        if !fileSig.isEmpty {
            downloadedMetadataCache.recordsByFileSignature[fileSig] = record
        }

        if autoSave {
            saveDownloadedMetadataCache()
        }
    }

    /// Indexes and caches baseline metadata for scanned tracks so unlinking/relinking or rescanning is instantaneous.
    public func cacheScannedTracks(_ tracks: [Track]) {
        var didModify = false
        for track in tracks {
            let path = track.url.standardizedFileURL.path
            let sig = computeTrackSignature(artist: track.artist, title: track.title, duration: track.duration)
            let fileSig = computeFileSignature(fileName: track.url.lastPathComponent, size: track.fileInfo?.fileSizeBytes ?? 0)

            if let existing = downloadedMetadataCache.recordsByFilePath[path] {
                // If the track was updated locally, has new artwork, or gained a valid artist or album over stale unknown, update cache record
                let existingArtist = existing.appliedArtist ?? ""
                let gainedValidArtist = !track.artist.isEmpty && !MetadataSanitizer.isUnknownArtist(track.artist) && MetadataSanitizer.isUnknownArtist(existingArtist)
                let existingAlbum = existing.appliedAlbum ?? ""
                let gainedValidAlbum = !track.album.isEmpty && !MetadataSanitizer.isUnknownAlbum(track.album) && MetadataSanitizer.isUnknownAlbum(existingAlbum)
                if existing.cachedArtworkKey != track.artworkKey || existing.filePath != path || gainedValidArtist || gainedValidAlbum {
                    let updated = CachedTrackMetadataRecord(
                        onlineMetadata: existing.onlineMetadata,
                        localTrackSignature: sig,
                        filePath: path,
                        fileName: track.url.lastPathComponent,
                        fileSizeBytes: track.fileInfo?.fileSizeBytes ?? 0,
                        cachedArtworkKey: track.artworkKey ?? existing.cachedArtworkKey,
                        downloadedAt: existing.downloadedAt,
                        wasApplied: existing.wasApplied,
                        appliedTitle: existing.appliedTitle,
                        appliedArtist: gainedValidArtist ? track.artist : existing.appliedArtist,
                        appliedAlbum: gainedValidAlbum ? track.album : existing.appliedAlbum,
                        appliedAlbumArtist: existing.appliedAlbumArtist,
                        appliedGenre: existing.appliedGenre,
                        appliedYear: existing.appliedYear,
                        appliedTrackNumber: existing.appliedTrackNumber,
                        appliedOriginalTrackNumber: existing.appliedOriginalTrackNumber,
                        appliedDeluxeTrackNumber: existing.appliedDeluxeTrackNumber,
                        appliedTotalTracks: existing.appliedTotalTracks,
                        appliedDiscNumber: existing.appliedDiscNumber
                    )
                    downloadedMetadataCache.recordsByFilePath[path] = updated
                    if !sig.isEmpty { downloadedMetadataCache.recordsBySignature[sig] = updated }
                    if !fileSig.isEmpty { downloadedMetadataCache.recordsByFileSignature[fileSig] = updated }
                    didModify = true
                }
            } else if track.artworkKey != nil || (track.year != nil && track.trackNumber != nil) {
                // Store baseline record for newly scanned track with local metadata
                let baselineOnline = OnlineTrackMetadata(
                    id: "local_\(track.id.uuidString)",
                    title: track.title,
                    artist: track.artist,
                    album: track.album,
                    albumArtist: track.albumArtist,
                    releaseYear: track.year,
                    genre: track.genre,
                    trackNumber: track.trackNumber,
                    totalTracks: track.totalTracks,
                    discNumber: track.discNumber,
                    duration: track.duration,
                    artworkURL: nil
                )
                let record = CachedTrackMetadataRecord(
                    onlineMetadata: baselineOnline,
                    localTrackSignature: sig,
                    filePath: path,
                    fileName: track.url.lastPathComponent,
                    fileSizeBytes: track.fileInfo?.fileSizeBytes ?? 0,
                    cachedArtworkKey: track.artworkKey,
                    downloadedAt: Date(),
                    wasApplied: false,
                    appliedTitle: track.title,
                    appliedArtist: track.artist,
                    appliedAlbum: track.album,
                    appliedAlbumArtist: track.albumArtist,
                    appliedGenre: track.genre,
                    appliedYear: track.year,
                    appliedTrackNumber: track.trackNumber,
                    appliedOriginalTrackNumber: track.originalTrackNumber,
                    appliedDeluxeTrackNumber: track.deluxeTrackNumber,
                    appliedTotalTracks: track.totalTracks,
                    appliedDiscNumber: track.discNumber
                )
                downloadedMetadataCache.recordsByFilePath[path] = record
                if !sig.isEmpty { downloadedMetadataCache.recordsBySignature[sig] = record }
                if !fileSig.isEmpty { downloadedMetadataCache.recordsByFileSignature[fileSig] = record }
                didModify = true
            }
        }
        if didModify {
            saveDownloadedMetadataCache()
        }
    }

    /// Queries the persistent cache using multi-index fallback: path -> file signature -> acoustic signature.
    nonisolated public static func lookupCachedMetadata(
        for track: Track,
        in cache: PersistentDownloadedMetadataCache
    ) -> CachedTrackMetadataRecord? {
        let path = track.url.standardizedFileURL.path
        if let record = cache.recordsByFilePath[path] {
            return record
        }
        let fileSig = computeFileSignature(fileName: track.url.lastPathComponent, size: track.fileInfo?.fileSizeBytes ?? 0)
        if !fileSig.isEmpty, let record = cache.recordsByFileSignature[fileSig] {
            return record
        }
        let sig = computeTrackSignature(artist: track.artist, title: track.title, duration: track.duration)
        if !sig.isEmpty, let record = cache.recordsBySignature[sig] {
            return record
        }
        return nil
    }

    /// Queries the persistent cache using multi-index fallback: path -> file signature -> acoustic signature.
    public func lookupCachedMetadata(for track: Track) -> CachedTrackMetadataRecord? {
        Self.lookupCachedMetadata(for: track, in: downloadedMetadataCache)
    }

    nonisolated public static func computeTrackSignature(artist: String, title: String, duration: TimeInterval) -> String {
        let normArtist = FuzzyMatcher.normalize(artist)
        let normTitle = FuzzyMatcher.normalize(title)
        guard !normArtist.isEmpty || !normTitle.isEmpty else { return "" }
        let durInt = Int(duration.rounded())
        return "\(normArtist)__\(normTitle)__\(durInt)"
    }

    public func computeTrackSignature(artist: String, title: String, duration: TimeInterval) -> String {
        Self.computeTrackSignature(artist: artist, title: title, duration: duration)
    }

    nonisolated public static func computeFileSignature(fileName: String, size: Int64) -> String {
        let normName = fileName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normName.isEmpty else { return "" }
        return "\(normName)__\(size)"
    }

    public func computeFileSignature(fileName: String, size: Int64) -> String {
        Self.computeFileSignature(fileName: fileName, size: size)
    }

    /// Intelligently matches all local tracks with cached downloaded metadata, re-attaching artwork and diffs.
    @discardableResult
    public func reattachCachedMetadataToTracks() -> Int {
        var reattachedCount = 0
        var updatedTracks = self.tracks
        var newDiffs: [MetadataDiff] = []
        var newVerified: [MetadataDiff] = []

        for (idx, track) in tracks.enumerated() {
            if let record = lookupCachedMetadata(for: track) {
                reattachedCount += 1
                var currentTrack = track

                if record.wasApplied {
                    // Restore fully applied metadata and artwork, preserving valid track values if record has unknown/empty
                    let appliedArtist: String = {
                        if let art = record.appliedArtist, !art.isEmpty, !MetadataSanitizer.isUnknownArtist(art) {
                            return art
                        }
                        return track.artist
                    }()
                    let appliedAlbum: String = {
                        if let alb = record.appliedAlbum, !alb.isEmpty, !MetadataSanitizer.isUnknownAlbum(alb) {
                            return alb
                        }
                        return track.album
                    }()
                    let appliedTitle: String = {
                        if let tit = record.appliedTitle, !tit.isEmpty, !MetadataSanitizer.isUnknownTitle(tit) {
                            return tit
                        }
                        return track.title
                    }()

                    currentTrack = Track(
                        id: track.id,
                        title: appliedTitle,
                        artist: appliedArtist,
                        album: appliedAlbum,
                        albumArtist: record.appliedAlbumArtist ?? track.albumArtist,
                        composer: track.composer,
                        performer: track.performer,
                        genre: record.appliedGenre ?? track.genre,
                        year: record.appliedYear ?? track.year,
                        trackNumber: record.appliedTrackNumber ?? track.trackNumber,
                        originalTrackNumber: record.appliedOriginalTrackNumber ?? track.originalTrackNumber,
                        deluxeTrackNumber: record.appliedDeluxeTrackNumber ?? track.deluxeTrackNumber,
                        totalTracks: record.appliedTotalTracks ?? track.totalTracks,
                        discNumber: record.appliedDiscNumber ?? track.discNumber,
                        discTotal: track.discTotal,
                        duration: track.duration,
                        url: track.url,
                        artworkKey: record.cachedArtworkKey ?? track.artworkKey,
                        dateAdded: track.dateAdded,
                        fileInfo: track.fileInfo,
                        lyrics: track.lyrics,
                        isAlternate: track.isAlternate,
                        folderID: track.folderID,
                        relativePath: track.relativePath,
                        metadataSource: track.metadataSource,
                        tagSnapshot: track.tagSnapshot,
                        jellyfinItemId: track.jellyfinItemId,
                        jellyfinAlbumId: track.jellyfinAlbumId,
                        serverCoverArtId: track.serverCoverArtId,
                        serverCredits: track.serverCredits
                    )
                } else if track.artworkKey == nil, let artKey = record.cachedArtworkKey {
                    currentTrack = track.withArtworkKey(artKey)
                }

                updatedTracks[idx] = currentTrack

                // Reconstruct MetadataDiff
                let diff = MetadataDiff(
                    localTrack: currentTrack,
                    onlineMetadata: record.onlineMetadata,
                    preserveLocalTitleAndArtist: true
                )

                if record.wasApplied || diff.fieldsEnrichedCount == 0 {
                    newVerified.append(diff)
                } else {
                    newDiffs.append(diff)
                }
            }
        }

        self.tracks = updatedTracks

        // Merge reattached diffs with existing without duplicating
        var existingDiffMap = Dictionary(enrichmentDiffs.map { ($0.localTrack.id, $0) }, uniquingKeysWith: { first, _ in first })
        for d in newDiffs {
            existingDiffMap[d.localTrack.id] = d
        }
        self.enrichmentDiffs = Array(existingDiffMap.values)

        var existingGoodMap = Dictionary(
            verifiedGoodDiffs.filter { ($0.localTrack.year ?? 0) >= 1900 }.map { ($0.localTrack.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for g in newVerified {
            if (g.localTrack.year ?? 0) >= 1900 {
                existingGoodMap[g.localTrack.id] = g
            }
        }
        self.verifiedGoodDiffs = Array(existingGoodMap.values)

        saveEnrichmentCache()
        AppLogger.storage.info("Reattached cached metadata to \(reattachedCount) tracks.")
        return reattachedCount
    }

    // MARK: - Non-Blocking Background Persistence

    private static func writeData(_ data: Data, to url: URL, label: String) {
        Task.detached(priority: .utility) {
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                AppLogger.storage.error("Failed to save \(label): \(error.localizedDescription)")
            }
        }
    }

    // Save enrichment cache asynchronously
    public func saveEnrichmentCache() {
        let diffs = self.enrichmentDiffs
        let good = self.verifiedGoodDiffs
        let unmatched = Array(self.unmatchedTrackIDs)
        let diffURL = self.enrichmentFileURL
        let goodURL = self.verifiedGoodFileURL
        let unmatchedURL = self.unmatchedFileURL

        Task.detached(priority: .utility) {
            if let diffData = try? JSONEncoder().encode(diffs) {
                try? diffData.write(to: diffURL, options: .atomic)
            }
            if let goodData = try? JSONEncoder().encode(good) {
                try? goodData.write(to: goodURL, options: .atomic)
            }
            if let unmatchedData = try? JSONEncoder().encode(unmatched) {
                try? unmatchedData.write(to: unmatchedURL, options: .atomic)
            }
        }
    }

    // Save duplicates asynchronously
    public func saveDuplicates() {
        let groups = self.duplicateGroups
        let url = self.duplicatesFileURL
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(groups) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    /// Writes the in-memory Library sort controls into AppSettings (Home + Library share them across launches).
    private func persistLibrarySortSettings() {
        guard !isApplyingLoadedSettings else { return }
        var next = settings
        next.trackSortOption = trackSortOption
        next.isTrackSortReversed = isTrackSortReversed
        next.artistSortOption = artistSortOption
        next.isArtistSortReversed = isArtistSortReversed
        next.albumSortOption = albumSortOption
        next.isAlbumSortReversed = isAlbumSortReversed
        next.playlistSortOption = playlistSortOption
        next.isPlaylistSortReversed = isPlaylistSortReversed
        guard next.trackSortOption != settings.trackSortOption
            || next.isTrackSortReversed != settings.isTrackSortReversed
            || next.artistSortOption != settings.artistSortOption
            || next.isArtistSortReversed != settings.isArtistSortReversed
            || next.albumSortOption != settings.albumSortOption
            || next.isAlbumSortReversed != settings.isAlbumSortReversed
            || next.playlistSortOption != settings.playlistSortOption
            || next.isPlaylistSortReversed != settings.isPlaylistSortReversed else { return }
        settings = next
        saveSettings()
    }

    // Save settings asynchronously
    public func saveSettings() {
        HapticManager.shared.isEnabled = self.settings.isHapticsEnabled
        applyOfflineMode()
        UserDefaults.standard.set(self.settings.isArtworkRounded, forKey: "isArtworkRounded")
        let currentSettings = self.settings
        let url = self.settingsFileURL
        // Generation-ordered write so a slower earlier save can never overwrite a newer one.
        let gen = bumpGeneration(for: url)
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(currentSettings) {
                await PersistenceWriter.shared.write(data: data, to: url, generation: gen)
            }
        }
    }

    // Save library tracks, albums, and artists asynchronously with generation tracking & debouncing (~1s)
    public func saveLibrary() {
        guard !isInitialLoading else { return }

        LibraryRepository.shared.scheduleSave(storageDir: storageDirectoryURL, settingsHash: computeSettingsHash())

        saveLibraryDebounceTask?.cancel()

        let currentFolderStats = self.cachedFolderStats
        let folderStatsUrl = self.folderStatsFileURL

        if !currentFolderStats.isEmpty {
            saveLibraryDebounceTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }

                Task.detached(priority: .utility) {
                    let stringKeyed = Dictionary(currentFolderStats.map { ($0.key.uuidString, $0.value) }, uniquingKeysWith: { first, _ in first })
                    if let statsJson = try? JSONEncoder().encode(stringKeyed) {
                        try? statsJson.write(to: folderStatsUrl, options: .atomic)
                    }
                }
            }
        }
    }

    /// Flushes library snapshot immediately to disk without debouncing (e.g. on backgrounding).
    public func flushSnapshotImmediate() {
        saveLibraryDebounceTask?.cancel()
        saveLibraryDebounceTask = nil
        guard !isInitialLoading else { return }

        let sDir = self.storageDirectoryURL
        let sHash = self.computeSettingsHash()
        Task.detached(priority: .userInitiated) {
            await LibraryRepository.shared.flushImmediate(storageDir: sDir, settingsHash: sHash)
        }

        let currentFolderStats = self.cachedFolderStats
        let folderStatsUrl = self.folderStatsFileURL

        if !currentFolderStats.isEmpty {
            Task.detached(priority: .userInitiated) {
                let stringKeyed = Dictionary(currentFolderStats.map { ($0.key.uuidString, $0.value) }, uniquingKeysWith: { first, _ in first })
                if let statsJson = try? JSONEncoder().encode(stringKeyed) {
                    try? statsJson.write(to: folderStatsUrl, options: .atomic)
                }
            }
        }
    }

    nonisolated internal static func writeSnapshot(_ snapshot: LibrarySnapshot, to url: URL) {
        // Obsolete: Replaced by LibraryRepository writing flat library.v2.json
    }

    nonisolated internal static func deleteLegacyStorageFiles(storageDir: URL) {
        let fm = FileManager.default
        let chunksDir = storageDir.appendingPathComponent("library_chunks", isDirectory: true)
        let chunksManifest = storageDir.appendingPathComponent("library_chunks_manifest.json")
        let libBin = storageDir.appendingPathComponent("library.cache")
        let oldBinPlist = storageDir.appendingPathComponent("library.binaryplist")
        let sqliteURL = storageDir.appendingPathComponent("library.sqlite")
        let walURL = storageDir.appendingPathComponent("library.sqlite-wal")
        let shmURL = storageDir.appendingPathComponent("library.sqlite-shm")

        try? fm.removeItem(at: chunksDir)
        try? fm.removeItem(at: chunksManifest)
        try? fm.removeItem(at: libBin)
        try? fm.removeItem(at: oldBinPlist)
        try? fm.removeItem(at: sqliteURL)
        try? fm.removeItem(at: walURL)
        try? fm.removeItem(at: shmURL)
    }

    /// Writes new tag metadata to the underlying audio file on disk (if local in METADATA mode),
    /// stores mode overrides, updates memory and cache records, and persists changes.
    public func updateTrackMetadata(
        for trackID: UUID,
        title: String,
        artist: String,
        album: String,
        albumArtist: String?,
        composer: String?,
        performer: String?,
        genre: String?,
        year: Int?,
        trackNumber: Int?,
        totalTracks: Int?,
        discNumber: Int?,
        discTotal: Int?
    ) async -> Bool {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { return false }
        let existingTrack = tracks[index]

        // 1. Record override for current organization mode
        let currentMode = settings.libraryScanMethod
        var modeState = organizationModesContainer.state(for: currentMode)
        let override = TrackMetadataOverride(
            title: title,
            artist: artist,
            album: album,
            albumArtist: albumArtist,
            composer: composer,
            genre: genre,
            year: year,
            trackNumber: trackNumber,
            discNumber: discNumber
        )
        modeState.overrides[trackID] = override
        organizationModesContainer.update(state: modeState, for: currentMode)
        saveOrganizationModes()

        // 2. Write to disk only if file is local and we are in METADATA mode
        if existingTrack.canReadLocalBytes && existingTrack.url.isFileURL && !existingTrack.isJellyfinItem && settings.libraryScanMethod == .id3Tags {
            _ = await AudioFileMetadataWriter.shared.writeMetadata(
                to: existingTrack.url,
                title: title,
                artist: artist,
                album: album,
                albumArtist: albumArtist,
                composer: composer,
                performer: performer,
                year: year,
                genre: genre,
                trackNumber: trackNumber,
                totalTracks: totalTracks,
                discNumber: discNumber,
                discTotal: discTotal
            )
        }

        let updatedTrack = existingTrack.withUpdatedTags(
            title: title,
            artist: artist,
            album: album,
            albumArtist: albumArtist,
            composer: composer,
            performer: performer,
            genre: genre,
            year: year,
            trackNumber: trackNumber,
            totalTracks: totalTracks,
            discNumber: discNumber,
            discTotal: discTotal
        )

        self.patchTrackInPlace(updatedTrack)
        saveLibrary()

        // Update persistent downloaded metadata cache if present
        let path = updatedTrack.url.standardizedFileURL.path
        if var record = downloadedMetadataCache.recordsByFilePath[path] {
            let synth = OnlineTrackMetadata(
                title: title,
                artist: artist,
                album: album,
                albumArtist: albumArtist,
                releaseYear: year,
                genre: genre,
                trackNumber: trackNumber,
                totalTracks: totalTracks,
                discNumber: discNumber,
                sourceAPI: record.onlineMetadata.sourceAPI
            )
            record.onlineMetadata = synth
            downloadedMetadataCache.recordsByFilePath[path] = record
            saveDownloadedMetadataCache()
        }

        return true
    }

    /// Returns true if manual metadata edits exist for a specific track in the active organization mode.
    public func hasOverride(for trackID: UUID) -> Bool {
        organizationModesContainer.state(for: settings.libraryScanMethod).overrides[trackID] != nil
    }

    /// Returns true if any tracks in the given album have manual metadata edits in the active organization mode.
    public func hasOverrides(forAlbum album: Album) -> Bool {
        let overrides = organizationModesContainer.state(for: settings.libraryScanMethod).overrides
        return album.trackIDs.contains { overrides[$0] != nil }
    }

    /// Resets manual metadata edits for a specific track, restoring its original organized metadata.
    public func resetEdits(for trackID: UUID) {
        let currentMode = settings.libraryScanMethod
        var modeState = organizationModesContainer.state(for: currentMode)
        modeState.overrides.removeValue(forKey: trackID)
        organizationModesContainer.update(state: modeState, for: currentMode)
        saveOrganizationModes()

        if let idx = tracks.firstIndex(where: { $0.id == trackID }) {
            let organized = LibraryOrganizer.organize(track: tracks[idx], mode: currentMode, override: nil)
            patchTrackInPlace(organized)
            saveLibrary()
        }
    }

    /// Resets manual metadata edits for all tracks in an album, restoring their original organized metadata.
    public func resetEdits(forAlbum album: Album) {
        let currentMode = settings.libraryScanMethod
        var modeState = organizationModesContainer.state(for: currentMode)
        var changed = false

        for trackID in album.trackIDs {
            if modeState.overrides.removeValue(forKey: trackID) != nil {
                changed = true
                if let idx = tracks.firstIndex(where: { $0.id == trackID }) {
                    tracks[idx] = LibraryOrganizer.organize(track: tracks[idx], mode: currentMode, override: nil)
                }
            }
        }

        if changed {
            organizationModesContainer.update(state: modeState, for: currentMode)
            saveOrganizationModes()
            rebuildAlbumsAndArtists()
            saveLibrary()
        }
    }

    /// Switches library organization mode (METADATA vs FOLDER) without disk rescan.
    public func setLibraryOrganization(_ method: LibraryScanMethod) {
        Task { await applyLocalOrganization(method: method, layout: settings.folderHierarchyLayout) }
    }

    /// Changes the FOLDER-mode hierarchy layout (no disk rescan).
    public func setFolderHierarchyLayout(_ layout: FolderHierarchyLayout) {
        Task { await applyLocalOrganization(method: settings.libraryScanMethod, layout: layout) }
    }

    /// Applies a local organization mode + folder layout + custom artist separators together in ONE incremental reorganize pass.
    public func applyLocalOrganization(
        method: LibraryScanMethod,
        layout: FolderHierarchyLayout,
        customSeparators: [String]? = nil
    ) async {
        let methodChanged = settings.libraryScanMethod != method
        let layoutChanged = settings.folderHierarchyLayout != layout
        let separatorsChanged = (customSeparators != nil) && (settings.customArtistSeparators != customSeparators!)
        guard methodChanged || layoutChanged || separatorsChanged else { return }

        if let seps = customSeparators {
            settings.customArtistSeparators = seps
        }

        if methodChanged {
            // Snapshot current mode state (pins/recents) and restore the target mode's
            let currentMode = settings.libraryScanMethod
            var currentModeState = organizationModesContainer.state(for: currentMode)
            currentModeState.pinnedItemIDs = self.pinnedItemIDs
            currentModeState.recentAlbumIDs = self.recentAlbumIDs
            organizationModesContainer.update(state: currentModeState, for: currentMode)

            let targetState = organizationModesContainer.state(for: method)
            self.pinnedItemIDs = targetState.pinnedItemIDs
            self.pinnedAlbumIDs = Set(targetState.pinnedItemIDs.filter { $0.type == PinnedItemType.album }.map { $0.targetID })
            self.recentAlbumIDs = targetState.recentAlbumIDs
        }

        settings.libraryScanMethod = method
        settings.folderHierarchyLayout = layout
        saveSettings()

        if methodChanged {
            saveOrganizationModes()
            savePins()
            saveRecentAlbums()
        }

        // Layout only matters in FOLDER mode; album clustering itself depends on the mode or custom separators.
        let needsRebuild = methodChanged || separatorsChanged || (method == .folderHierarchy && layoutChanged)
        guard needsRebuild else { return }

        if methodChanged || (method == .folderHierarchy && layoutChanged) {
            for folder in settings.linkedFolders {
                if let url = SecurityScopedBookmark.shared.resolveAndAccessBookmark(folderID: folder.id, bookmarkData: folder.bookmarkData) ??
                      (folder.path.map { URL(fileURLWithPath: $0) }) {
                    await rescanSingleFolder(folder: folder, url: url, forceFullScan: true)
                }
            }
        } else {
            await reorganizeLocalTracks(forceRebuild: separatorsChanged)
        }
    }

    /// Incrementally re-organizes LOCAL (non-Jellyfin) tracks off the main actor. Only tracks whose
    /// organized fields actually change are sent through the repository change set (persisted);
    /// albums/artists rebuild once. Skips everything when nothing changed (unless `forceRebuild`,
    /// needed when the mode changed because album clustering depends on it). Stale passes are dropped.
    private func reorganizeLocalTracks(forceRebuild: Bool) async {
        reorganizeGeneration &+= 1
        let generation = reorganizeGeneration
        let mode = settings.libraryScanMethod
        let layout = settings.folderHierarchyLayout
        let overrides = organizationModesContainer.state(for: mode).overrides
        let rootNames = Dictionary(settings.linkedFolders.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let snapshot = self.tracks

        let changed: [Track] = await Task.detached(priority: .userInitiated) {
            var result: [Track] = []
            for track in snapshot where !track.isJellyfinItem {
                let rootName = track.folderID.flatMap { rootNames[$0] }
                let organized = LibraryOrganizer.organize(
                    track: track,
                    mode: mode,
                    override: overrides[track.id],
                    layout: layout,
                    rootFolderName: rootName
                )
                if organized.title != track.title
                    || organized.artist != track.artist
                    || organized.album != track.album
                    || organized.albumArtist != track.albumArtist
                    || organized.year != track.year
                    || organized.trackNumber != track.trackNumber
                    || organized.discNumber != track.discNumber {
                    result.append(organized)
                }
            }
            return result
        }.value

        guard reorganizeGeneration == generation else { return }
        guard !changed.isEmpty || forceRebuild else {
            AppLogger.library.info("Reorganize: no local track changes; skipped rebuild.")
            return
        }

        // Repository is the persisted source of truth; it rebuilds albums/artists off the main actor.
        let newState = await LibraryRepository.shared.applyChangeSet(
            upserted: changed,
            removedIDs: [],
            settings: self.settings,
            verifiedGoodDiffs: self.verifiedGoodDiffs,
            downloadedMetadataCache: self.downloadedMetadataCache
        )
        guard reorganizeGeneration == generation else { return }
        applyLoadedLibraryState(newState)
        saveLibrary()
        AppLogger.library.info("Reorganize: \(changed.count) local tracks changed.")
    }

    /// Persists multi-mode organization state asynchronously
    public func saveOrganizationModes() {
        let container = self.organizationModesContainer
        let url = self.organizationModesFileURL
        let gen = bumpGeneration(for: url)
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(container) {
                await PersistenceWriter.shared.write(data: data, to: url, generation: gen)
            }
        }
    }

    /// Upgrades in-memory placeholder track after on-demand cloud download finishes.
    public func upgradeTrackAfterDownload(trackID: UUID, fileURL: URL) {
        guard let idx = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        let current = tracks[idx]

        Task.detached(priority: .utility) { [weak self] in
            let scanner = AudioScannerService()
            guard let scanned = await scanner.parseAudioTrack(at: fileURL, folderID: current.folderID) else { return }

            await MainActor.run { [weak self] in
                guard let self = self, let currentIndex = self.tracks.firstIndex(where: { $0.id == trackID }) else { return }
                let cur = self.tracks[currentIndex]

                let snapshot = TagSnapshot(
                    title: scanned.title,
                    artist: scanned.artist,
                    album: scanned.album,
                    albumArtist: scanned.albumArtist,
                    year: scanned.year,
                    trackNumber: scanned.trackNumber,
                    discNumber: scanned.discNumber
                )

                let isTagsMode = self.settings.libraryScanMethod == .id3Tags
                let upgraded = cur
                    .withOrganizedMetadata(
                        title: isTagsMode ? scanned.title : cur.title,
                        artist: isTagsMode ? scanned.artist : cur.artist,
                        album: isTagsMode ? scanned.album : cur.album,
                        albumArtist: isTagsMode ? scanned.albumArtist : cur.albumArtist,
                        year: scanned.year ?? cur.year,
                        trackNumber: scanned.trackNumber ?? cur.trackNumber,
                        discNumber: scanned.discNumber ?? cur.discNumber
                    )
                    .withUpdatedTags(
                        metadataSource: .embeddedTags,
                        tagSnapshot: snapshot
                    )
                    .withArtworkKey(scanned.artworkKey ?? cur.artworkKey ?? "")

                self.patchTrackInPlace(upgraded)
                self.saveLibrary()
            }
        }
    }

    /// One-time deterministic Track ID scheme migration from sandbox path hash (v1) to relative path UUID (v2).
    public func migrateTrackIDsToV2() {
        guard settings.trackIDSchemeVersion < 2 else { return }
        AppLogger.storage.info("Starting one-time Track ID Scheme v2 migration...")

        var oldToNewIDMap: [UUID: UUID] = [:]
        var newTracks: [Track] = []
        var seenNewIDs = Set<UUID>()

        for track in self.tracks {
            if track.isJellyfinItem || track.metadataSource == .server {
                if !seenNewIDs.contains(track.id) {
                    seenNewIDs.insert(track.id)
                    newTracks.append(track)
                }
                continue
            }

            let relativePath = track.relativePath ?? {
                if let folderID = track.folderID,
                   let folderURL = SecurityScopedBookmark.shared.url(for: folderID) {
                    return TrackIdentity.computeRelativePath(fileURL: track.url, folderURL: folderURL)
                }
                return track.url.lastPathComponent
            }()

            let newID = TrackIdentity.localTrackID(folderID: track.folderID, relativePath: relativePath)
            if seenNewIDs.contains(newID) {
                // Collision: keep first entry
                continue
            }
            seenNewIDs.insert(newID)
            oldToNewIDMap[track.id] = newID

            let migratedTrack = track.withIdentity(
                id: newID,
                relativePath: relativePath,
                metadataSource: track.metadataSource ?? .embeddedTags,
                tagSnapshot: track.tagSnapshot
            )
            newTracks.append(migratedTrack)
        }

        self.tracks = newTracks

        // Remap playlists
        for i in 0..<self.playlists.count {
            self.playlists[i].trackIDs = self.playlists[i].trackIDs.map { oldID in
                oldToNewIDMap[oldID] ?? oldID
            }
        }

        // Remap play counts
        var newPlayCounts: [UUID: Int] = [:]
        for (oldID, count) in self.playCounts {
            let targetID = oldToNewIDMap[oldID] ?? oldID
            newPlayCounts[targetID] = count
        }
        self.playCounts = newPlayCounts

        // Remap playback positions
        var newPositions: [UUID: TimeInterval] = [:]
        for (oldID, pos) in self.playbackPositions {
            let targetID = oldToNewIDMap[oldID] ?? oldID
            newPositions[targetID] = pos
        }
        self.playbackPositions = newPositions

        // Remap recent search tracks
        self.recentSearchPlayedTrackIDs = self.recentSearchPlayedTrackIDs.map { oldID in
            oldToNewIDMap[oldID] ?? oldID
        }

        // Remap EqualizerManager.perTrackEQMap
        EqualizerManager.shared.remapTrackIDs(using: oldToNewIDMap)

        // Remap active player queues
        AudioPlayerService.shared?.remapTrackIDs(using: oldToNewIDMap)

        self.settings.trackIDSchemeVersion = 2
        saveSettings()
        rebuildAlbumsAndArtists()
        saveLibrary()
        savePlaylists()
        savePlayCounts()
        savePlaybackPositions()
        saveRecentSearchPlayedTracks()

        AppLogger.storage.info("Track ID Scheme v2 migration complete. Remapped \(oldToNewIDMap.count) tracks.")
    }

    // Save playlists asynchronously
    public func savePlaylists() {
        let playlistsToSave = self.playlists
        let url = self.playlistsFileURL
        let binUrl = self.playlistsBinaryCacheURL
        Task.detached(priority: .utility) {
            Self.saveFast(playlistsToSave, to: binUrl, jsonURL: url)
        }
    }

    // Save play counts asynchronously with debouncing & generation tracking
    public func savePlayCounts() {
        savePlayCountsDebounceTask?.cancel()
        let counts = self.playCounts
        let url = self.playCountsFileURL
        let binUrl = self.playCountsBinaryCacheURL
        let genJson = bumpGeneration(for: url)
        let genBin = bumpGeneration(for: binUrl)

        savePlayCountsDebounceTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }

            Task.detached(priority: .utility) {
                let stringKeyed = Dictionary(counts.map { ($0.key.uuidString, $0.value) }, uniquingKeysWith: { first, _ in first })
                var items: [(data: Data, url: URL, generation: Int)] = []
                if let json = try? JSONEncoder().encode(stringKeyed) {
                    items.append((json, url, genJson))
                }
                let plist = PropertyListEncoder()
                plist.outputFormat = .binary
                if let bin = try? plist.encode(stringKeyed) {
                    items.append((bin, binUrl, genBin))
                }
                await PersistenceWriter.shared.writeBatch(items)
            }
        }
    }

    // Set playback position for a track
    public func setPlaybackPosition(_ position: TimeInterval, for trackID: UUID) {
        if position <= 0 {
            playbackPositions.removeValue(forKey: trackID)
        } else {
            playbackPositions[trackID] = position
        }
        savePlaybackPositions()
    }

    // Remove playback position for a track
    public func removePlaybackPosition(for trackID: UUID) {
        if playbackPositions.removeValue(forKey: trackID) != nil {
            savePlaybackPositions()
        }
    }

    // Retrieve playback position for a track
    public func playbackPosition(for trackID: UUID) -> TimeInterval? {
        playbackPositions[trackID]
    }

    // Save playback positions asynchronously
    public func savePlaybackPositions() {
        let positions = self.playbackPositions
        let url = self.playbackPositionsFileURL
        let binUrl = self.playbackPositionsBinaryCacheURL
        Task.detached(priority: .utility) {
            let stringKeyed = Dictionary(positions.map { ($0.key.uuidString, $0.value) }, uniquingKeysWith: { first, _ in first })
            Self.saveFast(stringKeyed, to: binUrl, jsonURL: url)
        }
    }

    // Save pins asynchronously
    public func savePins() {
        let pins = self.pinnedItemIDs
        let items = self.pinnedItemsCache
        let url = self.pinsFileURL
        let cacheUrl = self.pinnedItemsCacheURL
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(pins) {
                try? data.write(to: url, options: .atomic)
            }
            if let jsonData = try? JSONEncoder().encode(items) {
                try? jsonData.write(to: cacheUrl, options: .atomic)
            }
        }
    }

    // Instant sync load of lightweight preferences for immediate frame 1 paint
    private func loadLightweightPreferences() {
        if let data = try? Data(contentsOf: settingsFileURL),
           let loaded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.isApplyingLoadedSettings = true
            self.settings = loaded
            self.selectedCategory = loaded.defaultLibraryCategory
            self.trackSortOption = loaded.trackSortOption
            self.isTrackSortReversed = loaded.isTrackSortReversed
            self.artistSortOption = loaded.artistSortOption
            self.isArtistSortReversed = loaded.isArtistSortReversed
            self.albumSortOption = loaded.albumSortOption
            self.isAlbumSortReversed = loaded.isAlbumSortReversed
            self.playlistSortOption = loaded.playlistSortOption
            self.isPlaylistSortReversed = loaded.isPlaylistSortReversed
            self.isApplyingLoadedSettings = false
            // Repair a lone source left disabled by an earlier removal (before the library view is built)
            enforceSoleSourceEnabled(rebuild: false)
        }
        HapticManager.shared.isEnabled = self.settings.isHapticsEnabled
        applyOfflineMode()

        if let data = try? Data(contentsOf: pinsFileURL),
           let loadedPins = try? JSONDecoder().decode([PinnedItemIdentifier].self, from: data) {
            self.pinnedItemIDs = loadedPins
            self.pinnedAlbumIDs = Set(loadedPins.filter { $0.type == .album }.map { $0.targetID })
        }

        // Instant frame 1 cached pinned items
        if let data = try? Data(contentsOf: pinnedItemsCacheURL) {
            if let loadedPinnedItems = try? JSONDecoder().decode([PinnedItem].self, from: data) {
                self.pinnedItemsCache = loadedPinnedItems
            } else if let loadedPinnedItems = try? PropertyListDecoder().decode([PinnedItem].self, from: data) {
                self.pinnedItemsCache = loadedPinnedItems
            }
        }

        if let data = try? Data(contentsOf: recentAlbumsFileURL),
           let loadedRecent = try? JSONDecoder().decode([String].self, from: data) {
            self.recentAlbumIDs = loadedRecent
        }

        // Instant frame 1 cached recent albums for "LATEST PLAYS"
        if let data = try? Data(contentsOf: recentAlbumsCacheURL) {
            if let loadedRecentAlbums = try? JSONDecoder().decode([Album].self, from: data) {
                self.recentAlbumsCache = loadedRecentAlbums
            } else if let loadedRecentAlbums = try? PropertyListDecoder().decode([Album].self, from: data) {
                self.recentAlbumsCache = loadedRecentAlbums
            }
        }

        if let data = try? Data(contentsOf: recentSearchTracksFileURL),
           let loadedSearchTracks = try? JSONDecoder().decode([UUID].self, from: data) {
            self.recentSearchPlayedTrackIDs = loadedSearchTracks
        }

        // Instant frame 1 cached folder stats (for instantaneous Sources & Folders tab count display)
        if let data = try? Data(contentsOf: folderStatsFileURL),
           let loadedStats = try? JSONDecoder().decode([String: FolderStats].self, from: data) {
            self.cachedFolderStats = Dictionary(loadedStats.compactMap { key, val in
                UUID(uuidString: key).map { ($0, val) }
            }, uniquingKeysWith: { first, _ in first })
        } else if let data = try? Data(contentsOf: folderStatsCacheURL) {
            if let loadedStats = try? PropertyListDecoder().decode([String: FolderStats].self, from: data) {
                self.cachedFolderStats = Dictionary(loadedStats.compactMap { key, val in
                    UUID(uuidString: key).map { ($0, val) }
                }, uniquingKeysWith: { first, _ in first })
            }
        }

        if let lastIDStr = UserDefaults.standard.string(forKey: "last_added_playlist_id_v1"),
           let lastID = UUID(uuidString: lastIDStr) {
            self.lastAddedPlaylistID = lastID
        }

        if let data = try? Data(contentsOf: organizationModesFileURL),
           let loadedModes = try? JSONDecoder().decode(OrganizationModesContainer.self, from: data) {
            self.organizationModesContainer = loadedModes
        }

        if let data = UserDefaults.standard.data(forKey: "jellyfin_last_sync_dates_v1"),
           let loadedSyncDates = try? JSONDecoder().decode([UUID: Date].self, from: data) {
            self.jellyfinLastSyncDates = loadedSyncDates
        }
    }

    /// Persists last sync timestamps per Jellyfin server ID to UserDefaults.
    public func saveJellyfinLastSyncDates() {
        if let data = try? JSONEncoder().encode(jellyfinLastSyncDates) {
            UserDefaults.standard.set(data, forKey: "jellyfin_last_sync_dates_v1")
        }
    }

    // Rebuilds fast lookup index from loaded artist entities
    public func rebuildArtistLookupIndex() {
        var lookup: [String: Artist] = [:]
        for artist in artists {
            let canon = ArtistParser.canonicalArtistKey(artist.name)
            lookup[canon] = artist
            lookup[artist.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] = artist
            lookup[artist.id] = artist
        }
        self.artistLookupIndex = lookup
    }

    // Streams heavy track library and cached collections asynchronously off main thread
    private func loadPersistedStateAsync() {
        let storageDir = self.storageDirectoryURL
        let expectedSettingsHash = computeSettingsHash()
        let currentSettings = self.settings

        let playURL = self.playlistsFileURL
        let playBinURL = self.playlistsBinaryCacheURL
        let countsURL = self.playCountsFileURL
        let countsBinURL = self.playCountsBinaryCacheURL
        let posURL = self.playbackPositionsFileURL
        let posBinURL = self.playbackPositionsBinaryCacheURL
        let dupURL = self.duplicatesFileURL
        let enrichURL = self.enrichmentFileURL
        let goodURL = self.verifiedGoodFileURL
        let unmatchURL = self.unmatchedFileURL
        let metaCacheURL = self.downloadedMetadataCacheFileURL
        let serverSources = self.settings.serverSources

        // TIER 1: Ultra-fast flat repository loading with fallback to SQLite rescue and chunks
        Task.detached(priority: .userInitiated) { [weak self] in
            // Step 1: Concurrently load metadata caches first
            async let dupTask: [DuplicateGroup]? = {
                guard let data = try? Data(contentsOf: dupURL) else { return nil }
                return try? JSONDecoder().decode([DuplicateGroup].self, from: data)
            }()
            async let diffsTask: [MetadataDiff]? = {
                guard let data = try? Data(contentsOf: enrichURL) else { return nil }
                return try? JSONDecoder().decode([MetadataDiff].self, from: data)
            }()
            async let goodTask: [MetadataDiff]? = {
                guard let data = try? Data(contentsOf: goodURL) else { return nil }
                return try? JSONDecoder().decode([MetadataDiff].self, from: data)
            }()
            async let unmatchedTask: [UUID]? = {
                guard let data = try? Data(contentsOf: unmatchURL) else { return nil }
                return try? JSONDecoder().decode([UUID].self, from: data)
            }()
            async let metaCacheTask: PersistentDownloadedMetadataCache? = {
                guard let data = try? Data(contentsOf: metaCacheURL) else { return nil }
                return try? JSONDecoder().decode(PersistentDownloadedMetadataCache.self, from: data)
            }()

            let (state, hashMismatch) = await LibraryRepository.shared.load(
                storageDir: storageDir,
                expectedSettingsHash: expectedSettingsHash,
                settings: currentSettings
            )

            let loadedDuplicates = await dupTask ?? []
            let loadedDiffs = await diffsTask ?? []
            let loadedGood = (await goodTask ?? []).filter { ($0.localTrack.year ?? 0) >= 1900 }
            let loadedUnmatched = await unmatchedTask ?? []
            let loadedMetaCache = await metaCacheTask ?? PersistentDownloadedMetadataCache()

            if !serverSources.isEmpty && !state.tracks.isEmpty {
                ServerArtworkRegistry.shared.populateFromTracks(state.tracks, servers: serverSources)
            }

            await MainActor.run { [weak self] in
                guard let self = self else { return }
                self.duplicateGroups = loadedDuplicates
                self.enrichmentDiffs = loadedDiffs
                self.verifiedGoodDiffs = loadedGood
                self.unmatchedTrackIDs = Set(loadedUnmatched)
                self.downloadedMetadataCache = loadedMetaCache

                self.applyLoadedLibraryState(state)

                let triggerOneTimeMetadataHealIfNeeded: @MainActor () -> Void = { [weak self] in
                    guard let self = self else { return }
                    // Restore any tracks previously auto-hidden by cross-album normalization so genuine duplicates re-evaluate cleanly.
                    if !UserDefaults.standard.bool(forKey: "restored_cross_album_auto_dups_v1") {
                        UserDefaults.standard.set(true, forKey: "restored_cross_album_auto_dups_v1")
                        self.clearAutomaticHiddenDuplicates(restoreTracks: true)
                    }
                    guard !UserDefaults.standard.bool(forKey: "library_metadata_healed_v2") else { return }
                    UserDefaults.standard.set(true, forKey: "library_metadata_healed_v2")
                    guard !self.settings.linkedFolders.isEmpty else { return }
                    let foldersSnapshot = self.settings.linkedFolders
                    Task { @MainActor [weak self] in
                        guard let self = self else { return }
                        for folder in foldersSnapshot {
                            var waitSteps = 0
                            while self.isScanning && waitSteps < 120 {
                                waitSteps += 1
                                try? await Task.sleep(nanoseconds: 250_000_000)
                            }
                            if let url = SecurityScopedBookmark.shared.resolveAndAccessBookmark(folderID: folder.id, bookmarkData: folder.bookmarkData) ??
                                (folder.path.map { URL(fileURLWithPath: $0) }) {
                                await self.rescanSingleFolder(folder: folder, url: url, forceFullScan: true)
                            }
                        }
                    }
                }

                if hashMismatch {
                    // Server tracks are re-organized too (server pass-through replaces the old folder parsing);
                    // only tracks whose organized fields change are upserted, then everything regroups once.
                    let mode = currentSettings.libraryScanMethod
                    let overrides = self.organizationModesContainer.state(for: mode).overrides
                    let snapshot = state.tracks
                    Task.detached(priority: .utility) { [weak self] in
                        guard let self = self else { return }
                        let reorganized: [Track] = snapshot.compactMap { track in
                            guard track.isJellyfinItem else { return nil }
                            let organized = LibraryOrganizer.organize(track: track, mode: mode, override: overrides[track.id])
                            let changed = organized.title != track.title || organized.artist != track.artist
                                || organized.album != track.album || organized.albumArtist != track.albumArtist
                                || organized.year != track.year || organized.trackNumber != track.trackNumber
                                || organized.discNumber != track.discNumber
                            return changed ? organized : nil
                        }
                        let rebuilt: LibraryState
                        if reorganized.isEmpty {
                            rebuilt = await LibraryRepository.shared.rebuildAll(
                                settings: currentSettings,
                                verifiedGoodDiffs: loadedGood,
                                downloadedMetadataCache: loadedMetaCache
                            )
                        } else {
                            rebuilt = await LibraryRepository.shared.applyChangeSet(
                                upserted: reorganized,
                                removedIDs: [],
                                settings: currentSettings,
                                verifiedGoodDiffs: loadedGood,
                                downloadedMetadataCache: loadedMetaCache
                            )
                        }
                        await MainActor.run {
                            self.applyLoadedLibraryState(rebuilt)
                            self.saveLibrary()
                            triggerOneTimeMetadataHealIfNeeded()
                        }
                    }
                } else {
                    triggerOneTimeMetadataHealIfNeeded()
                }
            }
        }

        // TIER 1B: Instant Playlists, Play Counts & Playback Positions (Concurrent User-Initiated Task)
        Task.detached(priority: .userInitiated) { [weak self] in
            async let plTask: [Playlist]? = Self.loadFast(from: playBinURL, fallbackJSONURL: playURL) { fallback in
                Task.detached(priority: .utility) {
                    let encoder = PropertyListEncoder()
                    encoder.outputFormat = .binary
                    if let binData = try? encoder.encode(fallback) {
                        try? binData.write(to: playBinURL, options: .atomic)
                    }
                }
            }

            async let countsTask: [String: Int]? = Self.loadFast(from: countsBinURL, fallbackJSONURL: countsURL) { fallback in
                Task.detached(priority: .utility) {
                    let encoder = PropertyListEncoder()
                    encoder.outputFormat = .binary
                    if let binData = try? encoder.encode(fallback) {
                        try? binData.write(to: countsBinURL, options: .atomic)
                    }
                }
            }

            async let posTask: [String: TimeInterval]? = Self.loadFast(from: posBinURL, fallbackJSONURL: posURL) { fallback in
                Task.detached(priority: .utility) {
                    let encoder = PropertyListEncoder()
                    encoder.outputFormat = .binary
                    if let binData = try? encoder.encode(fallback) {
                        try? binData.write(to: posBinURL, options: .atomic)
                    }
                }
            }

            let loadedPlaylists = await plTask
            let loadedCounts = await countsTask
            let loadedPositions = await posTask

            await MainActor.run { [weak self] in
                guard let self = self else { return }
                if let p = loadedPlaylists {
                    self.playlists = p
                }
                if let c = loadedCounts {
                    self.playCounts = Dictionary(c.compactMap { key, val in
                        UUID(uuidString: key).map { ($0, val) }
                    }, uniquingKeysWith: { first, _ in first })
                }
                if let pos = loadedPositions {
                    self.playbackPositions = Dictionary(pos.compactMap { key, val in
                        UUID(uuidString: key).map { ($0, val) }
                    }, uniquingKeysWith: { first, _ in first })
                }
                self.invalidateSortedCaches()
                self.prewarmTrackSort()
            }
        }
    }
}


// MARK: - Hidden Library Items (Settings > Sources > HIDDEN)

/// A playlist position a track held when it was hidden, so RETURN can put it back in place.
nonisolated public struct HiddenPlaylistSlot: Codable, Sendable, Hashable {
    public let playlistID: UUID
    public let index: Int
}

/// Saved copy of one hidden track. Hiding removes the track from the library, so this is the only copy of its metadata.
nonisolated public struct HiddenTrackRecord: Codable, Sendable, Hashable {
    public let track: Track
    public let playlistSlots: [HiddenPlaylistSlot]
    /// Exact path stored in `removedTrackPaths` (local files only).
    public let blockedPath: String?
}

/// One HIDDEN row: a hidden track, a hidden album (RETURN brings back all its tracks),
/// or a server item hidden before saved copies existed (shown as UNKNOWN ITEM, never persisted).
nonisolated public struct HiddenLibraryItem: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case track
        case album
        case unknownServerItem
        /// Server album discarded by Sources > HIDE DUPLICATES (not a manual hide).
        case autoDuplicate
    }

    public let id: String
    public let kind: Kind
    public let hiddenDate: Date
    public let title: String
    public let subtitle: String
    public let artworkKey: String?
    public var records: [HiddenTrackRecord]
    public let serverItemID: String?
}

/// On-disk contents of `hidden_items.json`.
nonisolated struct HiddenItemsFileContents: Codable, Sendable {
    var items: [HiddenLibraryItem]
    /// Server item IDs blocked because they were deleted (not hidden); never listed under HIDDEN.
    var deletedServerItemIDs: Set<String>
}

/// A legacy hidden local file waiting to have its tags read.
nonisolated struct HiddenLegacyJob: Sendable {
    let blockedPath: String
    let folderID: UUID
    let rootURL: URL
    /// Path relative to the folder root, used when the stored absolute path moved (sandbox container change).
    let relativePath: String?
}

extension LibraryStore {
    var hiddenItemsFileURL: URL {
        storageDirectoryURL.appendingPathComponent("hidden_items.json")
    }

    /// Server tracks are blocked by item ID; local tracks by file path.
    func isHiddenServerTrack(_ track: Track) -> Bool {
        track.isJellyfinItem || track.metadataSource == .server
    }

    func hiddenServerItemID(for track: Track) -> String? {
        guard isHiddenServerTrack(track) else { return nil }
        return track.jellyfinItemId ?? JellyfinPlaybackReporter.extractItemId(from: track)
    }

    // MARK: Load / Save

    func loadHiddenItemsInBackground() {
        let url = hiddenItemsFileURL
        Task.detached(priority: .utility) { [weak self] in
            let contents = LibraryStore.readHiddenItemsFile(at: url)
            await self?.applyLoadedHiddenItems(contents)
        }
    }

    nonisolated static func readHiddenItemsFile(at url: URL) -> HiddenItemsFileContents? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(HiddenItemsFileContents.self, from: data)
    }

    func applyLoadedHiddenItems(_ contents: HiddenItemsFileContents?) {
        guard !hiddenItemsLoaded else { return }
        hiddenItemsLoaded = true
        hiddenDeletedServerItemIDs = contents?.deletedServerItemIDs ?? []
        hiddenItems = contents?.items ?? []
        recomputeUnknownHiddenItems()
    }

    /// Synchronous fallback so a hide right after launch never overwrites a list that has not loaded yet.
    func ensureHiddenItemsLoaded() {
        guard !hiddenItemsLoaded else { return }
        applyLoadedHiddenItems(Self.readHiddenItemsFile(at: hiddenItemsFileURL))
    }

    func saveHiddenItems() {
        let contents = HiddenItemsFileContents(
            items: hiddenItems.filter { $0.kind != .unknownServerItem },
            deletedServerItemIDs: hiddenDeletedServerItemIDs
        )
        let url = hiddenItemsFileURL
        let gen = bumpGeneration(for: url)
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(contents) {
                _ = await PersistenceWriter.shared.write(data: data, to: url, generation: gen)
            }
        }
    }

    func hiddenItemsDidChange() {
        recomputeUnknownHiddenItems()
        saveHiddenItems()
    }

    /// Sorts newest first and rebuilds the UNKNOWN ITEM rows for server IDs hidden before saved copies existed.
    func recomputeUnknownHiddenItems() {
        var known = hiddenItems.filter { $0.kind != .unknownServerItem }
        var covered = Set<String>()
        for item in known {
            for record in item.records {
                if let itemID = hiddenServerItemID(for: record.track) { covered.insert(itemID) }
            }
        }
        let unknownIDs = settings.removedJellyfinItemIDs
            .subtracting(covered)
            .subtracting(hiddenDeletedServerItemIDs)
            .sorted()
        known.sort { a, b in
            if a.hiddenDate != b.hiddenDate { return a.hiddenDate > b.hiddenDate }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
        let servers = settings.serverSources
        let hint = servers.count == 1 ? servers[0].serverName.uppercased() : "SERVER ITEM"
        let unknown = unknownIDs.map { itemID in
            HiddenLibraryItem(
                id: "server:\(itemID)",
                kind: .unknownServerItem,
                hiddenDate: .distantPast,
                title: "UNKNOWN ITEM",
                subtitle: "\(hint) • ID \(itemID.prefix(8).uppercased())",
                artworkKey: nil,
                records: [],
                serverItemID: itemID
            )
        }
        hiddenItems = known + unknown
    }

    // MARK: Record

    /// Saves copies of tracks about to be hidden, with their playlist positions. Call BEFORE they leave
    /// `tracks` and playlists. An album becomes one row; single tracks become one row each.
    func recordHiddenTracks(_ hiddenTracks: [Track], album: Album?) {
        guard !hiddenTracks.isEmpty else { return }
        ensureHiddenItemsLoaded()
        let ids = Set(hiddenTracks.map(\.id))

        // One pass over playlists: where each hidden track sat.
        var slots: [UUID: [HiddenPlaylistSlot]] = [:]
        for playlist in playlists {
            for (index, trackID) in playlist.trackIDs.enumerated() where ids.contains(trackID) {
                slots[trackID, default: []].append(HiddenPlaylistSlot(playlistID: playlist.id, index: index))
            }
        }

        let records = hiddenTracks.map { track in
            HiddenTrackRecord(
                track: track,
                playlistSlots: slots[track.id] ?? [],
                blockedPath: isHiddenServerTrack(track) ? nil : track.url.standardizedFileURL.path
            )
        }
        pruneHiddenRecords(trackIDs: ids)

        let now = Date()
        if let album {
            let item = HiddenLibraryItem(
                id: "album:\(album.id):\(UUID().uuidString)",
                kind: .album,
                hiddenDate: now,
                title: album.title,
                subtitle: album.artist,
                artworkKey: album.effectiveArtworkKey ?? hiddenTracks.first?.artworkKey,
                records: records,
                serverItemID: nil
            )
            hiddenItems.insert(item, at: 0)
        } else {
            let items = records.map { record in
                HiddenLibraryItem(
                    id: "track:\(record.track.id.uuidString)",
                    kind: .track,
                    hiddenDate: now,
                    title: record.track.title,
                    subtitle: record.track.artist,
                    artworkKey: record.track.artworkKey,
                    records: [record],
                    serverItemID: nil
                )
            }
            hiddenItems.insert(contentsOf: items, at: 0)
        }
        hiddenItemsDidChange()
    }

    /// Drops older saved copies of the same tracks (a track hidden twice keeps only its newest row).
    func pruneHiddenRecords(trackIDs: Set<UUID>) {
        guard !trackIDs.isEmpty, !hiddenItems.isEmpty else { return }
        var changed = false
        var updated: [HiddenLibraryItem] = []
        updated.reserveCapacity(hiddenItems.count)
        for var item in hiddenItems {
            if item.kind != .unknownServerItem {
                let before = item.records.count
                item.records.removeAll { trackIDs.contains($0.track.id) }
                if item.records.count != before {
                    changed = true
                    if item.records.isEmpty { continue }
                }
            }
            updated.append(item)
        }
        if changed { hiddenItems = updated }
    }

    /// Marks a server item ID as really deleted (blocked, but never listed under HIDDEN).
    /// Caller saves with `hiddenItemsDidChange()`.
    func recordDeletedServerItemID(_ itemID: String) {
        ensureHiddenItemsLoaded()
        hiddenDeletedServerItemIDs.insert(itemID)
    }

    /// Clear Everything: empties the HIDDEN list.
    func clearHiddenItems() {
        hiddenResyncTask?.cancel()
        hiddenResyncTask = nil
        hiddenItemsLoaded = true
        hiddenLegacyResolveStarted = false
        hiddenDeletedServerItemIDs = []
        hiddenItems = []
        saveHiddenItems()
    }

    // MARK: Return

    /// RETURN: puts the row's tracks back into the library and the playlists they were in.
    public func returnHiddenItem(_ item: HiddenLibraryItem) {
        ensureHiddenItemsLoaded()
        hiddenItems.removeAll { $0.id == item.id }
        if item.kind == .autoDuplicate {
            // Restore tracks; exempt only the returned track IDs so new duplicates added later still hide.
            for record in item.records {
                if let itemId = hiddenServerItemID(for: record.track) {
                    settings.removedJellyfinItemIDs.remove(itemId)
                }
                settings.hideServerDuplicateExemptTrackIDs.insert(record.track.id)
            }
            saveSettings()
            restoreHiddenRecords(item.records)
            hiddenItemsDidChange()
            rebuildAlbumsAndArtists()
            saveLibrary()
            return
        }
        if item.kind == .unknownServerItem {
            if let itemID = item.serverItemID {
                settings.removedJellyfinItemIDs.remove(itemID)
            }
            saveSettings()
            hiddenItemsDidChange()
            // No saved copy exists, so the item can only come back through a full server sync.
            scheduleHiddenServerResync()
            return
        }
        restoreHiddenRecords(item.records)
        hiddenItemsDidChange()
    }

    func restoreHiddenRecords(_ records: [HiddenTrackRecord]) {
        guard !records.isEmpty else { return }
        let existingIDs = Set(tracks.map(\.id))
        let linkedFolderIDs = Set(settings.linkedFolders.map(\.id))
        let serverIDs = Set(settings.serverSources.map(\.id))
        var toInsert: [Track] = []
        var restored: [HiddenTrackRecord] = []

        for record in records {
            let track = record.track
            if isHiddenServerTrack(track) {
                if let itemID = hiddenServerItemID(for: track) {
                    settings.removedJellyfinItemIDs.remove(itemID)
                }
                // Its server was unlinked since: nothing to return it to.
                guard let folderID = track.folderID, serverIDs.contains(folderID) else { continue }
            } else {
                if let path = record.blockedPath { settings.removedTrackPaths.remove(path) }
                settings.removedTrackPaths.remove(track.url.standardizedFileURL.path)
                // Its folder was unlinked since.
                if let folderID = track.folderID, !linkedFolderIDs.contains(folderID) { continue }
                // The file was deleted or moved since: unblock it, but don't return a dead track.
                let accessible = SecurityScopedBookmark.shared.ensureAccess(for: track.url, folderID: track.folderID)
                guard Self.hiddenFileStillExists(accessible) || Self.hiddenFileStillExists(track.url) else { continue }
            }
            restored.append(record)
            if !existingIDs.contains(track.id) { toInsert.append(track) }
        }

        if !toInsert.isEmpty { tracks.append(contentsOf: toInsert) }
        restoreHiddenPlaylistSlots(for: restored)
        rebuildAlbumsAndArtists()
        Task { await recalculateDuplicates() }
        settings.totalScannedFiles = tracks.count
        saveLibrary()
        savePlaylists()
        saveSettings()
    }

    /// Re-inserts returned tracks at their old playlist positions (end if out of range); deleted playlists are skipped.
    func restoreHiddenPlaylistSlots(for records: [HiddenTrackRecord]) {
        var slotsByPlaylist: [UUID: [(trackID: UUID, index: Int)]] = [:]
        for record in records {
            for slot in record.playlistSlots {
                slotsByPlaylist[slot.playlistID, default: []].append((record.track.id, slot.index))
            }
        }
        guard !slotsByPlaylist.isEmpty else { return }
        var updated = playlists
        var changed = false
        for i in updated.indices {
            guard let entries = slotsByPlaylist[updated[i].id] else { continue }
            var ids = updated[i].trackIDs
            let alreadyPresent = Set(ids)
            for entry in entries.sorted(by: { $0.index < $1.index }) where !alreadyPresent.contains(entry.trackID) {
                ids.insert(entry.trackID, at: min(max(entry.index, 0), ids.count))
            }
            if ids != updated[i].trackIDs {
                updated[i].trackIDs = ids
                updated[i].dateModified = Date()
                changed = true
            }
        }
        if changed { playlists = updated }
    }

    /// Clears incremental sync dates and resyncs every server (debounced, so several RETURNs cause one resync).
    func scheduleHiddenServerResync() {
        hiddenResyncTask?.cancel()
        hiddenResyncTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, !Task.isCancelled else { return }
            let servers = self.settings.serverSources
            guard !servers.isEmpty else { return }
            for server in servers {
                self.jellyfinLastSyncDates.removeValue(forKey: server.id)
            }
            self.saveJellyfinLastSyncDates()
            for server in servers {
                if Task.isCancelled { return }
                await self.syncServer(server)
            }
        }
    }

    nonisolated static func hiddenFileStillExists(_ url: URL) -> Bool {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: url.path) { return true }
        // iCloud files that are not downloaded exist only as a ".name.icloud" placeholder.
        let placeholder = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
        return fileManager.fileExists(atPath: placeholder.path)
    }

    // MARK: Legacy (hidden before this list existed)

    /// Lists local files hidden before saved copies existed by reading their tags off the main thread
    /// (once per session, when Sources settings opens). Files that no longer exist, such as deleted
    /// duplicates, are skipped.
    public func resolveLegacyHiddenTracksIfNeeded() {
        ensureHiddenItemsLoaded()
        guard !hiddenLegacyResolveStarted else { return }
        hiddenLegacyResolveStarted = true

        var covered = Set<String>()
        for item in hiddenItems {
            for record in item.records {
                covered.insert(record.blockedPath ?? record.track.url.standardizedFileURL.path)
            }
        }
        let pending = settings.removedTrackPaths.subtracting(covered)
        guard !pending.isEmpty else { return }

        // Folder roots: the resolved bookmark URL plus the stored path (they differ after container moves).
        struct FolderRoot { let id: UUID; let root: URL; let prefixes: [String] }
        var roots: [FolderRoot] = []
        for folder in settings.linkedFolders {
            let resolved = SecurityScopedBookmark.shared.url(for: folder.id)
            let stored = folder.path.map { URL(fileURLWithPath: $0) }
            guard let root = resolved ?? stored else { continue }
            // Start folder access once per folder here, so the background reads below need no main-actor calls.
            _ = SecurityScopedBookmark.shared.ensureAccess(for: root, folderID: folder.id)
            let prefixes = [resolved, stored].compactMap { $0?.standardizedFileURL.path }
                .map { $0.hasSuffix("/") ? $0 : $0 + "/" }
            roots.append(FolderRoot(id: folder.id, root: root, prefixes: prefixes))
        }

        var jobs: [HiddenLegacyJob] = []
        for path in pending {
            guard let match = roots.first(where: { r in r.prefixes.contains { path.hasPrefix($0) } }),
                  let prefix = match.prefixes.first(where: { path.hasPrefix($0) }) else { continue }
            jobs.append(HiddenLegacyJob(
                blockedPath: path,
                folderID: match.id,
                rootURL: match.root,
                relativePath: String(path.dropFirst(prefix.count))
            ))
        }
        guard !jobs.isEmpty else { return }

        Task.detached(priority: .utility) { [weak self] in
            var found: [(String, Track)] = []
            for job in jobs {
                if Task.isCancelled { return }
                var candidates = [URL(fileURLWithPath: job.blockedPath)]
                if let rel = job.relativePath, !rel.isEmpty {
                    candidates.append(job.rootURL.appendingPathComponent(rel))
                }
                // Skip files that are gone (deleted, or a real duplicate deletion).
                guard let url = candidates.first(where: { LibraryStore.hiddenFileStillExists($0) }) else { continue }
                if let track = await AudioScannerService.shared.parseAudioTrack(
                    at: url, folderID: job.folderID, rootFolderURL: job.rootURL
                ) {
                    found.append((job.blockedPath, track))
                }
            }
            guard !found.isEmpty else { return }
            let results = found
            await self?.addLegacyHiddenTracks(results)
        }
    }

    func addLegacyHiddenTracks(_ found: [(String, Track)]) {
        var covered = Set<String>()
        var usedIDs = Set<String>()
        for item in hiddenItems {
            usedIDs.insert(item.id)
            for record in item.records {
                covered.insert(record.blockedPath ?? record.track.url.standardizedFileURL.path)
            }
        }
        var newItems: [HiddenLibraryItem] = []
        for (path, track) in found {
            // Still hidden, not already listed (e.g. returned or re-hidden while tags were read).
            guard settings.removedTrackPaths.contains(path), !covered.contains(path) else { continue }
            let itemID = "legacy:\(path)"
            guard usedIDs.insert(itemID).inserted else { continue }
            newItems.append(HiddenLibraryItem(
                id: itemID,
                kind: .track,
                hiddenDate: .distantPast,
                title: track.title,
                subtitle: track.artist,
                artworkKey: track.artworkKey,
                records: [HiddenTrackRecord(track: track, playlistSlots: [], blockedPath: path)],
                serverItemID: nil
            ))
        }
        guard !newItems.isEmpty else { return }
        hiddenItems.append(contentsOf: newItems)
        hiddenItemsDidChange()
    }
}
