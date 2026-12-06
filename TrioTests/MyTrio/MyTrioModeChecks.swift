import Foundation

/// Standalone checks that use an isolated defaults domain and no app services.
@main
struct MyTrioModeChecks {
    static func main() {
        let suite = "org.nightscout.mytrio.mode-checks." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("Missing defaults suite") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = MyTrioModeStore(defaults: defaults)
        let upstream = MyTrioFeatures(customTheme: false, extendedAlgorithmDetails: false, experimentalPrediction: false)
        let myTrio = MyTrioFeatures(customTheme: true, extendedAlgorithmDetails: true, experimentalPrediction: true)

        precondition(store.mode == .original)
        precondition(store.mode.features == upstream)
        defaults.set(["insulin": 123, "maxIOB": 4], forKey: "testTherapyPreferences")
        let before = defaults.persistentDomain(forName: suite)
        for expected in [MyTrioMode.myTrio, .original, .myTrio, .original] {
            store.save(expected)
            guard let reopenedDefaults = UserDefaults(suiteName: suite) else { fatalError("Missing reopened suite") }
            let reopened = MyTrioModeStore(defaults: reopenedDefaults)
            precondition(reopened.mode == expected)
            precondition(reopened.mode.features == (expected == .original ? upstream : myTrio))
            var after = reopenedDefaults.persistentDomain(forName: suite)
            after?.removeValue(forKey: MyTrioModeStore.key)
            precondition(NSDictionary(dictionary: before ?? [:]).isEqual(to: after ?? [:]))
        }
        for invalid: Any in [123, ["unknown"], ["mode": "myTrio"], "future-mode", ""] {
            defaults.set(invalid, forKey: MyTrioModeStore.key)
            precondition(store.mode == .original)
        }
        print("PASS: missing/invalid mode, repeat changes, reload, feature flags, isolated preferences")
    }
}
