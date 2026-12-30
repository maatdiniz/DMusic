import Foundation

/// Utilitário para navegar, buscar e montar álbuns/artistas a partir das músicas disponíveis localmente
/// (downloads permanentes + cache recente) no Modo Offline.
@MainActor
enum OfflineLibrary {
    static func isLocallyAvailable(_ songId: String, downloads: DownloadManager, recents: RecentSongsCache) -> Bool {
        downloads.localURL(for: songId) != nil || recents.localURL(for: songId) != nil
    }

    /// Todas as músicas com arquivo de áudio válido no aparelho (downloads primeiro, depois cache recente por ordem de uso).
    static func allSongs(downloads: DownloadManager, recents: RecentSongsCache) -> [Song] {
        var seen: Set<String> = []
        var result: [Song] = []
        for song in downloads.songs where downloads.localURL(for: song.id) != nil {
            if seen.insert(song.id).inserted {
                result.append(song)
            }
        }
        for song in recents.songs where recents.localURL(for: song.id) != nil {
            if seen.insert(song.id).inserted {
                result.append(song)
            }
        }
        return result
    }

    /// Agrupa músicas locais em álbuns ordenados alfabeticamente, preservando ordem das faixas.
    static func albums(from songs: [Song]) -> [Album] {
        var grouped: [String: [Song]] = [:]
        for song in songs {
            let key: String
            if let aid = song.albumId, !aid.isEmpty {
                key = "id:\(aid)"
            } else {
                let name = (song.album ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                key = name.isEmpty ? "song:\(song.id)" : "name:\(name)"
            }
            grouped[key, default: []].append(song)
        }

        let albums: [Album] = grouped.values.compactMap { tracks in
            guard let first = tracks.first else { return nil }
            let sortedTracks = tracks.sorted { a, b in
                let dA = a.discNumber ?? 1
                let dB = b.discNumber ?? 1
                if dA != dB { return dA < dB }
                let tA = a.track ?? Int.max
                let tB = b.track ?? Int.max
                if tA != tB { return tA < tB }
                return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
            }
            let id = first.albumId ?? "offline:\((first.album ?? first.id).lowercased())"
            let title = first.album ?? "Álbum desconhecido"
            let artist = first.displayArtist ?? first.artist
            let cover = sortedTracks.compactMap(\.coverArt).first
            let year = sortedTracks.compactMap(\.year).first
            return Album(
                id: id,
                name: title,
                title: title,
                artist: artist,
                artistId: first.artistId,
                coverArt: cover,
                year: year,
                songCount: sortedTracks.count,
                song: sortedTracks
            )
        }

        return albums.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    /// Retorna as faixas locais de um álbum (por `albumId` ou fallback pelo nome).
    static func albumSongs(
        albumId: String,
        fallbackName: String?,
        downloads: DownloadManager,
        recents: RecentSongsCache
    ) -> [Song] {
        let local = allSongs(downloads: downloads, recents: recents)
        let byId = local.filter { $0.albumId == albumId }
        let matched: [Song]
        if !byId.isEmpty {
            matched = byId
        } else if let name = fallbackName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            matched = local.filter {
                ($0.album ?? "").caseInsensitiveCompare(name) == .orderedSame
            }
        } else {
            matched = []
        }
        return matched.sorted { a, b in
            let dA = a.discNumber ?? 1
            let dB = b.discNumber ?? 1
            if dA != dB { return dA < dB }
            let tA = a.track ?? Int.max
            let tB = b.track ?? Int.max
            if tA != tB { return tA < tB }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
    }

    /// Lista de artistas únicos presentes nos arquivos locais.
    static func artists(from songs: [Song]) -> [Artist] {
        struct Acc {
            var id: String
            var name: String
            var coverArt: String?
            var albumKeys: Set<String>
        }
        var byKey: [String: Acc] = [:]

        for song in songs {
            let albumKey = song.albumId ?? (song.album ?? song.id).lowercased()
            let entries = ArtistParser.artists(for: song)
            let effective: [ArtistParser.Entry] = entries.isEmpty
                ? [ArtistParser.Entry(id: song.artistId ?? "name:desconhecido", name: song.artist ?? "Artista desconhecido", coverArt: song.coverArt)]
                : entries

            for entry in effective {
                let k = entry.name.lowercased()
                if var existing = byKey[k] {
                    existing.albumKeys.insert(albumKey)
                    if existing.coverArt == nil { existing.coverArt = entry.coverArt ?? song.coverArt }
                    byKey[k] = existing
                } else {
                    byKey[k] = Acc(
                        id: entry.id,
                        name: entry.name,
                        coverArt: entry.coverArt ?? song.coverArt,
                        albumKeys: [albumKey]
                    )
                }
            }
        }

        return byKey.values
            .map { Artist(id: $0.id, name: $0.name, coverArt: $0.coverArt, albumCount: $0.albumKeys.count) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Discografia offline de um artista específico.
    static func artistDiscography(
        artistId: String,
        name: String,
        downloads: DownloadManager,
        recents: RecentSongsCache
    ) -> (albums: [Album], songs: [Song], coverArt: String?) {
        let local = allSongs(downloads: downloads, recents: recents)
        let matchingSongs = local.filter { song in
            if !artistId.isEmpty, !artistId.hasPrefix("name:"), song.artistId == artistId {
                return true
            }
            return ArtistParser.songMatchesArtist(song, artistName: name)
        }
        let matchingAlbums = albums(from: matchingSongs)
        let cover = matchingSongs.compactMap(\.coverArt).first ?? matchingAlbums.compactMap(\.coverArt).first
        return (matchingAlbums, matchingSongs, cover)
    }

    /// Busca offline em faixas, álbuns e artistas salvos localmente.
    static func search(
        _ query: String,
        downloads: DownloadManager,
        recents: RecentSongsCache
    ) -> (artists: [Artist], albums: [Album], songs: [Song]) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return ([], [], []) }
        let local = allSongs(downloads: downloads, recents: recents)

        let matchedSongs = local.filter { song in
            song.title.localizedStandardContains(q)
                || ArtistParser.displayString(for: song).localizedStandardContains(q)
                || (song.album ?? "").localizedStandardContains(q)
        }
        let matchedAlbums = albums(from: local).filter { album in
            album.displayName.localizedStandardContains(q)
                || (album.artist ?? "").localizedStandardContains(q)
        }
        let matchedArtists = artists(from: local).filter { artist in
            artist.name.localizedStandardContains(q)
        }
        return (matchedArtists, matchedAlbums, matchedSongs)
    }
}
