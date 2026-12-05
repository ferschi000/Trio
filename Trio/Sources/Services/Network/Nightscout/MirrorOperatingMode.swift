import Foundation

/// Configuration only. The application entry point must enforce isolation
/// before initializing any therapy services. This does not enable mirror mode.
enum MirrorOperatingMode: String {
    case normal
    case mirror

    private static let key = "myTrio.requestedOperatingMode"

    enum Selection {
        case selected(MirrorOperatingMode)
        case invalid
    }

    static func requested(in defaults: UserDefaults = .standard) -> Selection {
        guard let stored = defaults.object(forKey: key) else {
            return .selected(.normal)
        }
        guard let value = stored as? String,
              let mode = Self(rawValue: value) else {
            return .invalid
        }
        return .selected(mode)
    }

    /// Persists the requested mode for the next launch only.
    static func request(_ mode: MirrorOperatingMode, in defaults: UserDefaults = .standard) {
        defaults.set(mode.rawValue, forKey: key)
    }
}
