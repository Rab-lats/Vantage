import SwiftUI

enum AttendeeRoute: Hashable {
    case pass(UUID)
    case seat(UUID)
    case parking(UUID)
    case profile
}

struct ReviewTarget: Identifiable {
    let id: String
    let title: String
}

struct AttendeeHomeView: View {
    @Environment(AppState.self) private var appState
    @Environment(LocationManager.self) private var locationManager
    @State private var path: [AttendeeRoute] = []
    @State private var showScanner = false
    @State private var showLocationPrompt = false

    private let peek: CGFloat = 66
    private let cardHeight: CGFloat = 232

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .bottom) {
                VColor.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    header
                    ScrollView {
                        walletStack
                    }
                    .scrollIndicators(.hidden)
                }

                scanButton
                    .padding(.bottom, 24)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: AttendeeRoute.self) { route in
                switch route {
                case .pass(let id):
                    PassDetailMapView(passID: id)
                case .seat(let id):
                    SeatLocatorView(passID: id)
                case .parking(let id):
                    ParkingFinderView(passID: id)
                case .profile:
                    ProfileView()
                }
            }
        }
        .tint(VColor.accent)
        .fullScreenCover(isPresented: $showScanner) {
            QRScannerView { pass in
                showScanner = false
                path = [.pass(pass.id)]
            }
            .toastHost()
        }
        .overlay {
            if showLocationPrompt {
                LocationPermissionPrompt {
                    appState.markLocationPromptSeen()
                    locationManager.requestPermission()
                    showLocationPrompt = false
                } onNotNow: {
                    appState.markLocationPromptSeen()
                    showLocationPrompt = false
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: showLocationPrompt)
        .task {
            if locationManager.isAuthorized {
                locationManager.requestPermission()
                return
            }
            guard !appState.hasSeenLocationPrompt, locationManager.authorization == .notDetermined else { return }
            try? await Task.sleep(for: .seconds(0.8))
            showLocationPrompt = true
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Vantage")
                .font(.system(size: 34, weight: .bold))
                .tracking(-0.7)
                .foregroundStyle(VColor.text)
            Spacer()
            CircleIconButton(systemName: appState.isDarkMode ? "sun.max.fill" : "moon.fill") {
                appState.toggleDarkMode()
            }
            Button {
                path.append(.profile)
            } label: {
                AvatarView(initial: appState.currentUser?.initial ?? "G", size: 38)
            }
            .buttonStyle(PressableStyle(scale: 0.92))
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var walletStack: some View {
        let passes = appState.walletPasses
        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel(passes.isEmpty ? "My Passes" : "My Passes · \(passes.count)")

            if passes.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "ticket")
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(VColor.gray)
                    Text("No passes yet")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(VColor.text)
                    Text("Tap Scan Pass to add your first event pass.")
                        .font(.system(size: 14))
                        .foregroundStyle(VColor.gray)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 80)
            } else {
                ZStack(alignment: .top) {
                    ForEach(Array(passes.enumerated()), id: \.element.id) { index, pass in
                        Button {
                            path.append(.pass(pass.id))
                        } label: {
                            WalletPassCard(pass: pass)
                                .frame(height: cardHeight)
                        }
                        .buttonStyle(PressableStyle())
                        .contextMenu {
                            Button(role: .destructive) {
                                appState.removeFromWallet(id: pass.id)
                            } label: {
                                Label("Remove from Wallet", systemImage: "trash")
                            }
                        }
                        .offset(y: CGFloat(index) * peek)
                        .zIndex(Double(index))
                    }
                }
                .frame(height: CGFloat(passes.count - 1) * peek + cardHeight, alignment: .top)

                Text("Tap a pass for your parking, gate and seat. Long-press to remove.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(VColor.gray)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 140)
        .animation(.spring(response: 0.45, dampingFraction: 0.82), value: passes.map(\.id))
    }

    private var scanButton: some View {
        Button {
            showScanner = true
        } label: {
            Label("Scan Pass", systemImage: "qrcode.viewfinder")
                .font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 26)
                .padding(.vertical, 15)
                .foregroundStyle(VColor.primaryButtonText)
                .background(VColor.primaryButton, in: Capsule())
                .shadow(color: .black.opacity(0.28), radius: 13, y: 12)
        }
        .buttonStyle(PressableStyle(scale: 0.94))
    }
}

struct WalletPassCard: View {
    @Environment(AppState.self) private var appState
    let pass: Pass

