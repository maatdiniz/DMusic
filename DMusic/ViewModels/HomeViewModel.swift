import Foundation
import Observation

@Observable
@MainActor
final class HomeViewModel {
    var newest: [Album] = []
    var recent: [Album] = []
    var random: [Album] = []
    var genres: [GenreInfo] = []
    let genreLibrary = GenreLibrary()
    var isLoading = false
    var errorMessage: String?
    private(set) var hasLoadedOnce = false

    private var activeLoadTask: Task<Void, Never>?

    func loadIfNeeded(client: SubsonicClient) async {
        if hasLoadedOnce { return }
        await load(client: client)
    }

    func load(client: SubsonicClient) async {
        if let existing = activeLoadTask {
            await existing.value
            return
        }
        let task = Task { @MainActor in
            isLoading = true
            errorMessage = nil
            defer {
                isLoading = false
                activeLoadTask = nil
            }
            do {
                async let n = client.albumList(type: "newest")
                async let r = client.albumList(type: "recent")
                async let x = client.albumList(type: "random")
                (newest, recent, random) = try await (n, r, x)
                hasLoadedOnce = true
                genres = (try? await client.genres()) ?? genres
                NetworkMonitor.shared.reportServerReachable()
            } catch {
                errorMessage = error.localizedDescription
                if case SubsonicError.network = error {
                    NetworkMonitor.shared.reportServerUnreachable(immediate: true)
                }
            }
        }
        activeLoadTask = task
        await task.value
    }

    func reset() {
        activeLoadTask?.cancel()
        activeLoadTask = nil
        newest = []
        recent = []
        random = []
        genres = []
        isLoading = false
        errorMessage = nil
        hasLoadedOnce = false
    }
}
