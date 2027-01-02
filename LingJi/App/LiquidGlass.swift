import SwiftUI

/// Flat minimalist design system (clean solid surfaces, hairline borders, zero glass/blur/shadows).
/// Preserves the legacy `LiquidGlass*` / `liquidGlass*` symbol names so all views migrate uniformly.
struct LiquidAmbientBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        (colorScheme == .dark
            ? Color(red: 0.05, green: 0.05, blue: 0.06)
            : Color(red: 0.957, green: 0.961, blue: 0.969))
            .allowsHitTesting(false)
            .ignoresSafeArea()
    }
}

struct LiquidGlassCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 18
    var tint: Color? = nil
    var showShadow: Bool = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let fillColor: Color = {
            if let tint {
                return tint.opacity(colorScheme == .dark ? 0.16 : 0.09)
            }
            return colorScheme == .dark
                ? Color(red: 0.11, green: 0.11, blue: 0.12)
                : Color.white
        }()
        let borderColor: Color = colorScheme == .dark
            ? Color.white.opacity(0.08)
            : Color.black.opacity(0.06)

        content
            .background(shape.fill(fillColor))
            .overlay(shape.strokeBorder(borderColor, lineWidth: 0.6))
            .clipShape(shape)
    }
}

struct LiquidGlassHeroModifier: ViewModifier {
    var cornerRadius: CGFloat = 20
    var colors: [Color]

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let solidColor = colors.first ?? Color.accentColor
        content
            .background(shape.fill(solidColor))
            .clipShape(shape)
    }
}

struct LiquidGlassInteractiveModifier<S: Shape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var shape: S
    var tint: Color? = nil

    func body(content: Content) -> some View {
        if let tint {
            content
                .background(shape.fill(tint))
                .clipShape(shape)
        } else {
            let fill = colorScheme == .dark
                ? Color(red: 0.15, green: 0.15, blue: 0.16)
                : Color(red: 0.93, green: 0.935, blue: 0.95)
            let border = colorScheme == .dark
                ? Color.white.opacity(0.08)
                : Color.black.opacity(0.05)
            content
                .background(shape.fill(fill))
                .overlay(shape.strokeBorder(border, lineWidth: 0.5))
                .clipShape(shape)
        }
    }
}

struct LiquidGlassCapsuleModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var tint: Color? = nil

    func body(content: Content) -> some View {
        let fill: Color = tint.map { $0.opacity(colorScheme == .dark ? 0.22 : 0.12) }
            ?? (colorScheme == .dark ? Color(red: 0.14, green: 0.14, blue: 0.15) : Color.white)
        let border: Color = tint.map { $0.opacity(colorScheme == .dark ? 0.30 : 0.20) }
            ?? (colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.07))
        content
            .background(Capsule().fill(fill))
            .overlay(Capsule().strokeBorder(border, lineWidth: 0.6))
            .clipShape(Capsule())
    }
}

struct LiquidGlassContainerView<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
    }
}

struct LiquidGlassListRowBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Rectangle()
            .fill(colorScheme == .dark
                ? Color(red: 0.11, green: 0.11, blue: 0.12)
                : Color.white)
    }
}

/// Flat segmented picker with a clean muted track and solid elevated thumb.
struct LiquidGlassSegmentedPicker<Option: Hashable>: View {
    @Environment(\.colorScheme) private var colorScheme
    let options: [Option]
    let title: (Option) -> String
    @Binding var selection: Option
    @Namespace private var thumbNS

    var body: some View {
        let trackFill = colorScheme == .dark
            ? Color(red: 0.13, green: 0.13, blue: 0.14)
            : Color(red: 0.918, green: 0.922, blue: 0.937)
        let thumbFill = colorScheme == .dark
            ? Color(red: 0.23, green: 0.23, blue: 0.25)
            : Color.white
        let borderColor = colorScheme == .dark
            ? Color.white.opacity(0.06)
            : Color.black.opacity(0.04)

        HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                let isSelected = selection == option
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        selection = option
                    }
                } label: {
                    Text(title(option))
                        .font(.subheadline.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(thumbFill)
                                    .overlay(Capsule().strokeBorder(borderColor, lineWidth: 0.5))
                                    .matchedGeometryEffect(id: "lg_seg_thumb", in: thumbNS)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(trackFill, in: Capsule())
    }
}

extension View {
    func liquidGlassCard(cornerRadius: CGFloat = 18, tint: Color? = nil, showShadow: Bool = false) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius, tint: tint, showShadow: showShadow))
    }

    func liquidGlassHero(cornerRadius: CGFloat = 20, colors: [Color]) -> some View {
        modifier(LiquidGlassHeroModifier(cornerRadius: cornerRadius, colors: colors))
    }

    func liquidGlassInteractive<S: Shape>(in shape: S, tint: Color? = nil) -> some View {
        modifier(LiquidGlassInteractiveModifier(shape: shape, tint: tint))
    }

    func liquidGlassCapsule(tint: Color? = nil) -> some View {
        modifier(LiquidGlassCapsuleModifier(tint: tint))
    }

    @ViewBuilder
    func liquidGlassButtonStyle() -> some View {
        self.buttonStyle(.bordered)
    }

    @ViewBuilder
    func liquidGlassProminentButtonStyle() -> some View {
        self.buttonStyle(.borderedProminent)
    }

    func liquidGlassRow() -> some View {
        listRowBackground(LiquidGlassListRowBackground())
    }

    func liquidGlassFormBackground() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(LiquidAmbientBackground())
    }

    @ViewBuilder
    func liquidGlassActionButton<S: Shape>(in shape: S, tint: Color) -> some View {
        self
            .background(tint, in: shape)
            .clipShape(shape)
    }

    @ViewBuilder
    func liquidGlassIdentity<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        self
    }

    @ViewBuilder
    func liquidGlassMorphTransition() -> some View {
        self
    }
}

struct LiquidGlassPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