    var body: some View {
        let event = appState.event(id: pass.eventId)
        let gate = appState.pin(id: pass.gatePinId)

        VStack(alignment: .leading, spacing: 0) {
            Text(event?.issuer ?? "EVENT PASS")
                .font(.system(size: 10.5, weight: .bold))
                .tracking(1.15)
                .opacity(0.62)
                .lineLimit(1)

            Text(event?.name ?? "Event Pass")
                .font(.system(size: 23, weight: .heavy))
                .tracking(-0.46)
                .lineLimit(1)
                .padding(.top, 9)
                .padding(.bottom, 2)

            Text(pass.ticketType)
                .font(.system(size: 13.5, weight: .medium))
                .opacity(0.78)
                .lineLimit(1)

            HStack(alignment: .top, spacing: 22) {
                meta("Date", event?.shortDate ?? "—")
                meta("Section", pass.section)
                meta("Seat", pass.seat)
            }
            .padding(.top, 16)

            TicketDivider()
                .padding(.vertical, 12)

            HStack {
                Text("\(gate?.name ?? "Gate TBA") · Row \(pass.row)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .opacity(0.82)
                    .lineLimit(1)
                Spacer()
                QRCodeImage(payload: pass.passId)
                    .padding(5)
                    .frame(width: 44, height: 44)
                    .background(.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                pass.theme.gradient
                RadialGradient(colors: [.white.opacity(0.14), .clear], center: .topTrailing, startRadius: 0, endRadius: 260)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.32), radius: 15, y: 14)
    }

    private func meta(_ key: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(key.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.7)
                .opacity(0.58)
            Text(value)
                .font(.system(size: 14, weight: .bold))
                .lineLimit(1)
        }
    }
}

struct LocationPermissionPrompt: View {
    let onAllow: () -> Void
    let onNotNow: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Image(systemName: "location.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 60, height: 60)
                    .background(VColor.avatar, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.bottom, 16)

                Text("Allow Location Access")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(VColor.text)
                    .padding(.bottom, 8)

                Text("We use your location to find nearby parking and help you navigate to your gate and seat.")
                    .font(.system(size: 14))
                    .foregroundStyle(VColor.gray)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .padding(.bottom, 22)

                Button("Allow", action: onAllow)
                    .buttonStyle(.vPrimary)

                Button("Not Now", action: onNotNow)
                    .buttonStyle(.vSecondary)
                    .padding(.top, 10)
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 22)
            .frame(maxWidth: 340)
            .background(VColor.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(26)
        }
    }
}

struct ProfileView: View {
    @Environment(AppState.self) private var appState
    @State private var reviewTarget: ReviewTarget?
    @State private var confirmReset = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                profileHeader

                SectionLabel("Appearance")
                    .padding(.top, 22)
                    .padding(.bottom, 10)

                HStack(spacing: 12) {
                    Image(systemName: "moon.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(
                            LinearGradient(colors: [Color(hex: 0x3A3A3F), Color(hex: 0x1C1C1E)], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Dark Mode")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(VColor.text)
                        Text("Easier on the eyes at night events")
                            .font(.system(size: 12))
                            .foregroundStyle(VColor.gray)
                    }
                    Spacer()
                    Toggle("Dark Mode", isOn: Binding(
                        get: { appState.isDarkMode },
                        set: { appState.setDarkMode($0) }
                    ))
                    .labelsHidden()
                    .tint(VColor.success)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .liquidGlass(radius: 16)

                SectionLabel("Previous Events")
                    .padding(.top, 22)
                    .padding(.bottom, 10)

                VStack(spacing: 12) {
                    ForEach(appState.pastEvents) { event in
                        PastEventRow(event: event, reviewed: appState.hasReviewed(targetID: event.id)) {
                            reviewTarget = ReviewTarget(id: event.id, title: event.title)
                        }
                    }
                }

                Button {
                    appState.signOut()
                } label: {
                    Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                }
                .buttonStyle(.vSecondary)
                .padding(.top, 18)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 60)
        }
        .scrollIndicators(.hidden)
        .background(VColor.background.ignoresSafeArea())
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $reviewTarget) { target in
            ReviewComposerSheet(target: target)
        }
        .alert("Reset demo data?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) {
                appState.resetDemoData()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Events, pins, passes and reviews return to the seeded demo state.")
        }
    }

    private var profileHeader: some View {
        let reviews = appState.myReviews
        let average = reviews.isEmpty ? "—" : String(format: "%.1f", Double(reviews.map(\.rating).reduce(0, +)) / Double(reviews.count))

        return VStack(spacing: 0) {
            AvatarView(initial: appState.currentUser?.initial ?? "G", size: 72)
                .shadow(color: Color(hex: 0x4A63E8, opacity: 0.35), radius: 10, y: 8)
                .padding(.bottom, 12)
            Text(appState.currentUser?.name ?? "Guest User")
                .font(.system(size: 20, weight: .heavy))
                .foregroundStyle(VColor.text)
            Text(appState.currentUser?.email ?? "")
                .font(.system(size: 13.5))
                .foregroundStyle(VColor.gray)
                .padding(.top, 2)
            Rectangle()
                .fill(VColor.hair)
                .frame(height: 1)
                .padding(.top, 18)
            HStack(spacing: 30) {
                stat("\(appState.walletPasses.count)", "Passes")
                stat("\(reviews.count)", "Reviews")
                stat(average, "Avg Rating")
            }
            .padding(.top, 16)
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity)
        .liquidGlass(radius: 28)
        .padding(.top, 8)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 19, weight: .heavy))
                .foregroundStyle(VColor.text)
            Text(label.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(VColor.gray)
        }
    }
}

