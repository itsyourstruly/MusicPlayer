import Foundation

// MARK: - Codable Models for Jellyfin Responses

private struct JellyfinViewsResponse: Codable, Sendable {
    let items: [JellyfinViewItem]?
    enum CodingKeys: String, CodingKey {
        case items = "Items"
    }
}

private struct JellyfinViewItem: Codable, Sendable {
    let id: String
    let collectionType: String?
    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case collectionType = "CollectionType"
    }
}

private struct JellyfinItemsResponse: Codable, Sendable {
    let items: [JellyfinAudioItem]?
    let totalRecordCount: Int?
    enum CodingKeys: String, CodingKey {
        case items = "Items"
        case totalRecordCount = "TotalRecordCount"
    }
}

private struct JellyfinNameIdPair: Codable, Sendable {
    let name: String?
    let id: String?
    enum CodingKeys: String, CodingKey {
        case name = "Name"
        case id = "Id"
    }
}

private struct JellyfinMediaSource: Codable, Sendable {
    let container: String?
    let bitRate: Int?
    let size: Int64?
    let mediaStreams: [JellyfinMediaStream]?
    enum CodingKeys: String, CodingKey {
        case container = "Container"
        case bitRate = "Bitrate"
        case size = "Size"
        case mediaStreams = "MediaStreams"
    }
}

private struct JellyfinMediaStream: Codable, Sendable {
    let codec: String?
    let sampleRate: Int?
    let bitRate: Int?
    let channels: Int?
    let type: String?
    let bitDepth: Int?
    enum CodingKeys: String, CodingKey {
        case codec = "Codec"
        case sampleRate = "SampleRate"
        case bitRate = "BitRate"
        case channels = "Channels"
        case type = "Type"
        case bitDepth = "BitDepth"
    }
}

private struct JellyfinAudioItem: Codable, Sendable {
    let id: String
    let name: String?
    let artists: [String]?
    let artistItems: [JellyfinNameIdPair]?
    let albumArtist: String?
    let albumArtists: [JellyfinNameIdPair]?
    let album: String?
    let productionYear: Int?
    let premiereDate: String?
    let indexNumber: Int?
    let parentIndexNumber: Int?
    let runTimeTicks: Double?
    let container: String?
    let path: String?
    let dateCreated: String?
    let albumId: String?
    let albumPrimaryImageTag: String?
    let imageTags: [String: String]?
    let genres: [String]?
    let mediaSources: [JellyfinMediaSource]?

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case artists = "Artists"
        case artistItems = "ArtistItems"
        case albumArtist = "AlbumArtist"
        case albumArtists = "AlbumArtists"
        case album = "Album"
        case productionYear = "ProductionYear"
        case premiereDate = "PremiereDate"
        case indexNumber = "IndexNumber"
        case parentIndexNumber = "ParentIndexNumber"
        case runTimeTicks = "RunTimeTicks"
        case container = "Container"
        case path = "Path"
        case dateCreated = "DateCreated"
        case albumId = "AlbumId"
        case albumPrimaryImageTag = "AlbumPrimaryImageTag"
        case imageTags = "ImageTags"
        case genres = "Genres"
        case mediaSources = "MediaSources"
    }
}

private struct JellyfinSortItemsResponse: Codable, Sendable {
    struct Item: Codable, Sendable {
        let id: String?
        let name: String?
        let sortName: String?
        enum CodingKeys: String, CodingKey {
            case id = "Id"
            case name = "Name"
            case sortName = "SortName"
        }
    }
    let items: [Item]?
    enum CodingKeys: String, CodingKey {
        case items = "Items"
    }
}

private struct JellyfinIdOnlyResponse: Codable, Sendable {
    let items: [JellyfinIdItem]?
    enum CodingKeys: String, CodingKey {
        case items = "Items"
    }
}

private struct JellyfinIdItem: Codable, Sendable {
    let id: String
    enum CodingKeys: String, CodingKey {
        case id = "Id"
    }
}

private struct JellyfinPathItemsResponse: Codable, Sendable {
    let items: [JellyfinPathItem]?
    let totalRecordCount: Int?
    enum CodingKeys: String, CodingKey {
        case items = "Items"
        case totalRecordCount = "TotalRecordCount"
    }
}

private struct JellyfinPathItem: Codable, Sendable {
    let id: String
    let path: String?
    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case path = "Path"
    }
}

// MARK: - Jellyfin Library Roots

