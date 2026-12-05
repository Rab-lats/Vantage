import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(uiColor: UIColor(hex: hex, alpha: CGFloat(opacity)))
    }

    static func adaptive(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: dark, alpha: darkAlpha)
                : UIColor(hex: light, alpha: lightAlpha)
        })
    }
}

enum VColor {
    static let ink = Color(hex: 0x222224)
    static let gray = Color(hex: 0x8E8E93)
    static let grayLight = Color(hex: 0xC7C7CC)
    static let accent = Color(hex: 0x5B7CFF)
    static let accent2 = Color(hex: 0x8A5BFF)
    static let success = Color(hex: 0x34C759)
    static let warn = Color(hex: 0xFF9F0A)
    static let star = Color(hex: 0xFFB300)
    static let mapDark = Color(hex: 0x141417)
    static let loginBase = Color(hex: 0x0B0B0D)
    static let background = Color.adaptive(light: 0xF5F5F7, dark: 0x161414)
    static let card = Color.adaptive(light: 0xFFFFFF, dark: 0x1C1C1E)
    static let fill = Color.adaptive(light: 0xF5F5F7, dark: 0x0B0B0D)
    static let text = Color.adaptive(light: 0x000000, dark: 0xF5F5F7)
    static let bodyText = Color.adaptive(light: 0x3A3A3F, dark: 0xD1D1D6)
    static let doneText = Color.adaptive(light: 0x1A8F45, dark: 0x34C759)
    static let primaryButton = Color.adaptive(light: 0x222224, dark: 0xFFFFFF)
    static let primaryButtonText = Color.adaptive(light: 0xFFFFFF, dark: 0x000000)
    static let hair = Color.adaptive(light: 0x3C3C43, dark: 0xFFFFFF, lightAlpha: 0.12, darkAlpha: 0.08)
    static let iconFill = Color.adaptive(light: 0x787880, dark: 0xFFFFFF, lightAlpha: 0.12, darkAlpha: 0.14)
    static let avatar = LinearGradient(colors: [Color(hex: 0x6A8BFF), Color(hex: 0x4A63E8)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let brand = LinearGradient(colors: [Color(hex: 0x8A5BFF), Color(hex: 0x5B7CFF)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let route = LinearGradient(colors: [Color(hex: 0x5B7CFF), Color(hex: 0x8A5BFF)], startPoint: .leading, endPoint: .trailing)
    static let lotColors: [Color] = [Color(hex: 0x4A63E8), Color(hex: 0x22A34E), Color(hex: 0x7C4FE0), Color(hex: 0xE0973F)]
}

extension PassTheme {
    var colors: [Color] {
        switch self {
        case .cosmic:
            return [Color(hex: 0x7A3EA1), Color(hex: 0x3A2B6B), Color(hex: 0x17102C)]
        case .emerald:
            return [Color(hex: 0x1F7A68), Color(hex: 0x0F3D3E), Color(hex: 0x071F20)]
        case .crimson:
            return [Color(hex: 0xA3182A), Color(hex: 0x3D0F14), Color(hex: 0x180508)]
        }
    }

    var gradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: colors[0], location: 0),
                .init(color: colors[1], location: 0.58),
                .init(color: colors[2], location: 1)
            ],
            startPoint: UnitPoint(x: 0.2, y: 0),
            endPoint: UnitPoint(x: 0.8, y: 1)
        )
    }

