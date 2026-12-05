import SwiftUI

struct LoginView: View {
    @Environment(AppState.self) private var appState
    @State private var role: UserRole = .attendee
    @State private var email = ""
    @State private var password = ""
    @State private var errorText: String?
    @State private var isLoading = false
    @State private var loadingText = "Signing in…"
    @FocusState private var focusedField: Field?
    @Namespace private var roleNamespace

    enum Field {
        case email
        case password
    }

    var body: some View {
        ZStack {
            LoginBackground()

            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 64)

                    Text("V")
                        .font(.system(size: 28, weight: .black))
                        .foregroundStyle(.white)
                        .frame(width: 66, height: 66)
                        .background(VColor.brand, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: VColor.accent.opacity(0.45), radius: 17, y: 14)
                        .padding(.bottom, 20)

                    Text("Vantage")
                        .font(.system(size: 30, weight: .heavy))
                        .tracking(-0.6)
                        .foregroundStyle(.white)
                        .padding(.bottom, 10)

                    Text("Your last-mile companion for every event — from parking, to gate, to seat.")
                        .font(.system(size: 14.5))
                        .foregroundStyle(Color(hex: 0xA1A1A6))
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .frame(maxWidth: 280)
                        .padding(.bottom, 28)

                    rolePicker
                        .padding(.bottom, 14)

                    Group {
                        if role == .attendee {
                            attendeeCard
                                .transition(.asymmetric(insertion: .move(edge: .leading).combined(with: .opacity), removal: .opacity))
                        } else {
                            organizerCard
                                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity)
                    .liquidGlass(radius: 26)

                    termsText
                        .padding(.top, 26)

                    Spacer(minLength: 40)
                }
                .padding(.horizontal, 26)
                .frame(maxWidth: 460)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)

            if isLoading {
                ZStack {
                    Color.black.opacity(0.6)
                        .background(.ultraThinMaterial)
                        .ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView()
                            .controlSize(.large)
                            .tint(.white)
                        Text(loadingText)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: role)
        .animation(.easeInOut(duration: 0.25), value: isLoading)
        .animation(.easeInOut(duration: 0.2), value: errorText)
        .environment(\.colorScheme, .dark)
    }

    private var rolePicker: some View {
        HStack(spacing: 4) {
            ForEach(UserRole.allCases) { item in
                Button {
                    role = item
                    errorText = nil
                    focusedField = nil
                } label: {
                    Label(item.title, systemImage: item.systemImage)
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(role == item ? Color.black : Color.white.opacity(0.75))
                        .background {
                            if role == item {
                                Capsule()
                                    .fill(.white)
                                    .matchedGeometryEffect(id: "role", in: roleNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            Capsule()
                .fill(.white.opacity(0.08))
                .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 1))
        )
    }

    private var attendeeCard: some View {
        VStack(spacing: 0) {
            Button(action: googleSignIn) {
                HStack(spacing: 10) {
                    GoogleMark()
                    Text("Continue with Google")
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(hex: 0x1F1F1F))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 7, y: 4)
            }
            .buttonStyle(PressableStyle(scale: 0.97))
            .padding(.bottom, 12)

            OrDivider()
                .padding(.bottom, 14)

            Button(action: guest) {
                Text("Continue as Guest")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1))
            }
            .buttonStyle(PressableStyle(scale: 0.97))
        }
    }