/// Persisted server-side music library root paths per Jellyfin server link, used to turn absolute
/// server paths (e.g. /media/music/Artist/Album/01 Track.flac) into library-relative folder paths.
nonisolated public enum JellyfinLibraryRoots {
    private static func key(_ linkID: UUID) -> String { "jellyfin_library_roots_v1_\(linkID.uuidString)" }

    public static func roots(for linkID: UUID) -> [String] {
        UserDefaults.standard.stringArray(forKey: key(linkID)) ?? []
    }

    public static func setRoots(_ roots: [String], for linkID: UUID) {
        UserDefaults.standard.set(roots, forKey: key(linkID))
    }

    /// Case-preserving library-relative path (NFC, forward slashes, no leading slash), or nil if the
    /// path is not under any known root.
    public static func relativePath(for rawPath: String, roots: [String]) -> String? {
        let path = rawPath.replacingOccurrences(of: "\\", with: "/").precomposedStringWithCanonicalMapping
        var bestRoot: String? = nil
        for root in roots {
            let r = root.replacingOccurrences(of: "\\", with: "/").precomposedStringWithCanonicalMapping
            guard !r.isEmpty, path.hasPrefix(r) else { continue }
            let rest = path.dropFirst(r.count)
            guard r.hasSuffix("/") || rest.hasPrefix("/") else { continue }
            if bestRoot == nil || r.count > bestRoot!.count { bestRoot = r }
        }
        guard let root = bestRoot else { return nil }
        var rel = String(path.dropFirst(root.count))
        while rel.contains("//") { rel = rel.replacingOccurrences(of: "//", with: "/") }
        while rel.hasPrefix("/") { rel.removeFirst() }
        return rel.isEmpty ? nil : rel
    }
}

// MARK: - JellyfinSyncService

public final class JellyfinSyncService: Sendable {
    public static let shared = JellyfinSyncService()

    private let session: URLSession

    private static let iso8601WithFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let iso8601Standard: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    public init(session: URLSession = JellyfinClient.syncSession) {
        self.session = session
    }

