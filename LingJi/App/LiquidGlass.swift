import SwiftUI

enum AppThemeStyle: String, CaseIterable, Identifiable {
    case liquidGlass
    case flat

    static let storageKey = "lingji_app_theme_style"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .liquidGlass: return "液态玻璃"
        case .flat: return "扁平设计"
        }
    }

    static var current: AppThemeStyle {
        let raw = UserDefaults.standard.string(forKey: storageKey) ?? AppThemeStyle.flat.rawValue
        return AppThemeStyle(rawValue: raw) ?? .flat
    }
}

/// Dynamic design system supporting BOTH native iOS 26 Liquid Glass and Flat Minimalist styles.
/// Switching `AppThemeStyle` in Settings updates every screen immediately at runtime.
struct LiquidAmbientBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppThemeStyle.storageKey) private var themeStyleRaw: String = AppThemeStyle.flat.rawValue

    private var isFlat: Bool { themeStyleRaw != AppThemeStyle.liquidGlass.rawValue }

    var body: some View {
        ZStack {
            if isFlat {
                (colorScheme == .dark
                    ? Color(red: 0.05, green: 0.05, blue: 0.06)
                    : Color(red: 0.957, green: 0.961, blue: 0.969))
            } else if colorScheme == .dark {
                LinearGradient(
                    colors: [
                        Color(red: 0.04, green: 0.06, blue: 0.13),
                        Color(red: 0.05, green: 0.08, blue: 0.16),
                        Color(red: 0.03, green: 0.05, blue: 0.10)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(Color(hex: "#0A84FF").opacity(0.24))
                    .frame(width: 360, height: 360)
                    .blur(radius: 100)
                    .offset(x: -110, y: -260)

                Circle()
                    .fill(Color(hex: "#5E5CE6").opacity(0.20))
                    .frame(width: 320, height: 320)
                    .blur(radius: 105)
                    .offset(x: 130, y: -110)

                Circle()
                    .fill(Color(hex: "#32ADE6").opacity(0.16))
                    .frame(width: 320, height: 320)
                    .blur(radius: 105)
                    .offset(x: -60, y: 260)
            } else {
                Color(.systemGroupedBackground)

                Circle()
                    .fill(Color(hex: "#38BDF8").opacity(0.18))
                    .frame(width: 360, height: 360)
                    .blur(radius: 100)
                    .offset(x: -120, y: -260)

                Circle()
                    .fill(Color(hex: "#818CF8").opacity(0.12))
                    .frame(width: 320, height: 320)
                    .blur(radius: 105)
                    .offset(x: 130, y: -90)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

struct LiquidGlassCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppThemeStyle.storageKey) private var themeStyleRaw: String = AppThemeStyle.flat.rawValue
    var cornerRadius: CGFloat = 22
    var tint: Color? = nil
    var showShadow: Bool = true

    private var isFlat: Bool { themeStyleRaw != AppThemeStyle.liquidGlass.rawValue }

    func body(content: Content) -> some View {
        let radius = isFlat ? min(cornerRadius, 18) : cornerRadius
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if isFlat {
            let fillColor: Color = tint.map { $0.opacity(colorScheme == .dark ? 0.16 : 0.09) }
                ?? (colorScheme == .dark ? Color(red: 0.11, green: 0.11, blue: 0.12) : Color.white)
            let borderColor: Color = colorScheme == .dark
                ? Color.white.opacity(0.08)
                : Color.black.opacity(0.06)
            content
                .background(shape.fill(fillColor))
                .overlay(shape.strokeBorder(borderColor, lineWidth: 0.6))
                .clipShape(shape)
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                let baseFill: Color = tint.map { $0.opacity(colorScheme == .dark ? 0.16 : 0.10) }
                    ?? (colorScheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.58))
                let strokeColors: [Color] = colorScheme == .dark
                    ? [Color.white.opacity(0.24), Color.white.opacity(0.08)]
                    : [Color.white.opacity(0.86), Color.black.opacity(0.06)]
                let base = content
                    .background(shape.fill(baseFill))
                    .overlay(
                        shape.strokeBorder(
                            LinearGradient(colors: strokeColors, startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: 0.7
                        )
                    )
                if let tint {
                    base.glassEffect(.regular.tint(tint.opacity(0.24)), in: shape)
                } else {
                    base.glassEffect(.regular, in: shape)
                }
            } else {
                legacyCard(content: content, shape: shape)
            }
            #else
            legacyCard(content: content, shape: shape)
            #endif
        }
    }

    @ViewBuilder
    private func legacyCard(content: Content, shape: RoundedRectangle) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tint {
                        shape.fill(tint.opacity(colorScheme == .dark ? 0.16 : 0.10))
                    } else {
                        shape.fill(
                            LinearGradient(
                                colors: colorScheme == .dark
                                    ? [Color.white.opacity(0.10), Color.white.opacity(0.03)]
                                    : [Color.white.opacity(0.58), Color.white.opacity(0.28)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.28), Color.white.opacity(0.08)]
                            : [Color.white.opacity(0.88), Color.white.opacity(0.32)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
            }
            .clipShape(shape)
            .shadow(
                color: colorScheme == .dark ? Color.black.opacity(0.30) : Color(hex: "#1E3A8A").opacity(0.08),
                radius: showShadow ? 12 : 0,
                x: 0,
                y: showShadow ? 5 : 0
            )
    }
}

struct LiquidGlassHeroModifier: ViewModifier {
    @AppStorage(AppThemeStyle.storageKey) private var themeStyleRaw: String = AppThemeStyle.flat.rawValue
    var cornerRadius: CGFloat = 26
    var colors: [Color]

    private var isFlat: Bool { themeStyleRaw != AppThemeStyle.liquidGlass.rawValue }

    func body(content: Content) -> some View {
        let radius = isFlat ? min(cornerRadius, 20) : cornerRadius
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if isFlat {
            content
                .background(shape.fill(colors.first ?? Color.accentColor))
                .clipShape(shape)
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content
                    .background {
                        shape.fill(
                            LinearGradient(
                                colors: colors.map { $0.opacity(0.88) },
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                    .overlay {
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.42), Color.white.opacity(0.10)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.7
                        )
                    }
                    .glassEffect(.clear.tint((colors.first ?? .blue).opacity(0.28)), in: shape)
            } else {
                legacyHero(content: content, shape: shape)
            }
            #else
            legacyHero(content: content, shape: shape)
            #endif
        }
    }

    @ViewBuilder
    private func legacyHero(content: Content, shape: RoundedRectangle) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    shape.fill(LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0.05), Color.clear], startPoint: .topLeading, endPoint: .center))
                    Circle().fill(Color.white.opacity(0.16)).frame(width: 170, height: 170).blur(radius: 38).offset(x: 110, y: -55)
                }
            }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.58), Color.white.opacity(0.15), Color.white.opacity(0.28)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.9)
            }
            .clipShape(shape)
            .shadow(color: (colors.first ?? .blue).opacity(0.32), radius: 16, x: 0, y: 8)
    }
}

