import SwiftUI
import Foundation

enum StatusLevel: String, Codable, CaseIterable, Identifiable {
    case clear
    case busy
    case full
    case closed

    var id: String { rawValue }

    var severity: Int {
        switch self {
        case .clear:
            return 0
        case .busy:
            return 1
        case .full:
            return 2
        case .closed:
            return 3
        }
    }

    func title(for kind: PinKind) -> String {
        switch (self, kind) {
        case (.clear, .gate):
            return "Clear"
        case (.clear, .parking):
            return "Available"
        case (.busy, .gate):
            return "Busy"
        case (.busy, .parking):
            return "Filling Up"
        case (.full, .gate):
            return "Crowded"
        case (.full, .parking):
            return "Full"
        case (.closed, _):
            return "Closed"
        }
    }

    var color: Color {
        switch self {
        case .clear:
            return Color(hex: 0x34C759)
        case .busy:
            return Color(hex: 0xFF9F0A)
        case .full:
            return Color(hex: 0xFF453A)
        case .closed:
            return Color(hex: 0xAF1D2E)
        }
    }

    var systemImage: String {
        switch self {
        case .clear:
            return "checkmark.circle.fill"
        case .busy:
            return "person.2.fill"
        case .full:
            return "person.3.fill"
        case .closed:
            return "xmark.octagon.fill"
        }
    }
}

struct StatusReport: Identifiable, Codable, Hashable {
    var id = UUID()
    var eventId: UUID
    var pinId: UUID
    var level: StatusLevel
    var authorUid: String
    var authorName: String
    var isOrganizer: Bool
    var isGuest: Bool
    var passId: String?
    var createdAt: Date
}

struct PinStatus {
    var level: StatusLevel?
    var confidence: Double
    var reportCount: Int
    var updatedAt: Date?
    var isOfficial: Bool
    var isVerified: Bool

    static let unknown = PinStatus(level: nil, confidence: 0, reportCount: 0, updatedAt: nil, isOfficial: false, isVerified: false)

    var isTrusted: Bool {
        isOfficial || isVerified
    }

    var isBlocking: Bool {
        guard let level else { return false }
        return isTrusted && level.severity >= 2
    }
}

enum StatusEngine {
    static let window: TimeInterval = 90 * 60
    static let officialWindow: TimeInterval = 45 * 60
    static let halfLifeMinutes = 15.0
    static let verifyThreshold = 0.9
    static let cooldown: TimeInterval = 5 * 60

    static func baseTrust(_ report: StatusReport) -> Double {
        if report.isOrganizer {
            return 1.0
        }
        if report.passId != nil {
            return 0.8
        }
        if report.isGuest {
            return 0.3
        }
        return 0.5
    }

    static func reputation(for uid: String, in reports: [StatusReport]) -> Double {
        let official = reports.filter(\.isOrganizer)
        var agree = 0
        var disagree = 0
        for report in reports where report.authorUid == uid && !report.isOrganizer {
            let nearby = official.filter {
                $0.pinId == report.pinId && abs($0.createdAt.timeIntervalSince(report.createdAt)) < 15 * 60
            }
            guard let reference = nearby.min(by: {
                abs($0.createdAt.timeIntervalSince(report.createdAt)) < abs($1.createdAt.timeIntervalSince(report.createdAt))
            }) else { continue }
            if abs(reference.level.severity - report.level.severity) <= 1 {
                agree += 1
            } else {
                disagree += 1
            }
        }
        return min(1.5, max(0.2, 1 + 0.1 * Double(agree) - 0.25 * Double(disagree)))
    }

    static func trust(for report: StatusReport, in reports: [StatusReport]) -> Double {
        report.isOrganizer ? 1.0 : baseTrust(report) * reputation(for: report.authorUid, in: reports)
    }