    private var organizerCard: some View {
        VStack(spacing: 12) {
            fieldShell(icon: "envelope.fill") {
                TextField("", text: $email, prompt: Text("Organizer email").foregroundStyle(Color(hex: 0x8E8E93)))
                    .focused($focusedField, equals: .email)
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .onSubmit { focusedField = .password }
            }

            fieldShell(icon: "lock.fill") {
                SecureField("", text: $password, prompt: Text("Password").foregroundStyle(Color(hex: 0x8E8E93)))
                    .focused($focusedField, equals: .password)
                    .textContentType(.password)
                    .submitLabel(.go)
                    .onSubmit(organizerSignIn)
            }

            if let errorText {
                Label(errorText, systemImage: "exclamationmark.circle.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xFF6B6B))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }

            Button(action: organizerSignIn) {
                Text("Sign In as Organizer")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(VColor.brand, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: VColor.accent.opacity(0.35), radius: 10, y: 6)
            }
            .buttonStyle(PressableStyle(scale: 0.97))

            OrDivider()

            Button(action: demoOrganizer) {
                Label("Demo Organizer Login", systemImage: "bolt.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x1F1F1F))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(PressableStyle(scale: 0.97))

            Text("One tap — signs in as \(DemoData.organizerEmail)")
                .font(.system(size: 11.5))
                .foregroundStyle(Color(hex: 0x8E8E93))
        }
    }

    private var termsText: some View {
        (Text("By continuing you agree to Vantage's ")
            + Text("Terms").underline()
            + Text(" & ")
            + Text("Privacy Policy").underline())
            .font(.system(size: 11.5))
            .foregroundStyle(Color(hex: 0x6F6F75))
            .multilineTextAlignment(.center)
            .frame(maxWidth: 280)
    }

    private func fieldShell<Content: View>(icon: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color(hex: 0x8E8E93))
                .frame(width: 18)
            content()
                .font(.system(size: 15))
                .foregroundStyle(.white)
                .tint(VColor.accent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))
    }

    private func googleSignIn() {
        run("Signing in with Google…") {
            try await appState.signInWithGoogle()
        }
    }

    private func guest() {
        run("Starting guest session…") {
            try await appState.continueAsGuest()
        }
    }

    private func organizerSignIn() {
        let trimmedEmail = email.trimmed
        guard trimmedEmail.contains("@"), trimmedEmail.contains(".") else {
            errorText = "Enter a valid organizer email."
            return
        }
        guard password.count >= 6 else {
            errorText = "Password must be at least 6 characters."
            return
        }
        errorText = nil
        focusedField = nil
        let enteredPassword = password
        run("Verifying organizer…") {
            try await appState.signInOrganizer(email: trimmedEmail, password: enteredPassword)
        }
    }

    private func demoOrganizer() {
        errorText = nil
        focusedField = nil
        run("Opening organizer console…") {
            try await appState.demoOrganizerLogin()
        }
    }

    private func run(_ text: String, operation: @escaping @MainActor () async throws -> Void) {
        loadingText = text
        isLoading = true
        Task { @MainActor in
            do {
                try await operation()
                password = ""
            } catch {
                let nsError = error as NSError
                if nsError.domain == "com.google.GIDSignIn", nsError.code == -5 {
                    errorText = nil
                } else {
                    errorText = error.localizedDescription
                    appState.showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill")
                }
            }
            isLoading = false
        }
    }
}

private struct LoginBackground: View {
    var body: some View {
        ZStack {
            VColor.loginBase
            RadialGradient(colors: [VColor.accent.opacity(0.38), .clear], center: UnitPoint(x: 0.18, y: 0.12), startRadius: 0, endRadius: 380)
            RadialGradient(colors: [VColor.accent2.opacity(0.32), .clear], center: UnitPoint(x: 0.88, y: 0.78), startRadius: 0, endRadius: 380)
            RadialGradient(colors: [.white.opacity(0.05), .clear], center: UnitPoint(x: 0.5, y: 1), startRadius: 0, endRadius: 300)
        }
        .ignoresSafeArea()
    }
}

private struct OrDivider: View {
    var body: some View {
        HStack(spacing: 10) {
            Rectangle().fill(.white.opacity(0.14)).frame(height: 1)
            Text("or")
                .font(.system(size: 12))
                .foregroundStyle(Color(hex: 0x8E8E93))
            Rectangle().fill(.white.opacity(0.14)).frame(height: 1)
        }
    }
}

private struct GoogleMark: View {
    var body: some View {
        Text("G")
            .font(.system(size: 18, weight: .bold, design: .rounded))
            .foregroundStyle(
                AngularGradient(
                    colors: [Color(hex: 0xEA4335), Color(hex: 0xFBBC05), Color(hex: 0x34A853), Color(hex: 0x4285F4), Color(hex: 0xEA4335)],
                    center: .center
                )
            )
            .frame(width: 19, height: 19)
    }
}
