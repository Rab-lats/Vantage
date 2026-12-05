import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        ZStack {
            if appState.isAuthResolving {
                ZStack {
                    VColor.loginBase.ignoresSafeArea()
                    VStack(spacing: 18) {
                        Text("V")
                            .font(.system(size: 28, weight: .black))
                            .foregroundStyle(.white)
                            .frame(width: 66, height: 66)
                            .background(VColor.brand, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        ProgressView()
                            .tint(.white)
                    }
                }
                .transition(.opacity)
            } else if let user = appState.currentUser {
                switch user.role {
                case .attendee:
                    AttendeeHomeView()
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                case .organizer:
                    OrganizerDashboardView()
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            } else {
                LoginView()
                    .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: appState.currentUser)
        .animation(.easeInOut(duration: 0.3), value: appState.isAuthResolving)
        .toastHost()
    }
}