    static func status(for pinID: UUID, reports: [StatusReport], now: Date = Date()) -> PinStatus {
        let recent = reports.filter { $0.pinId == pinID && now.timeIntervalSince($0.createdAt) < window }
        guard !recent.isEmpty else { return .unknown }

        if let official = recent
            .filter({ $0.isOrganizer && now.timeIntervalSince($0.createdAt) < officialWindow })
            .max(by: { $0.createdAt < $1.createdAt }) {
            return PinStatus(level: official.level, confidence: 1, reportCount: recent.count, updatedAt: official.createdAt, isOfficial: true, isVerified: true)
        }

        var latestByAuthor: [String: StatusReport] = [:]
        for report in recent where !report.isOrganizer {
            if let existing = latestByAuthor[report.authorUid], existing.createdAt >= report.createdAt {
                continue
            }
            latestByAuthor[report.authorUid] = report
        }

        var weights: [StatusLevel: Double] = [:]
        var total = 0.0
        for report in latestByAuthor.values {
            let ageMinutes = max(0, now.timeIntervalSince(report.createdAt) / 60)
            let decay = pow(0.5, ageMinutes / halfLifeMinutes)
            let weight = trust(for: report, in: reports) * decay
            weights[report.level, default: 0] += weight
            total += weight
        }

        guard total > 0, let top = weights.max(by: { $0.value < $1.value }) else { return .unknown }
        return PinStatus(
            level: top.key,
            confidence: top.value / total,
            reportCount: latestByAuthor.count,
            updatedAt: latestByAuthor.values.map(\.createdAt).max(),
            isOfficial: false,
            isVerified: top.value >= verifyThreshold
        )
    }
}

struct StatusBadge: View {
    let status: PinStatus
    let kind: PinKind

    var body: some View {
        let color = status.level?.color ?? VColor.gray
        HStack(spacing: 4) {
            if status.isOfficial {
                Image(systemName: "checkmark.seal.fill")
            } else {
                Image(systemName: status.level?.systemImage ?? "questionmark.circle")
            }
            Text(status.level?.title(for: kind) ?? "No reports")
                .lineLimit(1)
        }
        .font(.system(size: 11.5, weight: .bold))
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(color.opacity(status.isTrusted || status.level == nil ? 0.14 : 0.07), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: status.isTrusted || status.level == nil ? [] : [3, 2]))
                .foregroundStyle(color.opacity(status.isTrusted ? 0 : 0.5))
        )
        .opacity(status.level != nil && !status.isTrusted ? 0.8 : 1)
    }
}

struct LiveStatusRow: View {
    let pin: VenuePin
    let status: PinStatus
    let actionTitle: String
    let onReport: () -> Void

    private var detail: String {
        guard status.level != nil, let updated = status.updatedAt else {
            return "No reports yet — be the first"
        }
        if status.isOfficial {
            return "Official update · \(DateText.relative(updated))"
        }
        let percent = Int((status.confidence * 100).rounded())
        let verified = status.isVerified ? "Verified" : "Unverified"
        return "\(verified) · \(status.reportCount) report\(status.reportCount == 1 ? "" : "s") · \(percent)% agree · \(DateText.relative(updated))"
    }

    var body: some View {
        HStack(spacing: 12) {
            PinBadge(kind: pin.kind, size: 32)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(pin.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(VColor.text)
                        .lineLimit(1)
                    StatusBadge(status: status, kind: pin.kind)
                }
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(VColor.gray)
                    .lineLimit(2)
            }
            Spacer(minLength: 6)
            Button(actionTitle, action: onReport)
                .buttonStyle(PillButtonStyle())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

struct LiveStatusPanel: View {
    @Environment(AppState.self) private var appState
    let pins: [VenuePin]
    var actionTitle = "Report"
    let onReport: (VenuePin) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(spacing: 0) {
                if pins.isEmpty {
                    EmptyHint("No parking or gate pins assigned.")
                }
                ForEach(Array(pins.enumerated()), id: \.element.id) { index, pin in
                    LiveStatusRow(
                        pin: pin,
                        status: StatusEngine.status(for: pin.id, reports: appState.statusReports, now: context.date),
                        actionTitle: actionTitle
                    ) {
                        onReport(pin)
                    }
                    if index < pins.count - 1 {
                        Rectangle().fill(VColor.hair).frame(height: 1)
                    }
                }
            }
            .vCard(radius: 18)
        }
    }
}

