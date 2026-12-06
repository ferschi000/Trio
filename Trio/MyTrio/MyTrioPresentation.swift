import SwiftUI

struct MyTrioTheme {
    let features: MyTrioFeatures

    var darkBackground: Color { features.customTheme ? Color("MyTrioBackground_DarkBlue") : .bgDarkBlue }
    var darkerBackground: Color { features.customTheme ? Color("MyTrioBackground_DarkerDarkBlue") : .bgDarkerDarkBlue }
    var tabBar: Color { features.customTheme ? Color("MyTrioTabBar") : .tabBar }
    var accent: Color? { features.customTheme ? Color("MyTrioAccentColor") : nil }
}

struct MyTrioModeSection: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        Section {
            Picker("App-Verhalten", selection: Binding(
                get: { appState.myTrioMode },
                set: { appState.setMyTrioMode($0) }
            )) {
                Text("Original Trio").tag(MyTrioMode.original)
                Text("myTrio").tag(MyTrioMode.myTrio)
            }
        } footer: {
            Text("Wechselt nur Darstellung und Komfortfunktionen. Therapie und Geräteverbindungen bleiben gleich.")
        }
        .listRowBackground(Color.chart)
    }
}
