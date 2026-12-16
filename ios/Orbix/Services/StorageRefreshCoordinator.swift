import Foundation

extension Notification.Name {
    static let orbixStorageUpdated = Notification.Name("orbix.storageUpdated")
}

struct StorageSample {
    let state: ServerState
    let requestedAt: Date
}

/// An immediate real sample followed by bounded checks for asynchronous filesystem deletion.
@MainActor
final class StorageRefreshCoordinator {
    static let shared = StorageRefreshCoordinator()
    private var task: Task<Void, Never>?
    private let fetch: @MainActor () async throws -> ServerState?
    private let generation: @MainActor () async -> UUID?
    private let onUpdate: @MainActor (StorageSample) -> Void
    private let delays: [UInt64]

    init(
        delays: [UInt64] = [0, 1_000_000_000, 2_000_000_000, 4_000_000_000],
        fetch: @escaping @MainActor () async throws -> ServerState? = {
            try await QBitApi.shared.syncMainData(rid: 0)?.serverState
        },
        generation: @escaping @MainActor () async -> UUID? = {
            guard await QBitApi.shared.activeServer != nil else { return nil }
            return await QBitApi.shared.serverGeneration
        },
        onUpdate: @escaping @MainActor (StorageSample) -> Void = {
            NotificationCenter.default.post(name: .orbixStorageUpdated, object: $0)
        }
    ) {
        self.delays = delays
        self.fetch = fetch
        self.generation = generation
        self.onUpdate = onUpdate
    }

    func schedule(deleteFiles: Bool) {
        task?.cancel()
        task = Task {
            guard let server = await generation() else { return }
            for delay in deleteFiles ? delays : [0] {
                do {
                    if delay > 0 { try await Task.sleep(nanoseconds: delay) }
                    try Task.checkCancellation()
                    guard await generation() == server else { return }
                    let requestedAt = Date()
                    if let state = try await fetch() {
                        try Task.checkCancellation()
                        guard await generation() == server else { return }
                        onUpdate(StorageSample(state: state, requestedAt: requestedAt))
                    }
                } catch is CancellationError { return }
                catch { /* Preserve the previous sample rather than inventing freed space. */ }
            }
        }
    }

    func waitForPendingRefresh() async { await task?.value }
}