struct PastEventRow: View {
    let event: PastEvent
    let reviewed: Bool
    let onReview: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(event.theme.swatch)
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(VColor.text)
                Text("\(event.venue) · \(DateText.format(event.date, "dd MMM yyyy").uppercased())")
                    .font(.system(size: 12.5))
                    .foregroundStyle(VColor.gray)
                    .padding(.top, 1)
                HStack {
                    Text("★ \(String(format: "%.1f", event.rating))")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(Color(hex: 0xC99200))
                    Spacer()
                    Button(reviewed ? "✓ Reviewed" : "Write Review", action: onReview)
                        .buttonStyle(PillButtonStyle(done: reviewed))
                }
                .padding(.top, 10)
            }
        }
        .padding(14)
        .vCard(radius: 22)
    }
}

struct ReviewCard: View {
    let review: Review

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                AvatarView(initial: review.initial, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(review.authorName)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(VColor.text)
                    Text(DateText.relative(review.createdAt))
                        .font(.system(size: 11.5))
                        .foregroundStyle(VColor.gray)
                }
                Spacer()
                Text(String(repeating: "★", count: review.rating) + String(repeating: "☆", count: max(0, 5 - review.rating)))
                    .font(.system(size: 13))
                    .foregroundStyle(VColor.star)
            }
            Text(review.text)
                .font(.system(size: 13.5))
                .foregroundStyle(VColor.bodyText)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vCard(radius: 16)
    }
}

struct ReviewComposerSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let target: ReviewTarget
    @State private var rating = 0
    @State private var text = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Text("Rate \(target.title)")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(VColor.text)
                    .multilineTextAlignment(.center)
                    .padding(.top, 26)
                Text("Share your experience with the community")
                    .font(.system(size: 13.5))
                    .foregroundStyle(VColor.gray)
                    .padding(.top, 4)

                HStack(spacing: 10) {
                    ForEach(1...5, id: \.self) { value in
                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) {
                                rating = value
                            }
                        } label: {
                            Image(systemName: "star.fill")
                                .font(.system(size: 34))
                                .foregroundStyle(value <= rating ? VColor.star : Color(hex: 0xD8D8DC))
                                .scaleEffect(value <= rating ? 1.1 : 1)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 20)
                .sensoryFeedback(.selection, trigger: rating)

                TextField("What went well? Any tips on gates, parking or food counters?", text: $text, axis: .vertical)
                    .lineLimit(3...6)
                    .font(.system(size: 14))
                    .padding(14)
                    .background(VColor.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(VColor.hair, lineWidth: 1))

                Button(action: submit) {
                    Label("Post Review", systemImage: "paperplane.fill")
                }
                .buttonStyle(.vPrimary)
                .padding(.top, 14)

                Button("Cancel") {
                    dismiss()
                }
                .buttonStyle(FilledActionStyle(fill: VColor.fill, foreground: VColor.text))
                .padding(.top, 10)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.regularMaterial)
        .toastHost()
    }

    private func submit() {
        guard rating > 0 else {
            appState.showToast("Please select a star rating", icon: "star")
            return
        }
        appState.addReview(targetID: target.id, rating: rating, text: text)
        dismiss()
        appState.showToast("Review posted — thank you!", icon: "star.fill")
    }
}
