//
//  DMusicTests.swift
//  DMusicTests
//
//  Created by Matt Diniz on 16/11/26.
//

import Foundation
import Testing
@testable import DMusic

struct DMusicTests {

    @Test func readableFileNameSanitizesAndDeduplicates() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("dmusic-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let song1 = Song(
            id: "tr-12345678",
            title: "Track: One? / Live*",
            artist: "DJ / Test",
            suffix: "FLAC"
        )
        let first = RecentSongsCache.makeReadableFileName(for: song1, ext: "flac", in: tmpDir)
        #expect(first == "DJ Test - Track One Live.flac")

        // Simula colisão de nome para outra faixa com mesmo artista/título
        let song2 = Song(
            id: "tr-abcdef99",
            title: "Track: One? / Live*",
            artist: "DJ / Test",
            suffix: "FLAC"
        )
        let second = RecentSongsCache.makeReadableFileName(for: song2, ext: "flac", in: tmpDir, usedNames: [first])
        #expect(second == "DJ Test - Track One Live [tr-abc].flac")
    }

    @MainActor
    @Test func offlineLibraryGroupsAlbumsAndArtistsCorrectly() {
        let songs = [
            Song(id: "s2", title: "Faixa B", artist: "Artista X", album: "Disco Alpha", albumId: "alb-1", track: 2, discNumber: 1),
            Song(id: "s1", title: "Faixa A", artist: "Artista X", album: "Disco Alpha", albumId: "alb-1", track: 1, discNumber: 1),
            Song(id: "s3", title: "Outro Som", artist: "Artista Y", album: "Disco Beta", albumId: "alb-2", track: 1, discNumber: 1)
        ]

        let albums = OfflineLibrary.albums(from: songs)
        #expect(albums.count == 2)
        #expect(albums[0].displayName == "Disco Alpha")
        #expect(albums[0].song?.map(\.id) == ["s1", "s2"])
        #expect(albums[0].songCount == 2)

        let artists = OfflineLibrary.artists(from: songs)
        #expect(artists.map(\.name) == ["Artista X", "Artista Y"])
        #expect(artists[0].albumCount == 1)
    }

    @MainActor
    @Test func cacheSettingsPersistsOfflineMode() {
        let key = CacheSettings.offlineModeKey
        let previous = UserDefaults.standard.object(forKey: key)
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }

        UserDefaults.standard.set(false, forKey: key)
        let settings = CacheSettings()
        #expect(settings.offlineMode == false)
        #expect(CacheSettings.isManualOfflineEnabled == false)

        settings.offlineMode = true
        #expect(CacheSettings.isManualOfflineEnabled == true)
        #expect(UserDefaults.standard.bool(forKey: key) == true)
    }

    @MainActor
    @Test func networkMonitorControlsAutoOfflineOnServerReachability() {
        let key = CacheSettings.offlineModeKey
        let previous = UserDefaults.standard.object(forKey: key)
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
            NetworkMonitor.shared.reportServerReachable()
        }

        UserDefaults.standard.set(false, forKey: key)
        let settings = CacheSettings()

        NetworkMonitor.shared.reportServerReachable()
        #expect(NetworkMonitor.shared.isServerReachable == true)
        #expect(settings.isOfflineActive == !NetworkMonitor.shared.isOnline)

        NetworkMonitor.shared.reportServerUnreachable(immediate: true)
        #expect(NetworkMonitor.shared.isServerReachable == false)
        #expect(NetworkMonitor.shared.isConnectedToServer == false)
        #expect(settings.isOfflineActive == true)

        NetworkMonitor.shared.reportServerReachable()
        #expect(NetworkMonitor.shared.isServerReachable == true)
    }
}
