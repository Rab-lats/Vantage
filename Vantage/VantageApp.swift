import SwiftUI
import FirebaseCore
import GoogleSignIn

@main
struct VantageApp: App {
    @State private var appState: AppState
    @State private var locationManager = LocationManager()

    init() {
        FirebaseApp.configure()
        _appState = State(initialValue: AppState())
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .environment(locationManager)
                .preferredColorScheme(appState.isDarkMode ? .dark : .light)
                .onOpenURL { url in
                    GIDSignIn.sharedInstance.handle(url)
                }
        }
    }
}
