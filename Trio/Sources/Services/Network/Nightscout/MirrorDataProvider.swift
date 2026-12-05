import Foundation
import Combine

/// Development-only display provider. Does not authorize mirror activation.
@MainActor
final class MirrorDataProvider: ObservableObject {
    enum State {
        case idle
        case loading
        case available(MirrorReadClient.DisplaySnapshot)
        case unavailable
        case incompatible
        case unapprovedVersion
        case unsafePermissions
        case stale
    }

    @Published private(set) var state: State = .idle
    private let client: MirrorReadClient
    private var refreshTask: Task<Void, Never>?
    private var generation = UUID()

    init(client: MirrorReadClient) {
        self.client = client
    }

    func start() {
        stop()
        let current = generation
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.generation == current else { return }
                await self.refresh(generation: current)
                do {
                    try await Task.sleep(nanoseconds: 30_000_000_000)
                } catch { return }
            }
        }
    }

    func stop() {
        generation = UUID()
        refreshTask?.cancel()
        refreshTask = nil
        state = .idle
    }

    private func refresh(generation current: UUID) async {
        guard generation == current, !Task.isCancelled else { return }
        state = .loading
        do {
            let snapshot = try await client.fetchDisplaySnapshot()
            guard generation == current, !Task.isCancelled else { return }
            state = .available(snapshot)
        } catch {
            guard generation == current, !Task.isCancelled else { return }
            switch error {
            case MirrorCompatibility.Failure.staleTimestamp,
                 MirrorGlucoseHistory.Failure.staleHistory:
                state = .stale
            case MirrorCompatibility.Failure.unapprovedVersion:
                state = .unapprovedVersion
            case MirrorCompatibility.Failure.unsafePermissions:
                state = .unsafePermissions
            case is MirrorCompatibility.Failure,
                 is MirrorGlucoseHistory.Failure,
                 is MirrorTreatmentHistory.Failure,
                 is MirrorProfile.Failure,
                 is DecodingError:
                state = .incompatible
            default:
                state = .unavailable
            }
        }
    }

    /// The future view must call this on foreground entry and on its display timer.
    func invalidateIfExpired(now: Date = Date()) {
        guard case let .available(snapshot) = state else { return }
        guard now.timeIntervalSince(snapshot.fetchedAt) >= 60 ||
              now < snapshot.fetchedAt else { return }
        state = .stale
    }
}