    /// Fetches audio track changes (upserted tracks and removed track UUIDs) incrementally.
    nonisolated public func fetchAudioTrackChanges(
        for link: ServerSourceLink,
        token: String,
        existingTracks: [Track] = [],
        lastSyncDate: Date? = nil,
        statusHandler: ((String) -> Void)? = nil,
        progressHandler: ((Int, Int) -> Void)? = nil
    ) async throws -> (upserted: [Track], removedIDs: Set<UUID>) {
        if let host = link.serverURL.host, JellyfinClient.isLocalHost(host) {
            let port = link.serverURL.port ?? (link.serverURL.scheme?.lowercased() == "https" ? 443 : 8096)
            try await JellyfinClient.triggerLocalNetworkPrompt(host: host, port: port)
        }

        statusHandler?("DISCOVERING LIBRARIES...")
        let parentIDs = await fetchMusicParentIDs(link: link, token: token)
        let parentIDsToQuery: [String?] = parentIDs.isEmpty ? [nil] : parentIDs.map { Optional($0) }

        statusHandler?("FETCHING TRACKS...")

        if let lastSyncDate = lastSyncDate, !existingTracks.isEmpty {
            do {
                var allServerIDs = Set<String>()
                for parentID in parentIDsToQuery {
                    let ids = try await fetchAllAudioItemIDs(link: link, token: token, parentID: parentID)
                    allServerIDs.formUnion(ids)
                }

                let validServerTrackIDs = Set(allServerIDs.map { TrackIdentity.serverTrackID(sourceID: link.id, kind: link.kind, itemID: $0) })
                let removedIDs = Set(existingTracks.map(\.id).filter { !validServerTrackIDs.contains($0) })
                let survivingTracksMap = Dictionary(existingTracks.filter { validServerTrackIDs.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { _, second in second })

                let adjustedDate = lastSyncDate.addingTimeInterval(-10)
                let minDateStr = Self.iso8601Standard.string(from: adjustedDate)

                var changedItemsMap: [String: JellyfinAudioItem] = [:]
                var seenChangedPaths = Set<String>()
                for parentID in parentIDsToQuery {
                    let items = try await fetchAudioItems(
                        link: link,
                        token: token,
                        parentID: parentID,
                        minDateLastSaved: minDateStr,
                        progressHandler: progressHandler
                    )
                    for item in items {
                        if let p = item.path, !p.isEmpty {
                            if !seenChangedPaths.insert(p.lowercased()).inserted {
                                continue
                            }
                        }
                        changedItemsMap[item.id] = item
                    }
                }

                if changedItemsMap.isEmpty {
                    progressHandler?(survivingTracksMap.count, survivingTracksMap.count)
                    return (upserted: [], removedIDs: removedIDs)
                }

                let changedPaths = changedItemsMap.values.compactMap { $0.path }
                let commonPrefix = findCommonPathPrefix(paths: changedPaths)
                let libraryRoots = JellyfinLibraryRoots.roots(for: link.id)

                var upserted: [Track] = []
                for item in changedItemsMap.values {
                    if let track = mapItemToTrack(
                        item: item,
                        link: link,
                        token: token,
                        commonPrefix: commonPrefix,
                        libraryRoots: libraryRoots,
                        existingTracksByID: survivingTracksMap
                    ) {
                        upserted.append(track)
                    }
                }

                progressHandler?(survivingTracksMap.count + upserted.count, survivingTracksMap.count + upserted.count)
                return (upserted: upserted, removedIDs: removedIDs)
            } catch {
                AppLogger.library.warning("Incremental Jellyfin sync failed, falling back to full sync: \(error.localizedDescription)")
            }
        }

        let fullTracks = try await fetchFullTracks(
            for: link,
            token: token,
            existingTracks: existingTracks,
            parentIDs: parentIDsToQuery,
            progressHandler: progressHandler
        )
        let newIDs = Set(fullTracks.map(\.id))
        let removedIDs = Set(existingTracks.map(\.id).filter { !newIDs.contains($0) })
        return (upserted: fullTracks, removedIDs: removedIDs)
    }

    /// Lightweight one-time backfill: fetches ONLY Id+Path for every audio item (1000/page, 4 concurrent),
    /// determines each music library's root (common folder of its tracks), persists the roots, and
    /// returns case-preserving library-relative paths keyed by Jellyfin item ID. No images/metadata.
    nonisolated public func fetchRelativeItemPaths(
        for link: ServerSourceLink,
        token: String
    ) async throws -> [String: String] {
        let parentIDs = await fetchMusicParentIDs(link: link, token: token)
        let parentIDsToQuery: [String?] = parentIDs.isEmpty ? [nil] : parentIDs.map { Optional($0) }

        var rawPathsByID: [String: String] = [:]
        var roots: [String] = []
        for parentID in parentIDsToQuery {
            let items = try await fetchPathItems(link: link, token: token, parentID: parentID)
            var libraryPaths: [String] = []
            libraryPaths.reserveCapacity(items.count)
            for item in items {
                guard let path = item.path, !path.isEmpty else { continue }
                rawPathsByID[item.id] = path
                libraryPaths.append(path)
            }
            let root = findCommonPathPrefix(paths: libraryPaths)
            if !root.isEmpty { roots.append(root) }
        }

        guard !roots.isEmpty else { return [:] }
        JellyfinLibraryRoots.setRoots(roots, for: link.id)

        var result: [String: String] = [:]
        result.reserveCapacity(rawPathsByID.count)
        for (id, raw) in rawPathsByID {
            if let rel = JellyfinLibraryRoots.relativePath(for: raw, roots: roots) {
                result[id] = rel
            }
        }
        return result
    }

    nonisolated private func fetchPathItems(
        link: ServerSourceLink,
        token: String,
        parentID: String?
    ) async throws -> [JellyfinPathItem] {
        let pageLimit = 1000
        let first = try await fetchPathPage(link: link, token: token, parentID: parentID, startIndex: 0, limit: pageLimit, includeTotal: true)
        var items = first.items ?? []
        let total = first.totalRecordCount ?? items.count
        guard total > pageLimit else { return items }

        var indices = Array(stride(from: pageLimit, to: total, by: pageLimit)).makeIterator()
        try await withThrowingTaskGroup(of: [JellyfinPathItem].self) { group in
            for _ in 0..<4 {
                if let start = indices.next() {
                    group.addTask {
                        try await self.fetchPathPage(link: link, token: token, parentID: parentID, startIndex: start, limit: pageLimit, includeTotal: false).items ?? []
                    }
                }
            }
            while let page = try await group.next() {
                items.append(contentsOf: page)
                if let start = indices.next() {
                    group.addTask {
                        try await self.fetchPathPage(link: link, token: token, parentID: parentID, startIndex: start, limit: pageLimit, includeTotal: false).items ?? []
                    }
                }
            }
        }
        return items
    }

    nonisolated private func fetchPathPage(
        link: ServerSourceLink,
        token: String,
        parentID: String?,
        startIndex: Int,
        limit: Int,
        includeTotal: Bool
    ) async throws -> JellyfinPathItemsResponse {
        let endpoint = link.serverURL.appendingPathComponent("Users/\(link.userId)/Items")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        var queryItems = [
            URLQueryItem(name: "IncludeItemTypes", value: "Audio"),
            URLQueryItem(name: "Recursive", value: "true"),
            URLQueryItem(name: "SortBy", value: "SortName,Id"),
            URLQueryItem(name: "EnableUserData", value: "false"),
            URLQueryItem(name: "EnableImages", value: "false"),
            URLQueryItem(name: "Fields", value: "Path"),
            URLQueryItem(name: "Limit", value: String(limit)),
            URLQueryItem(name: "StartIndex", value: String(startIndex)),
            URLQueryItem(name: "EnableTotalRecordCount", value: includeTotal ? "true" : "false")
        ]
        if let parentID = parentID, !parentID.isEmpty {
            queryItems.append(URLQueryItem(name: "ParentId", value: parentID))
        }
        components?.queryItems = queryItems
        guard let url = components?.url else { throw JellyfinClientError.invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(JellyfinClient.shared.authHeader(token: token), forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 45

        let data = try await Self.performRequest(request, session: session)
        return try JSONDecoder().decode(JellyfinPathItemsResponse.self, from: data)
    }

    /// Fetches all audio items from the server for the specified server link, returning mapped Tracks.
    nonisolated public func fetchAudioTracks(
        for link: ServerSourceLink,
        token: String,
        existingTracks: [Track] = [],
        lastSyncDate: Date? = nil,
        statusHandler: ((String) -> Void)? = nil,
        progressHandler: ((Int, Int) -> Void)? = nil
    ) async throws -> [Track] {
        if let host = link.serverURL.host, JellyfinClient.isLocalHost(host) {
            let port = link.serverURL.port ?? (link.serverURL.scheme?.lowercased() == "https" ? 443 : 8096)
            try await JellyfinClient.triggerLocalNetworkPrompt(host: host, port: port)
        }

        statusHandler?("DISCOVERING LIBRARIES...")
        let parentIDs = await fetchMusicParentIDs(link: link, token: token)
        let parentIDsToQuery: [String?] = parentIDs.isEmpty ? [nil] : parentIDs.map { Optional($0) }

        statusHandler?("FETCHING TRACKS...")

        if let lastSyncDate = lastSyncDate, !existingTracks.isEmpty {
            do {
                return try await fetchIncrementalTracks(
                    for: link,
                    token: token,
                    existingTracks: existingTracks,
                    lastSyncDate: lastSyncDate,
                    parentIDs: parentIDsToQuery,
                    progressHandler: progressHandler
                )
            } catch {
                AppLogger.library.warning("Incremental Jellyfin sync failed, falling back to full sync: \(error.localizedDescription)")
            }
        }

        return try await fetchFullTracks(
            for: link,
            token: token,
            existingTracks: existingTracks,
            parentIDs: parentIDsToQuery,
            progressHandler: progressHandler
        )
    }

    // MARK: - Catalog (sort names)

    /// Album-artist and album sort names exactly as Jellyfin sorts them (Album Artists view + albums).
    nonisolated public func fetchCatalog(for link: ServerSourceLink, token: String) async throws -> ServerCatalog {
        let parentIDs = await fetchMusicParentIDs(link: link, token: token)
        let parents: [String?] = parentIDs.isEmpty ? [nil] : parentIDs.map { Optional($0) }
        var catalog = ServerCatalog()
        for parent in parents {
            for item in try await fetchSortItems(link: link, token: token, path: "Artists/AlbumArtists", parentID: parent, extra: [
                URLQueryItem(name: "UserId", value: link.userId)
            ]) {
                catalog.addArtist(name: item.name, sortName: item.sortName)
            }
            for item in try await fetchSortItems(link: link, token: token, path: "Users/\(link.userId)/Items", parentID: parent, extra: [
                URLQueryItem(name: "IncludeItemTypes", value: "MusicAlbum"),
                URLQueryItem(name: "Recursive", value: "true")
            ]) {
                catalog.addAlbum(key: item.id, title: item.name, sortName: item.sortName)
            }
        }
        return catalog
    }

    nonisolated private func fetchSortItems(
        link: ServerSourceLink,
        token: String,
        path: String,
        parentID: String?,
        extra: [URLQueryItem]
    ) async throws -> [JellyfinSortItemsResponse.Item] {
        var all: [JellyfinSortItemsResponse.Item] = []
        var startIndex = 0
        let limit = 5_000
        while true {
            try Task.checkCancellation()
            var components = URLComponents(url: link.serverURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)
            var queryItems = extra + [
                URLQueryItem(name: "Fields", value: "SortName"),
                URLQueryItem(name: "EnableImages", value: "false"),
                URLQueryItem(name: "EnableUserData", value: "false"),
                URLQueryItem(name: "EnableTotalRecordCount", value: "false"),
                URLQueryItem(name: "Limit", value: String(limit)),
                URLQueryItem(name: "StartIndex", value: String(startIndex))
            ]
            if let parentID, !parentID.isEmpty {
                queryItems.append(URLQueryItem(name: "ParentId", value: parentID))
            }
            components?.queryItems = queryItems
            guard let url = components?.url else { throw JellyfinClientError.invalidURL }
            var request = URLRequest(url: url)
            request.setValue(JellyfinClient.shared.authHeader(token: token), forHTTPHeaderField: "Authorization")
            request.timeoutInterval = 45
            let data = try await Self.performRequest(request, session: session)
            let page = try JSONDecoder().decode(JellyfinSortItemsResponse.self, from: data).items ?? []
            all += page
            if page.count < limit { break }
            startIndex += page.count
        }
        return all
    }

    // MARK: - Parent ID Discovery

    nonisolated private func fetchMusicParentIDs(link: ServerSourceLink, token: String) async -> [String] {
        // 1. Try GET /UserViews?userId={userId}
        var components = URLComponents(url: link.serverURL.appendingPathComponent("UserViews"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "userId", value: link.userId)]
        if let url = components?.url {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue(JellyfinClient.shared.authHeader(token: token), forHTTPHeaderField: "Authorization")
            request.timeoutInterval = 20
            ServerRequestLog.log(request, caller: "jellyfinSync")
            if let (data, response) = try? await session.data(for: request),
               let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let views = try? JSONDecoder().decode(JellyfinViewsResponse.self, from: data),
               let items = views.items {
                let musicIDs = Self.filterMusicViewIDs(from: items)
                if !musicIDs.isEmpty {
                    return musicIDs
                }
            }
        }

        // 2. Fallback to GET /Users/{userId}/Views
        let fallbackURL = link.serverURL.appendingPathComponent("Users/\(link.userId)/Views")
        var fallbackReq = URLRequest(url: fallbackURL)
        fallbackReq.httpMethod = "GET"
        fallbackReq.setValue(JellyfinClient.shared.authHeader(token: token), forHTTPHeaderField: "Authorization")
        fallbackReq.timeoutInterval = 20
        ServerRequestLog.log(fallbackReq, caller: "jellyfinSync")
        if let (data, response) = try? await session.data(for: fallbackReq),
           let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
           let views = try? JSONDecoder().decode(JellyfinViewsResponse.self, from: data),
           let items = views.items {
            let musicIDs = Self.filterMusicViewIDs(from: items)
            if !musicIDs.isEmpty {
                return musicIDs
            }
        }

        return []
    }

    nonisolated private static func filterMusicViewIDs(from items: [JellyfinViewItem]) -> [String] {
        let musicIDs = items.filter { item in
            guard let type = item.collectionType?.lowercased() else { return false }
            return type == "music" || type == "audio"
        }.map { $0.id }
        if !musicIDs.isEmpty {
            return musicIDs
        }
        // If no explicit music library found, include mixed libraries or libraries without video-only types
        let nonVideoIDs = items.filter { item in
            guard let type = item.collectionType?.lowercased() else { return true }
            return !["movies", "tvshows", "boxsets", "livetv"].contains(type)
        }.map { $0.id }
        return nonVideoIDs
    }

    // MARK: - Incremental Sync Pipeline

    nonisolated private func fetchIncrementalTracks(
        for link: ServerSourceLink,
        token: String,
        existingTracks: [Track],
        lastSyncDate: Date,
        parentIDs: [String?],
        progressHandler: ((Int, Int) -> Void)?
    ) async throws -> [Track] {
        // 1. Fast ID pass to detect deleted tracks
        var allServerIDs = Set<String>()
        for parentID in parentIDs {
            let ids = try await fetchAllAudioItemIDs(link: link, token: token, parentID: parentID)
            allServerIDs.formUnion(ids)
        }

        let validServerTrackIDs = Set(allServerIDs.map { TrackIdentity.serverTrackID(sourceID: link.id, kind: link.kind, itemID: $0) })
        var survivingTracksMap: [UUID: Track] = [:]
        for track in existingTracks {
            if validServerTrackIDs.contains(track.id) {
                survivingTracksMap[track.id] = track
            }
        }

        // 2. Fetch tracks added or updated since lastSyncDate (with 10-second skew buffer)
        let adjustedDate = lastSyncDate.addingTimeInterval(-10)
        let minDateStr = Self.iso8601Standard.string(from: adjustedDate)

        var changedItemsMap: [String: JellyfinAudioItem] = [:]
        for parentID in parentIDs {
            let items = try await fetchAudioItems(
                link: link,
                token: token,
                parentID: parentID,
                minDateLastSaved: minDateStr,
                progressHandler: progressHandler
            )
            for item in items {
                changedItemsMap[item.id] = item
            }
        }

        if changedItemsMap.isEmpty {
            progressHandler?(survivingTracksMap.count, survivingTracksMap.count)
            return Array(survivingTracksMap.values)
        }

        let changedPaths = changedItemsMap.values.compactMap { $0.path }
        let commonPrefix = findCommonPathPrefix(paths: changedPaths)
        let libraryRoots = JellyfinLibraryRoots.roots(for: link.id)

        for item in changedItemsMap.values {
            if let track = mapItemToTrack(
                item: item,
                link: link,
                token: token,
                commonPrefix: commonPrefix,
                libraryRoots: libraryRoots,
                existingTracksByID: survivingTracksMap
            ) {
                survivingTracksMap[track.id] = track
            }
        }

        // prefetchAlbumArtworks removed: artwork loads lazily per row
        progressHandler?(survivingTracksMap.count, survivingTracksMap.count)
        return Array(survivingTracksMap.values)
    }

    // MARK: - Full Sync Pipeline

    nonisolated private func fetchFullTracks(
        for link: ServerSourceLink,
        token: String,
        existingTracks: [Track],
        parentIDs: [String?],
        progressHandler: ((Int, Int) -> Void)?
    ) async throws -> [Track] {
        var allItemsMap: [String: JellyfinAudioItem] = [:]
        var seenPaths = Set<String>()
        var libraryRoots: [String] = []
        for parentID in parentIDs {
            let items = try await fetchAudioItems(
                link: link,
                token: token,
                parentID: parentID,
                minDateLastSaved: nil,
                progressHandler: progressHandler
            )
            for item in items {
                if let p = item.path, !p.isEmpty {
                    if !seenPaths.insert(p.lowercased()).inserted {
                        continue
                    }
                }
                allItemsMap[item.id] = item
            }
            // Library root = common folder of every track in this music library
            let root = findCommonPathPrefix(paths: items.compactMap { $0.path })
            if !root.isEmpty { libraryRoots.append(root) }
        }
        if !libraryRoots.isEmpty {
            JellyfinLibraryRoots.setRoots(libraryRoots, for: link.id)
        }

        let rawPaths = allItemsMap.values.compactMap { $0.path }
        let commonPrefix = findCommonPathPrefix(paths: rawPaths)
        let existingTracksByID = Dictionary(existingTracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var resultTracks: [Track] = []
        resultTracks.reserveCapacity(allItemsMap.count)
        for item in allItemsMap.values {
            if let track = mapItemToTrack(
                item: item,
                link: link,
                token: token,
                commonPrefix: commonPrefix,
                libraryRoots: libraryRoots,
                existingTracksByID: existingTracksByID
            ) {
                resultTracks.append(track)
            }
        }

        // prefetchAlbumArtworks removed: artwork loads lazily per row
        return resultTracks
    }

    // MARK: - Parallel Paged Items Fetching

    nonisolated private func fetchAudioItems(
        link: ServerSourceLink,
        token: String,
        parentID: String?,
        minDateLastSaved: String?,
        progressHandler: ((Int, Int) -> Void)?
    ) async throws -> [JellyfinAudioItem] {
        let firstPageLimit = 100
        let pageLimit = 1000

        // Fetch first page to obtain items and total count quickly
        let firstPage = try await fetchItemsPage(
            link: link,
            token: token,
            parentID: parentID,
            startIndex: 0,
            limit: firstPageLimit,
            isFirstPage: true,
            minDateLastSaved: minDateLastSaved
        )

        let firstItems = firstPage.items ?? []
        let totalRecordCount = firstPage.totalRecordCount ?? firstItems.count

        var itemsMap: [String: JellyfinAudioItem] = [:]
        itemsMap.reserveCapacity(totalRecordCount)
        for item in firstItems {
            itemsMap[item.id] = item
        }

        // Immediately update progress so UI never sits at 0%
        progressHandler?(itemsMap.count, totalRecordCount)

        guard totalRecordCount > firstPageLimit else {
            return Array(itemsMap.values)
        }

        let remainingIndices = Array(stride(from: firstPageLimit, to: totalRecordCount, by: pageLimit))
        let maxConcurrent = 4
        var indexIterator = remainingIndices.makeIterator()
        var lastProgressDate = Date()

        try await withThrowingTaskGroup(of: [JellyfinAudioItem].self) { group in
            for _ in 0..<maxConcurrent {
                if let nextIndex = indexIterator.next() {
                    group.addTask {
                        let page = try await self.fetchItemsPage(
                            link: link,
                            token: token,
                            parentID: parentID,
                            startIndex: nextIndex,
                            limit: pageLimit,
                            isFirstPage: false,
                            minDateLastSaved: minDateLastSaved
                        )
                        return page.items ?? []
                    }
                }
            }

            while let pageItems = try await group.next() {
                for item in pageItems {
                    itemsMap[item.id] = item
                }

                let currentCount = itemsMap.count
                let now = Date()
                if now.timeIntervalSince(lastProgressDate) >= 0.25 || currentCount >= totalRecordCount {
                    lastProgressDate = now
                    progressHandler?(currentCount, totalRecordCount)
                }

                if let nextIndex = indexIterator.next() {
                    group.addTask {
                        let page = try await self.fetchItemsPage(
                            link: link,
                            token: token,
                            parentID: parentID,
                            startIndex: nextIndex,
                            limit: pageLimit,
                            isFirstPage: false,
                            minDateLastSaved: minDateLastSaved
                        )
                        return page.items ?? []
                    }
                }
            }
        }

        progressHandler?(itemsMap.count, totalRecordCount)
        return Array(itemsMap.values)
    }

    nonisolated private func fetchItemsPage(
        link: ServerSourceLink,
        token: String,
        parentID: String?,
        startIndex: Int,
        limit: Int,
        isFirstPage: Bool,
        minDateLastSaved: String?
    ) async throws -> JellyfinItemsResponse {
        let endpoint = link.serverURL.appendingPathComponent("Users/\(link.userId)/Items")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        var queryItems = [
            URLQueryItem(name: "IncludeItemTypes", value: "Audio"),
            URLQueryItem(name: "Recursive", value: "true"),
            URLQueryItem(name: "SortBy", value: "SortName,Id"),
            URLQueryItem(name: "EnableUserData", value: "false"),
            URLQueryItem(name: "EnableImages", value: "true"),
            URLQueryItem(name: "EnableImageTypes", value: "Primary"),
            URLQueryItem(name: "Fields", value: "Path,DateCreated,AlbumId,AlbumPrimaryImageTag,ImageTags,Genres,MediaSources,MediaStreams,AlbumArtists"),
            URLQueryItem(name: "Limit", value: String(limit)),
            URLQueryItem(name: "StartIndex", value: String(startIndex)),
            URLQueryItem(name: "EnableTotalRecordCount", value: isFirstPage ? "true" : "false")
        ]
        if let parentID = parentID, !parentID.isEmpty {
            queryItems.append(URLQueryItem(name: "ParentId", value: parentID))
        }
        if let minDateLastSaved = minDateLastSaved, !minDateLastSaved.isEmpty {
            queryItems.append(URLQueryItem(name: "MinDateLastSaved", value: minDateLastSaved))
        }
        components?.queryItems = queryItems

        guard let url = components?.url else {
            throw JellyfinClientError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(JellyfinClient.shared.authHeader(token: token), forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 45

        let data = try await Self.performRequest(request, session: session)
        return try JSONDecoder().decode(JellyfinItemsResponse.self, from: data)
    }

    // MARK: - Fast ID Enumeration for Deletion Detection

    nonisolated private func fetchAllAudioItemIDs(
        link: ServerSourceLink,
        token: String,
        parentID: String?
    ) async throws -> Set<String> {
        var validIDs = Set<String>()
        var startIndex = 0
        let limit = 10_000
        let decoder = JSONDecoder()

        while true {
            let endpoint = link.serverURL.appendingPathComponent("Users/\(link.userId)/Items")
            var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
            var queryItems = [
                URLQueryItem(name: "IncludeItemTypes", value: "Audio"),
                URLQueryItem(name: "Recursive", value: "true"),
                URLQueryItem(name: "EnableImages", value: "false"),
                URLQueryItem(name: "EnableUserData", value: "false"),
                URLQueryItem(name: "EnableTotalRecordCount", value: "false"),
                URLQueryItem(name: "Fields", value: ""),
                URLQueryItem(name: "Limit", value: String(limit)),
                URLQueryItem(name: "StartIndex", value: String(startIndex))
            ]
            if let parentID = parentID, !parentID.isEmpty {
                queryItems.append(URLQueryItem(name: "ParentId", value: parentID))
            }
            components?.queryItems = queryItems

            guard let url = components?.url else { break }

            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue(JellyfinClient.shared.authHeader(token: token), forHTTPHeaderField: "Authorization")
            request.timeoutInterval = 45

            let data = try await Self.performRequest(request, session: session)
            let idResponse = try decoder.decode(JellyfinIdOnlyResponse.self, from: data)
            guard let items = idResponse.items, !items.isEmpty else { break }
            for item in items {
                validIDs.insert(item.id)
            }
            if items.count < limit {
                break
            }
            startIndex += items.count
        }

        return validIDs
    }

    /// Executes a Jellyfin API request through the shared retry/backoff policy and maps failures to Jellyfin errors.
    nonisolated private static func performRequest(_ request: URLRequest, session: URLSession) async throws -> Data {
        do {
            return try await ServerHTTPClient.data(for: request, session: session).0
        } catch ServerHTTPError.status(let code) {
            throw JellyfinClient.mapHTTPStatusError(code)
        } catch let error as JellyfinClientError {
            throw error
        } catch {
            throw JellyfinClient.mapNetworkError(error)
        }
    }

    // MARK: - Track Mapping & Helpers

    nonisolated private func mapItemToTrack(
        item: JellyfinAudioItem,
        link: ServerSourceLink,
        token: String,
        commonPrefix: String,
        libraryRoots: [String] = [],
        existingTracksByID: [UUID: Track]
    ) -> Track? {
        ServerSessionCache.shared.register(serverLink: link, token: token)

        let name = item.name ?? "Unknown Title"
        let artist: String
        if let artList = item.artists, !artList.isEmpty {
            artist = artList.joined(separator: ", ")
        } else {
            artist = item.albumArtist ?? "Unknown Artist"
        }
        let album = item.album ?? "Unknown Album"
        // Album artists exactly as Jellyfin's Album Artists view lists them.
        let albumArtistPairs = (item.albumArtists ?? []).filter { !($0.name ?? "").isEmpty }
        let albumArtistNames = albumArtistPairs.compactMap(\.name)
        let albumArtist: String? = albumArtistNames.isEmpty ? item.albumArtist : albumArtistNames.joined(separator: ", ")
        let artistEntityPairs = (item.artistItems ?? []).filter { !($0.name ?? "").isEmpty }
        let artistEntityNames = artistEntityPairs.compactMap(\.name)
        let genre = item.genres?.first
        let year: Int? = {
            if let y = item.productionYear, y > 0 { return y }
            if let raw = item.premiereDate?.prefix(4), raw.count == 4, let y = Int(raw), y >= 1000 { return y }
            return nil
        }()
        let trackNumber = item.indexNumber
        let discNumber = item.parentIndexNumber

        var duration: TimeInterval = 0
        if let ticks = item.runTimeTicks {
            duration = ticks / 10_000_000.0
        }

        // Canonical, token-free item URL used only as a persistent identifier. Actual stream/download/transcode
        // URLs are always built at request time by JellyfinProvider.mediaRequest (TranscodePolicy decides).
        var streamComponents = URLComponents(url: link.serverURL.appendingPathComponent("Audio/\(item.id)/stream"), resolvingAgainstBaseURL: false)
        streamComponents?.queryItems = [URLQueryItem(name: "static", value: "true")]

        guard let finalStreamURL = streamComponents?.url else { return nil }

        // Construct AudioFileInfo if media source specifications are present
        var fileInfo: AudioFileInfo? = nil
        let mediaSource = item.mediaSources?.first
        let audioStream = mediaSource?.mediaStreams?.first(where: { $0.type?.lowercased() == "audio" }) ?? mediaSource?.mediaStreams?.first
        // Jellyfin reports demuxer lists as containers (e.g. "mov,mp4,m4a,3gp,3g2,mj2"); prefer the real file extension.
        let pathExt = (item.path.map { ($0 as NSString).pathExtension } ?? "").lowercased()
        let rawContainer = (item.container ?? mediaSource?.container ?? "").lowercased()
        let ext: String = !pathExt.isEmpty
            ? pathExt
            : (rawContainer.split(separator: ",").first.map(String.init) ?? "mp3")
        let sRate = Double(audioStream?.sampleRate ?? 44100)
        let chCount = audioStream?.channels ?? 2
        let bRate = Double(audioStream?.bitRate ?? mediaSource?.bitRate ?? 0)
        let codecDesc = audioStream?.codec?.uppercased() ?? ext.uppercased()
        let fSize = mediaSource?.size ?? 0

        fileInfo = AudioFileInfo(
            filePath: finalStreamURL.absoluteString,
            fileName: "\(name).\(ext)",
            fileExtension: ext,
            fileSizeBytes: fSize,
            sampleRate: sRate,
            channelCount: chCount,
            bitRate: bRate,
            formatDescription: codecDesc,
            durationSeconds: duration
        )

        var relativePath: String?
        if let rawPath = item.path, !rawPath.isEmpty {
            if let rel = JellyfinLibraryRoots.relativePath(for: rawPath, roots: libraryRoots) {
                // Case-preserving library-relative path (drives folder organization)
                relativePath = rel
            } else if !commonPrefix.isEmpty && rawPath.hasPrefix(commonPrefix) {
                var stripped = String(rawPath.dropFirst(commonPrefix.count))
                while stripped.hasPrefix("/") {
                    stripped.removeFirst()
                }
                relativePath = TrackIdentity.normalizeRelativePath(stripped)
            } else {
                let filename = (rawPath as NSString).lastPathComponent
                relativePath = TrackIdentity.normalizeRelativePath("\(artist)/\(album)/\(filename)")
            }
        } else {
            relativePath = TrackIdentity.normalizeRelativePath("\(artist)/\(album)/\(name).mp3")
        }

        let trackID = TrackIdentity.serverTrackID(sourceID: link.id, kind: link.kind, itemID: item.id)
        let existingTrack = existingTracksByID[trackID]
        let parsedDate = Self.parseDateCreated(item.dateCreated)
        let finalDateAdded = existingTrack?.dateAdded ?? parsedDate ?? Date()
        let lyrics = existingTrack?.lyrics
        let isAlternate = existingTrack?.isAlternate

        let tagSnap = TagSnapshot(
            title: name,
            artist: artist,
            album: album,
            albumArtist: albumArtist,
            year: year,
            trackNumber: trackNumber,
            discNumber: discNumber
        )

        let artworkKey: String
        if let albId = item.albumId, !albId.isEmpty {
            artworkKey = "jf_album_\(albId)"
        } else {
            artworkKey = ArtworkCacheService.albumArtworkKey(artist: artist, album: album)
        }
        let primaryItemID = item.albumId ?? item.id
        let fallbackItemID: String? = (item.albumId != nil && item.albumId != item.id) ? item.id : nil
        let imageVersion = item.albumPrimaryImageTag ?? item.imageTags?["Primary"]
        if !ServerArtworkRegistry.shared.hasEndpoint(for: artworkKey) {
            ServerArtworkRegistry.shared.register(
                key: artworkKey,
                link: link,
                imageId: primaryItemID,
                fallbackImageId: fallbackItemID,
                version: imageVersion
            )
        }

        let credits = ServerCredits(
            albumArtists: albumArtistNames.isEmpty ? [item.albumArtist].compactMap { $0 } : albumArtistNames,
            artists: artistEntityNames.isEmpty ? (item.artists ?? []) : artistEntityNames,
            artistsAreEntities: true,
            bitDepth: audioStream?.bitDepth,
            imageVersion: imageVersion,
            albumArtistIDs: albumArtistPairs.isEmpty ? nil : albumArtistPairs.map(\.id),
            artistIDs: artistEntityPairs.isEmpty ? nil : artistEntityPairs.map(\.id)
        )

        return Track(
            id: trackID,
            title: name,
            artist: artist,
            album: album,
            albumArtist: albumArtist,
            genre: genre,
            year: year,
            trackNumber: trackNumber,
            discNumber: discNumber,
            duration: duration,
            url: finalStreamURL,
            artworkKey: artworkKey,
            dateAdded: finalDateAdded,
            fileInfo: fileInfo,
            lyrics: lyrics,
            isAlternate: isAlternate,
            folderID: link.id,
            relativePath: relativePath,
            metadataSource: .server,
            tagSnapshot: tagSnap,
            jellyfinItemId: item.id,
            jellyfinAlbumId: item.albumId,
            serverCredits: credits
        )
    }

    nonisolated private static func parseDateCreated(_ dateStr: String?) -> Date? {
        guard let dateStr = dateStr, !dateStr.isEmpty else { return nil }
        if let date = iso8601WithFractional.date(from: dateStr) {
            return date
        }
        return iso8601Standard.date(from: dateStr)
    }

    nonisolated private func findCommonPathPrefix(paths: [String]) -> String {
        guard let first = paths.first else { return "" }
        if paths.count == 1 {
            return (first as NSString).deletingLastPathComponent
        }
        var currentPrefix = (first as NSString).deletingLastPathComponent
        for path in paths.dropFirst() {
            while !currentPrefix.isEmpty && !path.hasPrefix(currentPrefix) {
                let nextPrefix = (currentPrefix as NSString).deletingLastPathComponent
                if nextPrefix == currentPrefix {
                    currentPrefix = ""
                    break
                }
                currentPrefix = nextPrefix
            }
            if currentPrefix.isEmpty {
                break
            }
        }
        guard currentPrefix.count > 1 else { return "" }
        return currentPrefix
    }

    nonisolated private func prefetchAlbumArtworks(
        items: [JellyfinAudioItem],
        link: ServerSourceLink,
        token: String
    ) {
        // No-op: Artwork is fetched lazily on-demand when rendered by UI rows.
    }
}
