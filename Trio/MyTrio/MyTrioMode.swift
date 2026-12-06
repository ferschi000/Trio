import Foundation

enum MyTrioMode: String, CaseIterable {
    case original
    case myTrio

    var features: MyTrioFeatures {
        MyTrioFeatures(customTheme: self == .myTrio, extendedAlgorithmDetails: self == .myTrio)
    }
}

struct MyTrioFeatures: Equatable {
    let customTheme: Bool
    let extendedAlgorithmDetails: Bool
}

/// Stores just the presentation preference in the app's standard defaults.
struct MyTrioModeStore {
    static let key = "myTrio.presentationMode"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var mode: MyTrioMode {
        guard let rawValue = defaults.object(forKey: Self.key) as? String else { return .original }
        return MyTrioMode(rawValue: rawValue) ?? .original
    }

    func save(_ mode: MyTrioMode) {
        defaults.set(mode.rawValue, forKey: Self.key)
    }
}
