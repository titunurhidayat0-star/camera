import SwiftUI

@main
struct LumoraApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
        }
    }
}

enum Theme {
    static let accent = Color(red: 1.0, green: 0.76, blue: 0.34)      // amber
    static let accentDeep = Color(red: 1.0, green: 0.46, blue: 0.28)  // coral
    static let record = Color(red: 1.0, green: 0.27, blue: 0.23)
    static let panel = Color.white.opacity(0.08)
    static let spring = Animation.spring(response: 0.34, dampingFraction: 0.78)
    static let snappy = Animation.spring(response: 0.24, dampingFraction: 0.86)
}
