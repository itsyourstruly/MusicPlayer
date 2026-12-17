import Foundation

/// Builds media-server albums and artists exactly as each server organizes them (server album identity,
/// server album-artist credits, server "appears on" credits) and merges them with the local library:
/// the same artist across sources becomes one artist, the same album (same album artists + title) one album.
/// Nothing is hidden here; duplicate-copy hiding happens in `LibraryViewBuilder` for the current source selection.
nonisolated enum ServerLibraryGrouper {

    struct Output {
        let albums: [Album]
        let artists: [Artist]
        let lookup: [String: Artist]
    }

    /// One album as one server presents it.
    private struct Unit {
        let sourceKey: String
        let serverAlbumID: String
        let title: String
        let displayArtist: String
        var artistKeys: [String] = []
        var artistNames: [String: String] = [:]
        var entityCandidates: [String: String] = [:]
        /// Album-artist name key -> source-scoped server artist id ("source:id"), when the server sent one.
        var artistIDs: [String: String] = [:]
        /// Track-artist entity name key -> source-scoped server artist id.
        var entityIDs: [String: String] = [:]
        var tracks: [Track] = []
    }

    /// Albums that share a merge key (one optional local album plus server units from distinct sources).
    private struct Group {
        let mergeKey: String
        var local: Album?
        var localKeys: [String] = []
        var localNames: [String: String] = [:]
        var units: [Unit] = []
        var sources: Set<String> = []
    }

    private struct ArtistAccumulator {
        var name: String
        /// True once the name comes from a server artist entity (server spelling wins over local variants).
        var hasServerName = false
        var base: Artist?
        var albums: [Album]
        var albumIndexByID: [String: Int]
        var tracks: [Track]
        var trackIDs: Set<UUID>?
        var changed: Bool

        init(base: Artist) {
            name = base.name
            self.base = base
            albums = base.albums
            albumIndexByID = Dictionary(base.albums.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
            tracks = base.tracks
            trackIDs = nil
            changed = false
        }

        init(name: String) {
            self.name = name
            base = nil
            albums = []
            albumIndexByID = [:]
            tracks = []
            trackIDs = []
            changed = true
        }

        mutating func add(album: Album) {
            if let idx = albumIndexByID[album.id] {
                albums[idx] = album
            } else {
                albumIndexByID[album.id] = albums.count
                albums.append(album)
            }
            changed = true
        }

        mutating func add(tracks newTracks: [Track]) {
            if trackIDs == nil { trackIDs = Set(tracks.map(\.id)) }
            for track in newTracks where trackIDs!.insert(track.id).inserted {
                tracks.append(track)
                changed = true
            }
        }
    }

    private static func firstPositiveYear(_ years: Int?...) -> Int? {
        for y in years {
            if let y, y > 0 { return y }
        }
        return nil
    }

    /// Bucket key for consolidating same-server split units: folds punctuation and explicit/clean tags without merging distinct editions.
    private static func splitUnitTitleKey(_ rawTitle: String) -> String {
        let stripped = rawTitle
            .replacingOccurrences(of: #"\s*[\(\[]\s*(?:explicit|clean)\s*[\)\]]"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let norm = FuzzyMatcher.normalize(stripped)
        return norm.isEmpty ? ServerCredits.nameKey(rawTitle) : norm
    }

    private static func trackArtistKeys(of track: Track) -> Set<String> {
        let parsed = ArtistParser.parseArtists(from: track.artist).map { ArtistParser.canonicalArtistKey($0) }
        return Set(parsed.filter { !$0.isEmpty && $0 != "unknown artist" && $0 != "various artists" })
    }

    private static func isExactTrackMatch(_ lhs: Track, _ rhs: Track) -> Bool {
        let normL = FuzzyMatcher.normalize(ArtistParser.parseTitleFeaturedCredit(lhs.title).baseTitle)
        let normR = FuzzyMatcher.normalize(ArtistParser.parseTitleFeaturedCredit(rhs.title).baseTitle)
        guard !normL.isEmpty, normL == normR else { return false }
        guard DiscographyClassifier.isAlternateTrack(lhs) == DiscographyClassifier.isAlternateTrack(rhs) else { return false }
        if lhs.duration > 0 && rhs.duration > 0 && abs(lhs.duration - rhs.duration) > 5.0 { return false }
        let artistsL = trackArtistKeys(of: lhs)
        let artistsR = trackArtistKeys(of: rhs)
        if !artistsL.isEmpty && !artistsR.isEmpty && artistsL.isDisjoint(with: artistsR) { return false }
        return true
    }

    private static func mergeUnit(_ targetIdx: Int, _ candidate: Unit, into units: inout [Unit]) {
        if units[targetIdx].artistKeys.isEmpty {
            for k in candidate.artistKeys where units[targetIdx].artistNames[k] == nil {
                units[targetIdx].artistNames[k] = candidate.artistNames[k]
                units[targetIdx].artistKeys.append(k)
            }
            for (k, id) in candidate.artistIDs where units[targetIdx].artistIDs[k] == nil {
                units[targetIdx].artistIDs[k] = id
            }
        }
        for (k, name) in candidate.entityCandidates where units[targetIdx].entityCandidates[k] == nil {
            units[targetIdx].entityCandidates[k] = name
        }
        for (k, id) in candidate.entityIDs where units[targetIdx].entityIDs[k] == nil {
            units[targetIdx].entityIDs[k] = id
        }
        units[targetIdx].tracks.append(contentsOf: candidate.tracks)
    }

    static func sourceKey(of track: Track) -> String {
        track.folderID?.uuidString ?? "local"
    }

    /// Server artist ids are only unique within one server, so they are scoped by source.
    private static func scopedArtistID(_ id: String?, source: String) -> String? {
        guard let id, !id.isEmpty else { return nil }
        return source + ":" + id
    }

    private static func unitCandidateArtistKeys(_ unit: Unit) -> Set<String> {
        var result = Set<String>()
        for k in unit.artistKeys where !k.isEmpty && k != "unknown artist" && k != "various artists" {
            result.insert(k)
        }
        for k in unit.entityCandidates.keys where !k.isEmpty && k != "unknown artist" && k != "various artists" {
            result.insert(k)
        }
        for part in ArtistParser.parseArtists(from: unit.displayArtist) {
            let k = ServerCredits.nameKey(part)
            if !k.isEmpty && k != "unknown artist" && k != "various artists" {
                result.insert(k)
            }
        }
        if result.isEmpty {
            let fallback = ServerCredits.nameKey(unit.displayArtist)
            if !fallback.isEmpty { result.insert(fallback) }
        }
        return result
    }

    private static func mergeKey(artistKeys: [String], title: String) -> String {
        artistKeys.sorted().joined(separator: "\u{1F}") + "||" + ServerCredits.nameKey(title)
    }

    /// Splits a raw album-artist credit into individual co-lead artist names unless protected by a user `joinedArtists` rule
    /// or `ArtistParser` compound-artist exceptions (so collaborative releases credit every co-lead artist).
    private static func splitAlbumArtistNames(_ rawName: String, joinedArtists: [String]) -> [String] {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if !joinedArtists.isEmpty {
            let rawCanonical = ArtistParser.canonicalArtistKey(trimmed)
            let rawParts = ArtistParser.parseArtists(from: trimmed).map { ArtistParser.canonicalArtistKey($0) }
            for joined in joinedArtists {
                if rawCanonical == ArtistParser.canonicalArtistKey(joined) {
                    return [joined]
                }
                let joinedParts = ArtistParser.parseArtists(from: joined).map { ArtistParser.canonicalArtistKey($0) }
                if joinedParts.count > 1 && Set(joinedParts) == Set(rawParts) {
                    return [joined]
                }
            }
        }
        let parsed = ArtistParser.parseArtists(from: trimmed)
        return parsed.isEmpty ? [trimmed] : parsed
    }

    private static func expandedAlbumArtistRefs(
        _ refs: [(id: String?, name: String)],
        joinedArtists: [String]
    ) -> [(id: String?, name: String)] {
        var expanded: [(id: String?, name: String)] = []
        expanded.reserveCapacity(refs.count)
        for ref in refs {
            let parts = splitAlbumArtistNames(ref.name, joinedArtists: joinedArtists)
            if parts.count > 1 {
                // Combined strings represent multiple distinct artists, so do not propagate one server ID across all of them.
                for part in parts {
                    expanded.append((id: nil, name: part))
                }
            } else {
                expanded.append((id: ref.id, name: parts.first ?? ref.name))
            }
        }
        return expanded
    }

    static func merge(
        localAlbums: [Album],
        localArtists: [Artist],
        localLookup: [String: Artist],
        serverTracks: [Track],
        serverOrder: [UUID],
        joinedArtists: [String]
    ) -> Output {
        guard !serverTracks.isEmpty else {
            return Output(albums: localAlbums, artists: localArtists, lookup: localLookup)
        }
        let catalogs = ServerCatalogStore.shared.snapshot()
        let orderedCatalogs: [ServerCatalog] = serverOrder.compactMap { catalogs[$0] }
            + catalogs.filter { !serverOrder.contains($0.key) }.sorted { $0.key.uuidString < $1.key.uuidString }.map(\.value)
        let orderIndex = Dictionary(serverOrder.enumerated().map { ($1.uuidString, $0) }, uniquingKeysWith: { first, _ in first })

        // 1. Server album units: the server's album identity (album id), split only where the user edited album/album artist.
        var unitIndexByKey: [String: Int] = [:]
        var units: [Unit] = []
        for track in serverTracks {
            let source = sourceKey(of: track)
            let titleKey = ServerCredits.nameKey(track.album)
            let albumArtistNames = track.serverAlbumArtistNames
            var albumKey: String
            if let albumID = track.jellyfinAlbumId, !albumID.isEmpty {
                albumKey = albumID
                if let snapshot = track.tagSnapshot, ServerCredits.nameKey(snapshot.album) != titleKey {
                    albumKey += "|t:" + titleKey
                }
                if track.hasEditedServerAlbumArtist {
                    albumKey += "|a:" + albumArtistNames.map(ServerCredits.nameKey).joined(separator: ",")
                }
            } else {
                albumKey = "t:" + titleKey + "|a:" + albumArtistNames.map(ServerCredits.nameKey).joined(separator: ",")
            }
            let key = source + "#" + albumKey

            let index: Int
            if let existing = unitIndexByKey[key] {
                index = existing
            } else {
                let trimmedTitle = track.album.trimmingCharacters(in: .whitespacesAndNewlines)
                let explicitAlbumArtist = track.albumArtist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let display = !explicitAlbumArtist.isEmpty
                    ? explicitAlbumArtist
                    : (albumArtistNames.isEmpty ? track.artist : albumArtistNames.joined(separator: ", "))
                index = units.count
                unitIndexByKey[key] = index
                units.append(Unit(
                    sourceKey: source,
                    serverAlbumID: albumKey,
                    title: trimmedTitle.isEmpty ? "Unknown Album" : trimmedTitle,
                    displayArtist: display.isEmpty ? "Unknown Artist" : display
                ))
            }
            for ref in expandedAlbumArtistRefs(track.serverAlbumArtistRefs, joinedArtists: joinedArtists) {
                let k = ServerCredits.nameKey(ref.name)
                guard !k.isEmpty else { continue }
                if units[index].artistIDs[k] == nil, let id = scopedArtistID(ref.id, source: source) {
                    units[index].artistIDs[k] = id
                }
                guard units[index].artistNames[k] == nil else { continue }
                units[index].artistNames[k] = ref.name
                units[index].artistKeys.append(k)
            }
            for ref in track.serverArtistEntityRefs {
                let k = ServerCredits.nameKey(ref.name)
                guard !k.isEmpty else { continue }
                if units[index].entityCandidates[k] == nil { units[index].entityCandidates[k] = ref.name }
                if units[index].entityIDs[k] == nil, let id = scopedArtistID(ref.id, source: source) {
                    units[index].entityIDs[k] = id
                }
            }
            units[index].tracks.append(track)
        }
        // Fallback to album display artist only when the server omitted structured album-artist refs.
        for i in units.indices where units[i].artistKeys.isEmpty {
            let candidates = splitAlbumArtistNames(units[i].displayArtist, joinedArtists: joinedArtists)
            for name in candidates {
                let k = ServerCredits.nameKey(name)
                guard !k.isEmpty, k != "unknown artist", units[i].artistNames[k] == nil else { continue }
                units[i].artistNames[k] = name
                units[i].artistKeys.append(k)
            }
        }
        units.sort { lhs, rhs in
            let lo = orderIndex[lhs.sourceKey] ?? Int.max
            let ro = orderIndex[rhs.sourceKey] ?? Int.max
            if lo != ro { return lo < ro }
            if lhs.sourceKey != rhs.sourceKey { return lhs.sourceKey < rhs.sourceKey }
            return lhs.serverAlbumID < rhs.serverAlbumID
        }

        // 1b. Consolidate same-server split units that belong to the same album
        // (e.g. a server assigned separate albumIDs to tracks of the same album, or a track lacked albumArtist).
        if units.count > 1 {
            var bucketsBySourceAndTitle: [String: [Int]] = [:]
            bucketsBySourceAndTitle.reserveCapacity(units.count)
            for (idx, u) in units.enumerated() {
                let tKey = Self.splitUnitTitleKey(u.title)
                guard !tKey.isEmpty, tKey != "unknown album",
                      !u.serverAlbumID.contains("|t:"), !u.serverAlbumID.contains("|a:") else { continue }
                bucketsBySourceAndTitle["\(u.sourceKey)|\(tKey)", default: []].append(idx)
            }
            var absorbed = Set<Int>()
            for (_, indices) in bucketsBySourceAndTitle where indices.count > 1 {
                let sortedIndices = indices.sorted {
                    if units[$0].tracks.count != units[$1].tracks.count {
                        return units[$0].tracks.count > units[$1].tracks.count
                    }
                    return $0 < $1
                }
                var primaryIndices: [Int] = []
                for idx in sortedIndices {
                    let candidate = units[idx]
                    let candYear = candidate.tracks.compactMap(\.year).first(where: { $0 > 0 })
                    let candArtists = Self.unitCandidateArtistKeys(candidate)
                    if let targetIdx = primaryIndices.first(where: { pIdx in
                        let primary = units[pIdx]
                        let primYear = primary.tracks.compactMap(\.year).first(where: { $0 > 0 })
                        let sameAlbumArtists = !primary.artistKeys.isEmpty && primary.artistKeys == candidate.artistKeys
                        // Merge single-track splits of the same album even when the track carries a differing year or guest credit.
                        if let y1 = primYear, let y2 = candYear, y1 != y2, !sameAlbumArtists, candidate.tracks.count > 1 {
                            return false
                        }
                        let primArtists = Self.unitCandidateArtistKeys(primary)
                        return !primArtists.isDisjoint(with: candArtists)
                    }) {
                        Self.mergeUnit(targetIdx, candidate, into: &units)
                        absorbed.insert(idx)
                    } else {
                        primaryIndices.append(idx)
                    }
                }
            }
            if !absorbed.isEmpty {
                units = units.enumerated().compactMap { absorbed.contains($0.offset) ? nil : $0.element }
            }
        }

        // 1c. Merge stray 1-track server splits whose track is an exact match for a track in a multi-track album
        // on the same server (preserving the single's metadata/year into the album).
        if units.count > 1 {
            var trackTitleBuckets: [String: [(unitIdx: Int, track: Track)]] = [:]
            var multiTrackArtistKeys: [Int: Set<String>] = [:]
            for (uIdx, u) in units.enumerated() where u.tracks.count >= 2
                && !u.serverAlbumID.contains("|t:") && !u.serverAlbumID.contains("|a:") {
                multiTrackArtistKeys[uIdx] = Self.unitCandidateArtistKeys(u)
                for pt in u.tracks {
                    let normTrack = FuzzyMatcher.normalize(ArtistParser.parseTitleFeaturedCredit(pt.title).baseTitle)
                    guard !normTrack.isEmpty else { continue }
                    trackTitleBuckets["\(u.sourceKey)|\(normTrack)", default: []].append((uIdx, pt))
                }
            }
            var absorbed = Set<Int>()
            for (cIdx, cand) in units.enumerated() where cand.tracks.count == 1
                && !cand.serverAlbumID.contains("|t:") && !cand.serverAlbumID.contains("|a:") {
                let ct = cand.tracks[0]
                let normTrack = FuzzyMatcher.normalize(ArtistParser.parseTitleFeaturedCredit(ct.title).baseTitle)
                guard !normTrack.isEmpty,
                      let matches = trackTitleBuckets["\(cand.sourceKey)|\(normTrack)"],
                      !matches.isEmpty else { continue }
                let candArtists = Self.unitCandidateArtistKeys(cand)
                let candYear = ct.year.flatMap { $0 > 0 ? $0 : nil }
                let candAlbumKey = Self.splitUnitTitleKey(cand.title)

                let bestTarget = matches
                    .filter { entry in
                        let primArtists = multiTrackArtistKeys[entry.unitIdx] ?? []
                        guard !primArtists.isDisjoint(with: candArtists) else { return false }
                        return Self.isExactTrackMatch(ct, entry.track)
                    }
                    .max { lhs, rhs in
                        func score(_ entry: (unitIdx: Int, track: Track)) -> (Int, Int, Int) {
                            let prim = units[entry.unitIdx]
                            let sameAlbum = Self.splitUnitTitleKey(prim.title) == candAlbumKey ? 1 : 0
                            let sameYear = (candYear != nil && prim.tracks.contains { $0.year == candYear }) ? 1 : 0
                            return (sameAlbum, sameYear, prim.tracks.count)
                        }
                        return score(lhs) < score(rhs)
                    }

                if let targetIdx = bestTarget?.unitIdx {
                    Self.mergeUnit(targetIdx, cand, into: &units)
                    absorbed.insert(cIdx)
                }
            }
            if !absorbed.isEmpty {
                units = units.enumerated().compactMap { absorbed.contains($0.offset) ? nil : $0.element }
            }
        }

        // 2. Local albums register first so a matching server album joins the existing local album (keeps its ID).
        var groups: [Group] = []
        groups.reserveCapacity(localAlbums.count + units.count)
        var groupIndexByKey: [String: Int] = [:]
        for album in localAlbums {
            var keys: [String] = []
            var names: [String: String] = [:]
            for part in splitAlbumArtistNames(album.artist, joinedArtists: joinedArtists) {
                let k = ServerCredits.nameKey(part)
                guard !k.isEmpty, names[k] == nil else { continue }
                names[k] = part
                keys.append(k)
            }
            let key = mergeKey(artistKeys: keys, title: album.title)
            var group = Group(mergeKey: key, local: album, localKeys: keys, localNames: names)
            group.sources = Set(album.tracks.map(sourceKey(of:)))
            if groupIndexByKey[key] == nil { groupIndexByKey[key] = groups.count }
            groups.append(group)
        }

        // 3. Server units join a group from a different source; same-source collisions stay separate albums.
        for unit in units {
            let base = mergeKey(artistKeys: unit.artistKeys, title: unit.title)
            let year = unit.tracks.compactMap(\.year).first(where: { $0 > 0 }).map { "|y\($0)" } ?? "|y?"
            let candidates = [base, base + year, base + "|" + unit.sourceKey + "|" + unit.serverAlbumID]
            for candidate in candidates {
                if let gi = groupIndexByKey[candidate] {
                    guard !groups[gi].sources.contains(unit.sourceKey) else { continue }
                    groups[gi].units.append(unit)
                    groups[gi].sources.insert(unit.sourceKey)
                } else {
                    groupIndexByKey[candidate] = groups.count
                    var group = Group(mergeKey: candidate)
                    group.units = [unit]
                    group.sources = [unit.sourceKey]
                    groups.append(group)
                }
                break
            }
        }

        // 4. Build final albums.
        var finalAlbums: [Album] = []
        finalAlbums.reserveCapacity(groups.count)
        var finalAlbumIndexByID: [String: Int] = [:]
        finalAlbumIndexByID.reserveCapacity(groups.count)
        var serverEntryIndexByAlbumID: [String: Int] = [:]
        var replacedLocalAlbums: [String: Album] = [:]
        var serverAlbumEntries: [(album: Album, keys: [String], names: [String: String], ids: [String: String], units: [Unit])] = []

        func unifyTrackArtwork(_ tracks: [Track], artworkKey: String?) -> [Track] {
            guard let key = artworkKey, !key.isEmpty else { return tracks }
            return tracks.map { $0.artworkKey == key ? $0 : $0.withArtworkKey(key) }
        }

        func mergeAlbums(_ existing: Album, _ incoming: Album) -> Album {
            var seenTrackIDs = Set(existing.tracks.map(\.id))
            var mergedTracks = existing.tracks
            for t in incoming.tracks where seenTrackIDs.insert(t.id).inserted {
                mergedTracks.append(t)
            }
            let mergedArtworkKey = existing.artworkKey ?? incoming.artworkKey
            mergedTracks = unifyTrackArtwork(mergedTracks, artworkKey: mergedArtworkKey)
            let mergedAlbumArtistKeys: [String]?
            if let eKeys = existing.albumArtistKeys, !eKeys.isEmpty {
                if let iKeys = incoming.albumArtistKeys, !iKeys.isEmpty {
                    var seen = Set(eKeys)
                    mergedAlbumArtistKeys = eKeys + iKeys.filter { seen.insert($0).inserted }
                } else {
                    mergedAlbumArtistKeys = eKeys
                }
            } else {
                mergedAlbumArtistKeys = incoming.albumArtistKeys
            }
            let mergedFeaturedSet = Set(existing.featuredArtistKeys ?? []).union(incoming.featuredArtistKeys ?? [])
            return Album(
                title: existing.title,
                artist: existing.artist,
                year: Self.firstPositiveYear(
                    existing.resolvedYear,
                    existing.year,
                    incoming.resolvedYear,
                    incoming.year,
                    mergedTracks.compactMap(\.year).first(where: { $0 > 0 })
                ),
                genre: existing.genre ?? incoming.genre,
                artworkKey: mergedArtworkKey,
                tracks: mergedTracks,
                groupKey: existing.groupKey,
                albumArtistKeys: mergedAlbumArtistKeys,
                featuredArtistKeys: mergedFeaturedSet.isEmpty ? existing.featuredArtistKeys : mergedFeaturedSet.sorted(),
                sortName: existing.sortName ?? incoming.sortName
            )
        }

        for group in groups {
            guard !group.units.isEmpty else {
                if let local = group.local {
                    if let existingIdx = finalAlbumIndexByID[local.id] {
                        let merged = mergeAlbums(finalAlbums[existingIdx], local)
                        finalAlbums[existingIdx] = merged
                        replacedLocalAlbums[local.id] = merged
                    } else {
                        finalAlbumIndexByID[local.id] = finalAlbums.count
                        finalAlbums.append(local)
                    }
                }
                continue
            }
            var keys = group.localKeys
            var names = group.localNames
            var entityNames: [String: String] = [:]
            var ids: [String: String] = [:]
            var albumArtistIDSet = Set<String>()
            for unit in group.units {
                for k in unit.artistKeys where names[k] == nil {
                    names[k] = unit.artistNames[k]
                    keys.append(k)
                }
                for (k, id) in unit.artistIDs where ids[k] == nil { ids[k] = id }
                albumArtistIDSet.formUnion(unit.artistIDs.values)
                for (k, name) in unit.entityCandidates where entityNames[k] == nil { entityNames[k] = name }
            }
            let keySet = Set(keys)
            let canonicalKeySet = Set(keys.map { ArtistParser.canonicalArtistKey($0) })
            // Featured = track-artist entities that are not album artists (compared by server id, name, or canonical key).
            var featured = Set<String>()
            for unit in group.units {
                for k in unit.entityCandidates.keys
                    where !keySet.contains(k) && !canonicalKeySet.contains(ArtistParser.canonicalArtistKey(k)) {
                    if let id = unit.entityIDs[k], albumArtistIDSet.contains(id) { continue }
                    featured.insert(k)
                }
            }
            let unitTracks = group.units.flatMap(\.tracks)
            let serverArtworkKey = unitTracks.compactMap(\.artworkKey).first(where: { !$0.isEmpty })
            let first = group.units[0]
            let sortName = orderedCatalogs.lazy.compactMap { $0.albumSortNames[first.serverAlbumID.components(separatedBy: "|").first ?? ""] }.first

            let album: Album
            if let local = group.local {
                for track in local.tracks {
                    for name in ArtistParser.allArtists(forTitle: track.title, artist: track.artist, albumArtist: track.albumArtist) {
                        let k = ServerCredits.nameKey(name)
                        if !k.isEmpty, !keySet.contains(k) { featured.insert(k) }
                    }
                }
                let localArtworkKey = (local.artworkKey?.isEmpty == false) ? local.artworkKey : nil
                let resolvedArtworkKey = localArtworkKey ?? serverArtworkKey
                album = Album(
                    title: local.title,
                    artist: local.artist,
                    year: Self.firstPositiveYear(
                        local.resolvedYear,
                        local.year,
                        unitTracks.compactMap(\.year).first(where: { $0 > 0 })
                    ),
                    genre: local.genre ?? unitTracks.first?.genre,
                    artworkKey: resolvedArtworkKey,
                    tracks: unifyTrackArtwork(local.tracks + unitTracks, artworkKey: resolvedArtworkKey),
                    groupKey: local.groupKey,
                    albumArtistKeys: keys.isEmpty ? nil : keys,
                    featuredArtistKeys: featured.sorted(),
                    sortName: local.sortName ?? sortName
                )
            } else {
                album = Album(
                    title: first.title,
                    artist: first.displayArtist,
                    year: unitTracks.compactMap(\.year).first(where: { $0 > 0 }),
                    genre: unitTracks.first?.genre,
                    artworkKey: serverArtworkKey,
                    tracks: unifyTrackArtwork(unitTracks, artworkKey: serverArtworkKey),
                    groupKey: "srv_" + group.mergeKey,
                    albumArtistKeys: keys.isEmpty ? nil : keys,
                    featuredArtistKeys: featured.sorted(),
                    sortName: sortName
                )
            }

            if let existingIdx = finalAlbumIndexByID[album.id] {
                let merged = mergeAlbums(finalAlbums[existingIdx], album)
                finalAlbums[existingIdx] = merged
                if let local = group.local { replacedLocalAlbums[local.id] = merged }
                if let entryIdx = serverEntryIndexByAlbumID[merged.id] {
                    serverAlbumEntries[entryIdx].album = merged
                    for k in keys where serverAlbumEntries[entryIdx].names[k] == nil {
                        serverAlbumEntries[entryIdx].names[k] = names[k]
                        serverAlbumEntries[entryIdx].keys.append(k)
                    }
                    for (k, id) in ids where serverAlbumEntries[entryIdx].ids[k] == nil {
                        serverAlbumEntries[entryIdx].ids[k] = id
                    }
                    serverAlbumEntries[entryIdx].units.append(contentsOf: group.units)
                } else {
                    serverEntryIndexByAlbumID[merged.id] = serverAlbumEntries.count
                    serverAlbumEntries.append((merged, keys, names, ids, group.units))
                }
            } else {
                finalAlbumIndexByID[album.id] = finalAlbums.count
                finalAlbums.append(album)
                if let local = group.local { replacedLocalAlbums[local.id] = album }
                serverEntryIndexByAlbumID[album.id] = serverAlbumEntries.count
                serverAlbumEntries.append((album, keys, names, ids, group.units))
            }
        }

        // 5. Artists: local artists keep their instances unless they gain server content; server album artists are the entities.
        var accumulators: [ArtistAccumulator] = []
        accumulators.reserveCapacity(localArtists.count + serverAlbumEntries.count)
        var accIndexByKey: [String: Int] = [:]
        // Server artists are keyed by their server id; local and other-source spellings join through the canonical key.
        var accIndexByServerID: [String: Int] = [:]
        var accIndexByCanonical: [String: Int] = [:]
        func accumulatorIndex(key k: String, name: String, serverID: String?) -> Int? {
            if let serverID, let idx = accIndexByServerID[serverID] { return idx }
            if let idx = accIndexByKey[k] { return idx }
            return accIndexByCanonical[ArtistParser.canonicalArtistKey(name)]
        }
        for artist in localArtists {
            let k = ServerCredits.nameKey(artist.name)
            let canonical = ArtistParser.canonicalArtistKey(artist.name)
            if accIndexByCanonical[canonical] == nil, let idx = accIndexByKey[k] { accIndexByCanonical[canonical] = idx }
            if let idx = accIndexByKey[k] {
                for album in artist.albums { accumulators[idx].add(album: album) }
                accumulators[idx].add(tracks: artist.tracks)
            } else {
                accIndexByKey[k] = accumulators.count
                if accIndexByCanonical[canonical] == nil { accIndexByCanonical[canonical] = accumulators.count }
                var acc = ArtistAccumulator(base: artist)
                for album in artist.albums {
                    if let replaced = replacedLocalAlbums[album.id] { acc.add(album: replaced) }
                }
                accumulators.append(acc)
            }
        }
        for entry in serverAlbumEntries {
            let serverTracksOfAlbum = entry.units.flatMap(\.tracks)
            for k in entry.keys {
                let name = entry.names[k] ?? k
                let serverID = entry.ids[k]
                let idx: Int
                if let existing = accumulatorIndex(key: k, name: name, serverID: serverID) {
                    idx = existing
                    // The server's spelling of its artist entity names the merged artist (first server wins).
                    if serverID != nil, !accumulators[idx].hasServerName {
                        accumulators[idx].hasServerName = true
                        if accumulators[idx].name != name {
                            accumulators[idx].name = name
                            accumulators[idx].changed = true
                        }
                    }
                } else {
                    idx = accumulators.count
                    accumulators.append(ArtistAccumulator(name: name))
                    accumulators[idx].hasServerName = serverID != nil
                }
                if accIndexByKey[k] == nil { accIndexByKey[k] = idx }
                if let serverID, accIndexByServerID[serverID] == nil { accIndexByServerID[serverID] = idx }
                let canonical = ArtistParser.canonicalArtistKey(name)
                if accIndexByCanonical[canonical] == nil { accIndexByCanonical[canonical] = idx }
                accumulators[idx].add(album: entry.album)
                accumulators[idx].add(tracks: serverTracksOfAlbum)
            }
        }
        // "Appears on": only server track-artist entities that are already artists in the library.
        for entry in serverAlbumEntries {
            let keySet = Set(entry.keys)
            let albumArtistIDSet = Set(entry.ids.values)
            var albumArtistIndexes = Set<Int>()
            for k in entry.keys {
                if let idx = accumulatorIndex(key: k, name: entry.names[k] ?? k, serverID: entry.ids[k]) { albumArtistIndexes.insert(idx) }
            }
            var creditedTracks: [Int: [Track]] = [:]
            var creditedOrder: [Int] = []
            for unit in entry.units {
                for track in unit.tracks {
                    for ref in track.serverArtistEntityRefs {
                        let k = ServerCredits.nameKey(ref.name)
                        let serverID = scopedArtistID(ref.id, source: unit.sourceKey)
                        guard !k.isEmpty, !keySet.contains(k) else { continue }
                        if let serverID, albumArtistIDSet.contains(serverID) { continue }
                        guard let idx = accumulatorIndex(key: k, name: ref.name, serverID: serverID),
                              !albumArtistIndexes.contains(idx) else { continue }
                        if creditedTracks[idx] == nil { creditedOrder.append(idx) }
                        creditedTracks[idx, default: []].append(track)
                    }
                }
            }
            for idx in creditedOrder {
                accumulators[idx].add(album: entry.album)
                accumulators[idx].add(tracks: creditedTracks[idx] ?? [])
            }
        }

        var builtArtists: [Artist] = []
        builtArtists.reserveCapacity(accumulators.count)
        var changedIDs = Set<String>()
        for acc in accumulators {
            let k = ServerCredits.nameKey(acc.name)
            let sortName = acc.base?.sortName ?? orderedCatalogs.lazy.compactMap { $0.artistSortNames[k] }.first
            if let base = acc.base, !acc.changed, base.sortName == sortName {
                builtArtists.append(base)
            } else {
                let artist = Artist(name: acc.name, albums: acc.albums, tracks: acc.tracks, joinedArtists: joinedArtists, sortName: sortName)
                builtArtists.append(artist)
                changedIDs.insert(artist.id)
            }
        }

        // Two names that differ only by punctuation share an Artist.id; keep one entity so ID lookups stay unique.
        var finalArtists: [Artist] = []
        finalArtists.reserveCapacity(builtArtists.count)
        var artistIndexByID: [String: Int] = [:]
        for artist in builtArtists {
            if let existing = artistIndexByID[artist.id] {
                let kept = finalArtists[existing]
                var seenAlbums = Set(kept.albums.map(\.id))
                var seenTracks = Set(kept.tracks.map(\.id))
                let albums = kept.albums + artist.albums.filter { seenAlbums.insert($0.id).inserted }
                let tracks = kept.tracks + artist.tracks.filter { seenTracks.insert($0.id).inserted }
                finalArtists[existing] = kept.withContent(albums: albums, tracks: tracks, joinedArtists: joinedArtists)
                changedIDs.insert(artist.id)
            } else {
                artistIndexByID[artist.id] = finalArtists.count
                finalArtists.append(artist)
            }
        }
        finalArtists.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        finalAlbums.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }

        // 6. Lookup index: keep local name-variant aliases, repointed at the final instances.
        var finalByID: [String: Artist] = [:]
        finalByID.reserveCapacity(finalArtists.count)
        for artist in finalArtists { finalByID[artist.id] = artist }
        var lookup = localLookup
        if !changedIDs.isEmpty {
            for (alias, artist) in lookup where changedIDs.contains(artist.id) {
                lookup[alias] = finalByID[artist.id] ?? artist
            }
        }
        for artist in finalArtists {
            lookup[artist.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] = artist
            lookup[ArtistParser.canonicalArtistKey(artist.name)] = artist
            lookup[artist.id] = artist
        }

        return Output(albums: finalAlbums, artists: finalArtists, lookup: lookup)
    }
}