struct LiquidGlassInteractiveModifier<S: Shape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppThemeStyle.storageKey) private var themeStyleRaw: String = AppThemeStyle.flat.rawValue
    var shape: S
    var tint: Color? = nil

    private var isFlat: Bool { themeStyleRaw != AppThemeStyle.liquidGlass.rawValue }

    func body(content: Content) -> some View {
        if isFlat {
            if let tint {
                content.background(shape.fill(tint)).clipShape(shape)
            } else {
                let fill = colorScheme == .dark ? Color(red: 0.15, green: 0.15, blue: 0.16) : Color(red: 0.93, green: 0.935, blue: 0.95)
                let border = colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)
                content.background(shape.fill(fill)).overlay(shape.stroke(border, lineWidth: 0.6)).clipShape(shape)
            }
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                if let tint {
                    content
                        .background(shape.fill(tint.opacity(0.88)))
                        .overlay(shape.stroke(Color.white.opacity(colorScheme == .dark ? 0.22 : 0.42), lineWidth: 0.6))
                        .glassEffect(.clear.tint(tint.opacity(0.25)), in: shape)
                } else {
                    let fill = colorScheme == .dark ? Color.white.opacity(0.10) : Color.white.opacity(0.48)
                    let stroke = colorScheme == .dark ? Color.white.opacity(0.24) : Color.white.opacity(0.68)
                    content
                        .background(shape.fill(fill))
                        .overlay(shape.stroke(stroke, lineWidth: 0.6))
                        .glassEffect(.regular, in: shape)
                }
            } else {
                legacyInteractive(content: content)
            }
            #else
            legacyInteractive(content: content)
            #endif
        }
    }

    @ViewBuilder
    private func legacyInteractive(content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tint { shape.fill(tint.opacity(0.75)) }
                }
            }
            .clipShape(shape)
    }
}

struct LiquidGlassCapsuleModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppThemeStyle.storageKey) private var themeStyleRaw: String = AppThemeStyle.flat.rawValue
    var tint: Color? = nil

    private var isFlat: Bool { themeStyleRaw != AppThemeStyle.liquidGlass.rawValue }

    func body(content: Content) -> some View {
        if isFlat {
            let fill: Color = tint.map { $0.opacity(colorScheme == .dark ? 0.22 : 0.12) }
                ?? (colorScheme == .dark ? Color(red: 0.14, green: 0.14, blue: 0.15) : Color.white)
            let border: Color = tint.map { $0.opacity(colorScheme == .dark ? 0.30 : 0.20) }
                ?? (colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.07))
            content
                .background(Capsule().fill(fill))
                .overlay(Capsule().strokeBorder(border, lineWidth: 0.6))
                .clipShape(Capsule())
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                let baseFill: Color = tint.map { $0.opacity(colorScheme == .dark ? 0.22 : 0.14) }
                    ?? (colorScheme == .dark ? Color.white.opacity(0.10) : Color.white.opacity(0.62))
                let stroke = colorScheme == .dark ? Color.white.opacity(0.24) : Color.white.opacity(0.78)
                let base = content
                    .background(Capsule().fill(baseFill))
                    .overlay(Capsule().strokeBorder(stroke, lineWidth: 0.65))
                if let tint {
                    base.glassEffect(.regular.tint(tint), in: Capsule())
                } else {
                    base.glassEffect(.regular, in: Capsule())
                }
            } else {
                legacyCapsule(content: content)
            }
            #else
            legacyCapsule(content: content)
            #endif
        }
    }

    @ViewBuilder
    private func legacyCapsule(content: Content) -> some View {
        content
            .background {
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    if let tint { Capsule().fill(tint.opacity(colorScheme == .dark ? 0.20 : 0.14)) }
                }
            }
            .overlay(Capsule().strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.28 : 0.78), lineWidth: 0.8))
            .clipShape(Capsule())
            .shadow(color: colorScheme == .dark ? Color.black.opacity(0.32) : Color(hex: "#1E3A8A").opacity(0.10), radius: 10, x: 0, y: 4)
    }
}

struct LiquidGlassContainerView<Content: View>: View {
    @AppStorage(AppThemeStyle.storageKey) private var themeStyleRaw: String = AppThemeStyle.flat.rawValue
    var spacing: CGFloat = 8
    @ViewBuilder var content: () -> Content

    var body: some View {
        if themeStyleRaw == AppThemeStyle.liquidGlass.rawValue {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: spacing) { content() }
            } else {
                content()
            }
            #else
            content()
            #endif
        } else {
            content()
        }
    }
}

struct LiquidGlassListRowBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppThemeStyle.storageKey) private var themeStyleRaw: String = AppThemeStyle.flat.rawValue

    var body: some View {
        if themeStyleRaw != AppThemeStyle.liquidGlass.rawValue {
            Rectangle().fill(colorScheme == .dark ? Color(red: 0.11, green: 0.11, blue: 0.12) : Color.white)
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                let fill = colorScheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.52)
                Rectangle().fill(fill).glassEffect(.regular, in: Rectangle())
            } else {
                Rectangle().fill(.ultraThinMaterial)
            }
            #else
            Rectangle().fill(.ultraThinMaterial)
            #endif
        }
    }
}

