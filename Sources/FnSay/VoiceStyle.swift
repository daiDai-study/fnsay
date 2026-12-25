import SwiftUI

enum VoiceStyle {
    static let ink = Color(red: 0.10, green: 0.12, blue: 0.29)
    static let detail = Color(red: 0.33, green: 0.36, blue: 0.52)
    static let accent = Color(red: 0.30, green: 0.23, blue: 0.86)
    static let lilac = Color(red: 0.93, green: 0.92, blue: 1)
    static let mint = Color(red: 0.01, green: 0.49, blue: 0.40)
    static let coral = Color(red: 0.86, green: 0.17, blue: 0.31)
    static let amber = Color(red: 0.78, green: 0.32, blue: 0.04)
    static let hairline = Color.indigo.opacity(0.15)
    static let primary = LinearGradient(
        colors: [Color(red: 0.17, green: 0.40, blue: 1), accent, Color(red: 0.52, green: 0.22, blue: 0.96)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let live = LinearGradient(colors: [.orange, coral, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)

    static var backdrop: some View {
        ZStack {
            Color(red: 1, green: 0.994, blue: 0.98)
            RadialGradient(colors: [.cyan.opacity(0.13), .clear], center: .leading, startRadius: 0, endRadius: 420)
            RadialGradient(colors: [.purple.opacity(0.13), .clear], center: .trailing, startRadius: 0, endRadius: 430)
            LinearGradient(colors: [.clear, Color(red: 0.96, green: 0.96, blue: 1)], startPoint: .center, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }
}

extension View {
    func voiceSurface(radius: CGFloat = 18) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(.white, in: shape)
            .overlay(shape.strokeBorder(VoiceStyle.hairline))
            .background {
                shape.fill(.white).shadow(color: VoiceStyle.ink.opacity(0.055), radius: 10, y: 5)
            }
    }
}

struct VoiceActionStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(reduceMotion ? 1 : configuration.isPressed ? 0.97 : (hovering && enabled ? 1.02 : 1))
            .brightness(configuration.isPressed ? -0.05 : 0)
            .opacity(enabled ? 1 : 0.65)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
            .onHover { hovering = $0 }
    }
}

struct VoiceButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var prominent = true
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 14, weight: .semibold))
            .foregroundStyle(prominent && enabled ? .white : VoiceStyle.accent.opacity(enabled ? 1 : 0.7))
            .padding(.horizontal, compact ? 12 : 20)
            .frame(height: compact ? 29 : 40)
            .background {
                if prominent && enabled { VoiceStyle.primary } else { VoiceStyle.lilac }
            }
            .clipShape(RoundedRectangle(cornerRadius: compact ? 9 : 12, style: .continuous))
            .shadow(color: VoiceStyle.accent.opacity(prominent && enabled ? 0.16 : 0), radius: 6, y: 3)
            .opacity(configuration.isPressed ? 0.74 : 1)
            .contentShape(Rectangle())
    }
}

struct VoiceSegments<Choice: Hashable>: View {
    let options: [Choice]
    @Binding var selection: Choice
    let title: (Choice) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let active = selection == option
                Button { selection = option } label: {
                    Text(title(option))
                        .font(.system(size: 13, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? .white : VoiceStyle.detail)
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background {
                            if active { Capsule().fill(VoiceStyle.primary) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(4)
        .background(.white, in: RoundedRectangle(cornerRadius: 19, style: .circular))
        .overlay(RoundedRectangle(cornerRadius: 19, style: .circular).strokeBorder(VoiceStyle.hairline))
        .accessibilityElement(children: .contain)
    }
}

struct VoiceMenu<Option: Identifiable & Hashable>: View {
    let title: String
    let options: [Option]
    @Binding var selection: Option
    let name: (Option) -> String

    var body: some View {
        Menu {
            Picker(title, selection: $selection) {
                ForEach(options) { option in Text(name(option)).tag(option) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 8) {
                Text(name(selection)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .bold))
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(VoiceStyle.accent)
            .padding(.horizontal, 12).frame(height: 32)
            .background(VoiceStyle.lilac, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(title)
        .accessibilityValue(name(selection))
    }
}

/// A decorative ribbon, not a microphone level meter. Kept static when idle.
struct VoiceRibbon: View {
    var live = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 18, paused: !live || reduceMotion)) { timeline in
            let pulse = live && !reduceMotion ? sin(timeline.date.timeIntervalSinceReferenceDate * 4) : 0
            Canvas { context, size in
                let w = size.width, h = size.height
                let colors: [Color] = live
                    ? [.orange, .pink, VoiceStyle.coral, .pink, .purple]
                    : [.cyan, .blue, VoiceStyle.accent, .purple, .pink]
                let paint = GraphicsContext.Shading.linearGradient(
                    Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: w, y: 0)
                )
                for i in 0...30 {
                    let t = CGFloat(i) / 30
                    let strength = 1 + 0.18 * pulse
                    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                        CGPoint(x: x * w, y: (0.5 + y * strength) * h)
                    }
                    var path = Path()
                    path.move(to: point(0, 0))
                    path.addCurve(to: point(0.23, 0.11 - 0.24 * t),
                                  control1: point(0.10, 0.02), control2: point(0.14, -0.24 + 0.54 * t))
                    path.addCurve(to: point(0.5, 0),
                                  control1: point(0.34, 0.54 - 1.21 * t), control2: point(0.34, -0.67 + 1.34 * t))
                    path.addCurve(to: point(0.78, 0.12 - 0.26 * t),
                                  control1: point(0.65, 0.64 - 1.36 * t), control2: point(0.66, -0.62 + 1.30 * t))
                    path.addCurve(to: point(1, 0),
                                  control1: point(0.84, 0.49 - 1.04 * t), control2: point(0.91, -0.03))
                    context.opacity = 0.13 + abs(0.5 - t) * 0.5
                    context.stroke(path, with: paint, lineWidth: 1.1)
                }
            }
        }
        .mask(LinearGradient(colors: [.clear, .white, .white, .white, .white, .white, .clear],
                             startPoint: .leading, endPoint: .trailing))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
