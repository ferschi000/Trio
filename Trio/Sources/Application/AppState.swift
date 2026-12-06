import Foundation
import Observation
import SwiftUI
import UIKit

@Observable class AppState {
    private let myTrioModeStore = MyTrioModeStore()
    private(set) var myTrioMode = MyTrioModeStore().mode

    // Deliberately session-only so a failed forecast cannot re-enable itself on relaunch.
    var myTrioPredictionEnabled = false

    var showsMyTrioPrediction: Bool {
        myTrioMode.features.experimentalPrediction && myTrioPredictionEnabled
    }

    var myTrioTheme: MyTrioTheme { MyTrioTheme(features: myTrioMode.features) }

    func setMyTrioMode(_ mode: MyTrioMode) {
        guard mode != myTrioMode else { return }
        myTrioPredictionEnabled = false
        myTrioModeStore.save(mode)
        myTrioMode = mode
    }

    func trioBackgroundColor(for colorScheme: ColorScheme) -> LinearGradient {
        colorScheme == .dark
            ? LinearGradient(
                gradient: Gradient(colors: [myTrioTheme.darkBackground, myTrioTheme.darkerBackground]),
                startPoint: .top,
                endPoint: .bottom
            )
            : LinearGradient(
                gradient: Gradient(colors: [Color.gray.opacity(0.1)]),
                startPoint: .top,
                endPoint: .bottom
            )
    }
}
