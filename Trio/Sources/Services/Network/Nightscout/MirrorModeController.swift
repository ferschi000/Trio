import Foundation
import Combine

/// Development-only coordinator. The application must supply verified
/// service shutdown and startup implementations before wiring this to UI.
@MainActor
final class MirrorModeController: ObservableObject {
    enum State {
        case inactive
        case switching
        case normal
        case mirror
        case blocked
    }

    @Published private(set) var state: State = .inactive

    private let stopAll: @MainActor () async throws -> Void
    private let startSimulator: @MainActor () async throws -> Void
    private let startValidatedMirror: @MainActor () async throws -> Void

    init(
        stopAll: @escaping @MainActor () async throws -> Void,
        startSimulator: @escaping @MainActor () async throws -> Void,
        startValidatedMirror: @escaping @MainActor () async throws -> Void
    ) {
        self.stopAll = stopAll
        self.startSimulator = startSimulator
        self.startValidatedMirror = startValidatedMirror
    }

    func switchTo(_ mode: MirrorOperatingMode) async {
        if case .switching = state { return }
        state = .switching
        do {
            try await stopAll()
            try Task.checkCancellation()
            switch mode {
            case .normal:
                try await startSimulator()
            case .mirror:
                try await startValidatedMirror()
            }
            try Task.checkCancellation()
            MirrorOperatingMode.request(mode)
            switch mode {
            case .normal: state = .normal
            case .mirror: state = .mirror
            }
        } catch {
            // Remain blocked even if cleanup itself fails.
            do { try await stopAll() } catch { }
            state = .blocked
        }
    }
}