struct GateAdvisoryBanner: View {
    let gate: VenuePin
    let status: PinStatus
    let alternative: VenuePin?
    let extraMeters: Double?
    let onNavigate: () -> Void

    var body: some View {
        let level = status.level ?? .full
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: level == .closed ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(level.color)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(gate.name) is \(level.title(for: .gate).lowercased())")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(VColor.text)
                    if let alternative {
                        Text("Use \(alternative.name) instead\(extraMeters.map { $0 > 30 ? " · about \(Geo.formatDistance($0)) further" : "" } ?? "").")
                            .font(.system(size: 12.5))
                            .foregroundStyle(VColor.gray)
                    } else {
                        Text("No clear alternative gate right now. Follow staff instructions.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(VColor.gray)
                    }
                    Text(status.isOfficial ? "Confirmed by organizer" : "Verified by \(status.reportCount) attendee report\(status.reportCount == 1 ? "" : "s")")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(level.color)
                }
            }
            if alternative != nil {
                Button(action: onNavigate) {
                    Label("Reroute to \(alternative?.name ?? "")", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                }
                .buttonStyle(FilledActionStyle(fill: level.color, foreground: .white))
            }
        }
        .padding(14)
        .background(level.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(level.color.opacity(0.35), lineWidth: 1))
    }
}

struct StatusReportSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let pin: VenuePin
    @State private var selected: StatusLevel?
    @State private var isSubmitting = false

    var body: some View {
        let isOrganizer = appState.currentUser?.role == .organizer
        let tier = appState.trustTier(for: pin.eventId)
        let cooldown = appState.cooldownRemaining(for: pin.id)

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    PinBadge(kind: pin.kind, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isOrganizer ? "Set Official Status" : "Report Live Status")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(VColor.text)
                        Text(pin.name)
                            .font(.system(size: 13.5))
                            .foregroundStyle(VColor.gray)
                    }
                }
                .padding(.top, 26)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(StatusLevel.allCases) { level in
                        let active = selected == level
                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                                selected = level
                            }
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: level.systemImage)
                                    .font(.system(size: 22, weight: .semibold))
                                Text(level.title(for: pin.kind))
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .foregroundStyle(active ? Color.white : level.color)
                            .background(active ? level.color : level.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(PressableStyle(scale: 0.96))
                    }
                }
                .padding(.top, 18)
                .sensoryFeedback(.selection, trigger: selected)

                HStack(spacing: 8) {
                    Image(systemName: isOrganizer ? "checkmark.seal.fill" : "shield.lefthalf.filled")
                        .foregroundStyle(VColor.accent)
                    Text(isOrganizer
                         ? "Official status overrides attendee reports for 45 minutes."
                         : "Your report weight: \(tier.label) · ×\(String(format: "%.2f", tier.weight))")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(VColor.gray)
                }
                .padding(.top, 16)

                if !isOrganizer {
                    Text("Reports fade over 15 minutes. A status shows as verified once trusted reports outweigh the rest.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(VColor.gray)
                        .padding(.top, 6)
                }

                if let cooldown {
                    Label("You can report this \(pin.kind.title.lowercased()) again in \(Int((cooldown / 60).rounded(.up))) min", systemImage: "clock")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(VColor.warn)
                        .padding(.top, 10)
                }

                Button(action: submit) {
                    if isSubmitting {
                        ProgressView()
                    } else {
                        Label(isOrganizer ? "Publish Official Status" : "Submit Report", systemImage: "antenna.radiowaves.left.and.right")
                    }
                }
                .buttonStyle(.vPrimary)
                .disabled(selected == nil || isSubmitting || cooldown != nil)
                .padding(.top, 18)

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
        guard let selected else { return }
        isSubmitting = true
        Task {
            let success = await appState.submitStatus(pin: pin, level: selected)
            isSubmitting = false
            if success {
                dismiss()
            }
        }
    }
}