struct LiquidGlassSegmentedPicker<Option: Hashable>: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppThemeStyle.storageKey) private var themeStyleRaw: String = AppThemeStyle.flat.rawValue
    let options: [Option]
    let title: (Option) -> String
    @Binding var selection: Option
    @Namespace private var thumbNS

    private var isFlat: Bool { themeStyleRaw != AppThemeStyle.liquidGlass.rawValue }

    var body: some View {
        if isFlat {
            let trackFill = colorScheme == .dark ? Color(red: 0.13, green: 0.13, blue: 0.14) : Color(red: 0.918, green: 0.922, blue: 0.937)
            let thumbFill = colorScheme == .dark ? Color(red: 0.23, green: 0.23, blue: 0.25) : Color.white
            let borderColor = colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04)

            HStack(spacing: 4) {
                ForEach(options, id: \.self) { option in
                    let isSelected = selection == option
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { selection = option }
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
        } else {
            LiquidGlassContainerView(spacing: 4) {
                HStack(spacing: 4) {
                    ForEach(options, id: \.self) { option in
                        let isSelected = selection == option
                        Button {
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) { selection = option }
                        } label: {
                            Text(title(option))
                                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background {
                                    if isSelected {
                                        Capsule()
                                            .fill(Color.clear)
                                            .liquidGlassInteractive(in: Capsule(), tint: Color.white.opacity(0.18))
                                            .matchedGeometryEffect(id: "lg_seg_thumb", in: thumbNS)
                                    }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .liquidGlassCard(cornerRadius: 999, showShadow: false)
            }
        }
    }
}

private struct ThemeAwareButtonStyleModifier: ViewModifier {
    @AppStorage(AppThemeStyle.storageKey) private var themeStyleRaw: String = AppThemeStyle.flat.rawValue
    var prominent: Bool

    func body(content: Content) -> some View {
        if themeStyleRaw != AppThemeStyle.liquidGlass.rawValue {
            if prominent {
                content.buttonStyle(.borderedProminent)
            } else {
                content.buttonStyle(.bordered)
            }
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                if prominent {
                    content.buttonStyle(.glassProminent)
                } else {
                    content.buttonStyle(.glass)
                }
            } else {
                if prominent {
                    content.buttonStyle(.borderedProminent)
                } else {
                    content.buttonStyle(.bordered)
                }
            }
            #else
            if prominent {
                content.buttonStyle(.borderedProminent)
            } else {
                content.buttonStyle(.bordered)
            }
            #endif
        }
    }
}

private struct ThemeAwareActionButtonModifier<S: Shape>: ViewModifier {
    @AppStorage(AppThemeStyle.storageKey) private var themeStyleRaw: String = AppThemeStyle.flat.rawValue
    var shape: S
    var tint: Color

    func body(content: Content) -> some View {
        if themeStyleRaw != AppThemeStyle.liquidGlass.rawValue {
            content.background(tint, in: shape).clipShape(shape)
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content
                    .background(tint, in: shape)
                    .glassEffect(.clear.tint(tint), in: shape)
            } else {
                content
                    .background(tint, in: shape)
                    .background(.ultraThinMaterial, in: shape)
            }
            #else
            content
                .background(tint, in: shape)
                .background(.ultraThinMaterial, in: shape)
            #endif
        }
    }
}

extension View {
    func liquidGlassCard(cornerRadius: CGFloat = 22, tint: Color? = nil, showShadow: Bool = true) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius, tint: tint, showShadow: showShadow))
    }

    func liquidGlassHero(cornerRadius: CGFloat = 26, colors: [Color]) -> some View {
        modifier(LiquidGlassHeroModifier(cornerRadius: cornerRadius, colors: colors))
    }

    func liquidGlassInteractive<S: Shape>(in shape: S, tint: Color? = nil) -> some View {
        modifier(LiquidGlassInteractiveModifier(shape: shape, tint: tint))
    }

    func liquidGlassCapsule(tint: Color? = nil) -> some View {
        modifier(LiquidGlassCapsuleModifier(tint: tint))
    }

    func liquidGlassButtonStyle() -> some View {
        modifier(ThemeAwareButtonStyleModifier(prominent: false))
    }

    func liquidGlassProminentButtonStyle() -> some View {
        modifier(ThemeAwareButtonStyleModifier(prominent: true))
    }

    func liquidGlassRow() -> some View {
        listRowBackground(LiquidGlassListRowBackground())
    }

    func liquidGlassFormBackground() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(LiquidAmbientBackground())
    }

    func liquidGlassActionButton<S: Shape>(in shape: S, tint: Color) -> some View {
        modifier(ThemeAwareActionButtonModifier(shape: shape, tint: tint))
    }

    @ViewBuilder
    func liquidGlassIdentity<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), AppThemeStyle.current == .liquidGlass {
            self.glassEffectID(id, in: namespace)
        } else {
            self
        }
        #else
        self
        #endif
    }

    @ViewBuilder
    func liquidGlassMorphTransition() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), AppThemeStyle.current == .liquidGlass {
            self.glassEffectTransition(.matchedGeometry)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

struct LiquidGlassPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .animation(.easeOut(duration: 0.13), value: configuration.isPressed)
    }
}

/// Theme-aware horizontal divider:
/// - Flat mode: strictly symmetric left/right margin (16pt on both sides).
/// - Liquid Glass mode: preserves the exact original v1.225 leading inset.
struct ThemeDivider: View {
    @AppStorage(AppThemeStyle.storageKey) private var themeStyleRaw: String = AppThemeStyle.flat.rawValue
    var glassLeading: CGFloat = 16

    var body: some View {
        if themeStyleRaw != AppThemeStyle.liquidGlass.rawValue {
            Divider()
                .padding(.horizontal, 16)
        } else {
            Divider()
                .padding(.leading, glassLeading)
        }
    }
}
