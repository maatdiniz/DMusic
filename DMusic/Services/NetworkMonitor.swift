import Foundation
import Network
import Observation

/// Estado da rede (interface do sistema + alcançabilidade real do servidor Subsonic/VPN).
/// Quando o aparelho está sem internet ou sem acesso ao servidor (ex.: VPN desconectada),
/// `isConnectedToServer` fica `false` para ativar o Modo Offline automático,
/// e volta a `true` assim que o servidor voltar a responder.
@Observable
@MainActor
final class NetworkMonitor {
    static let shared = NetworkMonitor()

    private(set) var isOnline = true
    private(set) var isExpensive = false
    private(set) var isServerReachable = true
    private(set) var isCheckingServer = false

    /// Verdadeiro apenas quando o iOS tem rede e o servidor está acessível.
    var isConnectedToServer: Bool { isOnline && isServerReachable }

    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var configuredClient: SubsonicClient?
    @ObservationIgnored private var isAppActive = true
    @ObservationIgnored private var inFlightCheckTask: Task<Bool, Never>?
    @ObservationIgnored private var recoveryLoopTask: Task<Void, Never>?
    @ObservationIgnored private var initialCheckDone = false
    @ObservationIgnored private var lastPathSignature = ""

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            let expensive = path.isExpensive
            let interfaces = path.availableInterfaces.map(\.name).sorted().joined(separator: ",")
            let signature = "\(online)|\(expensive)|\(interfaces)"
            Task { @MainActor [weak self] in
                guard let self else { return }
                let changed = !self.lastPathSignature.isEmpty && signature != self.lastPathSignature
                self.lastPathSignature = signature
                self.isOnline = online
                self.isExpensive = expensive
                if !online {
                    self.isServerReachable = false
                    self.stopRecoveryLoop()
                } else if changed, let client = self.configuredClient, !CacheSettings.isManualOfflineEnabled {
                    // Rede ou interfaces mudaram (ex.: VPN conectou/desconectou): revalida o servidor imediatamente.
                    _ = await self.checkReachability(client: client, timeout: 2.5)
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "network.monitor"))
    }

    func configure(client: SubsonicClient?) {
        let changed = configuredClient?.serverURL != client?.serverURL
        configuredClient = client
        if client == nil {
            initialCheckDone = false
            isServerReachable = true
            stopRecoveryLoop()
        } else if changed {
            initialCheckDone = false
            isServerReachable = true
            stopRecoveryLoop()
        }
    }

    func setAppActive(_ active: Bool) {
        isAppActive = active
        if active {
            if !isServerReachable, isOnline, let client = configuredClient, !CacheSettings.isManualOfflineEnabled {
                startRecoveryLoopIfNeeded()
                Task { _ = await checkReachability(client: client, timeout: 2.5) }
            }
        } else {
            stopRecoveryLoop()
        }
    }

    /// Executa a verificação inicial de alcançabilidade do servidor apenas uma vez na abertura (compartilhada entre telas).
    @discardableResult
    func ensureInitialCheck(client: SubsonicClient) async -> Bool {
        if initialCheckDone {
            return isConnectedToServer
        }
        return await checkReachability(client: client, timeout: 2.2)
    }

    /// Faz um ping curto no servidor Subsonic para confirmar se há rota/VPN ativa.
    @discardableResult
    func checkReachability(client: SubsonicClient? = nil, timeout: TimeInterval = 2.5) async -> Bool {
        guard let target = client ?? configuredClient else { return false }
        if !isOnline {
            initialCheckDone = true
            isServerReachable = false
            stopRecoveryLoop()
            return false
        }
        if let existing = inFlightCheckTask {
            return await existing.value
        }

        let task = Task<Bool, Never> { @MainActor [weak self] in
            guard let self else { return false }
            self.isCheckingServer = true
            defer {
                self.isCheckingServer = false
                self.inFlightCheckTask = nil
                self.initialCheckDone = true
            }
            do {
                try await target.ping(timeout: timeout)
                self.isServerReachable = true
                self.stopRecoveryLoop()
                return true
            } catch {
                self.isServerReachable = false
                self.startRecoveryLoopIfNeeded()
                return false
            }
        }
        inFlightCheckTask = task
        return await task.value
    }

    func reportServerReachable() {
        initialCheckDone = true
        if !isServerReachable {
            isServerReachable = true
        }
        stopRecoveryLoop()
    }

    func reportServerUnreachable(immediate: Bool = false) {
        initialCheckDone = true
        if immediate || !isOnline {
            isServerReachable = false
            startRecoveryLoopIfNeeded()
        } else if configuredClient != nil, !CacheSettings.isManualOfflineEnabled {
            Task { _ = await checkReachability(timeout: 2.0) }
        }
    }

    func stopRecoveryLoop() {
        recoveryLoopTask?.cancel()
        recoveryLoopTask = nil
    }

    private func startRecoveryLoopIfNeeded() {
        guard recoveryLoopTask == nil,
              isAppActive,
              isOnline,
              !isServerReachable,
              configuredClient != nil,
              !CacheSettings.isManualOfflineEnabled else { return }

        recoveryLoopTask = Task { @MainActor [weak self] in
            defer { self?.recoveryLoopTask = nil }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self,
                      !Task.isCancelled,
                      self.isAppActive,
                      self.isOnline,
                      !self.isServerReachable,
                      !CacheSettings.isManualOfflineEnabled,
                      let client = self.configuredClient else { break }
                let ok = await self.checkReachability(client: client, timeout: 2.5)
                if ok { break }
            }
        }
    }
}