    var swatch: LinearGradient {
        LinearGradient(colors: [colors[0], colors[1]], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension PinKind {
    var color: Color { Color(hex: colorHex) }
}

struct FilledActionStyle: ButtonStyle {
    var fill: Color = VColor.primaryButton
    var foreground: Color = VColor.primaryButtonText
    var stroke: Color = .clear

    func makeBody(configuration: Configuration) -> some View {
        ActionButtonBody(configuration: configuration, fill: fill, foreground: foreground, stroke: stroke)
    }
}

private struct ActionButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let fill: Color
    let foreground: Color
    let stroke: Color
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.system(size: 15.5, weight: .semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .foregroundStyle(foreground)
            .background(fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(stroke, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == FilledActionStyle {
    static var vPrimary: FilledActionStyle { FilledActionStyle() }
    static var vSecondary: FilledActionStyle { FilledActionStyle(fill: VColor.card, foreground: VColor.text, stroke: VColor.hair) }
}

struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.985

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct PillButtonStyle: ButtonStyle {
    var done = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .bold))
            .lineLimit(1)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .foregroundStyle(done ? VColor.doneText : VColor.text)
            .background(done ? Color(hex: 0x34C759, opacity: 0.16) : VColor.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(done ? Color(hex: 0x34C759, opacity: 0.3) : VColor.hair, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct CircleIconButton: View {
    let systemName: String
    var onDark = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 38, height: 38)
                .foregroundStyle(onDark ? Color.white : VColor.text)
                .background(onDark ? Color.white.opacity(0.14) : VColor.iconFill, in: Circle())
        }
        .buttonStyle(PressableStyle(scale: 0.92))
    }
}

struct SectionLabel: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 13, weight: .semibold))
            .tracking(1.0)
            .foregroundStyle(VColor.gray)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

struct EmptyHint: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(VColor.gray)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)
            .padding(.horizontal, 10)
    }
}

struct InfoRow: View {
    let key: String
    let value: String
    var showsDivider = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(key)
                    .foregroundStyle(VColor.gray)
                Spacer(minLength: 16)
                Text(value)
                    .fontWeight(.semibold)
                    .foregroundStyle(VColor.text)
                    .multilineTextAlignment(.trailing)
            }
            .font(.system(size: 14.5))
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            if showsDivider {
                Rectangle().fill(VColor.hair).frame(height: 1)
            }
        }
    }
}

struct AvatarView: View {
    let initial: String
    var size: CGFloat = 38

    var body: some View {
        Text(initial)
            .font(.system(size: size * 0.4, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(VColor.avatar, in: Circle())
    }
}

struct PinBadge: View {
    let kind: PinKind
    var label: String?
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            Circle()
                .fill(kind.color)
                .frame(width: size, height: size)
                .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
                .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
            if let label {
                Text(label)
                    .font(.system(size: size * 0.4, weight: .heavy))
                    .foregroundStyle(.white)
            } else {
                Image(systemName: kind.systemImage)
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
    }
}

struct HLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

struct TicketDivider: View {
    var notchColor: Color = VColor.background
    var horizontalBleed: CGFloat = 22

    var body: some View {
        ZStack {
            HLine()
                .stroke(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .foregroundStyle(.white.opacity(0.24))
                .frame(height: 1.5)
                .padding(.horizontal, 14)
            HStack {
                Circle().fill(notchColor).frame(width: 18, height: 18).offset(x: -9)
                Spacer()
                Circle().fill(notchColor).frame(width: 18, height: 18).offset(x: 9)
            }
        }
        .frame(height: 18)
        .padding(.horizontal, -horizontalBleed)
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct LiquidGlass: ViewModifier {
    let radius: CGFloat
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        .white.opacity(scheme == .dark ? 0.06 : 0.45),
                                        .clear,
                                        .clear,
                                        .white.opacity(0.12)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    )
            }
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(.white.opacity(scheme == .dark ? 0.14 : 0.6), lineWidth: 1)
            )
            .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.14), radius: 17, y: 10)
    }
}

extension View {
    func vCard(radius: CGFloat = 22) -> some View {
        background(VColor.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(VColor.hair, lineWidth: 1))
    }

    func liquidGlass(radius: CGFloat = 26) -> some View {
        modifier(LiquidGlass(radius: radius))
    }

    func toastHost() -> some View {
        modifier(ToastHost())
    }
}

struct ToastView: View {
    let message: ToastMessage

    var body: some View {
        HStack(spacing: 9) {
            if let icon = message.icon {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
            }
            Text(message.text)
                .font(.system(size: 13.5, weight: .semibold))
                .lineLimit(2)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
        .background(Color(hex: 0x141414, opacity: 0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
        .padding(.horizontal, 24)
        .allowsHitTesting(false)
    }
}

struct ToastHost: ViewModifier {
    @Environment(AppState.self) private var appState

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let toast = appState.toast {
                    ToastView(message: toast)
                        .padding(.bottom, 28)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .id(toast.id)
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appState.toast)
    }
}
