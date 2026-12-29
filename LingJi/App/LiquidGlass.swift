import SwiftUI

/// Cohesive Liquid Glass design system compatible with iOS 17+ / Xcode 16.4+.
/// Provides ambient light-field backdrops, multi-layer frosted refraction cards,
/// specular diagonal rim strokes, floating glass capsules, and tactile press feedback.
struct LiquidAmbientBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            if colorScheme == .dark {
                LinearGradient(
                    colors: [
                        Color(red: 0.03, green: 0.05, blue: 0.11),
                        Color(red: 0.05, green: 0.08, blue: 0.17),
                        Color(red: 0.04, green: 0.05, blue: 0.12)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(Color(hex: "#0A84FF").opacity(0.28))
                    .frame(width: 340, height: 340)
                    .blur(radius: 90)
                    .offset(x: -110, y: -270)

                Circle()
                    .fill(Color(hex: "#5E5CE6").opacity(0.24))
                    .frame(width: 300, height: 300)
                    .blur(radius: 95)
                    .offset(x: 130, y: -120)

                Circle()
                    .fill(Color(hex: "#32ADE6").opacity(0.20))
                    .frame(width: 320, height: 320)
                    .blur(radius: 100)
                    .offset(x: -60, y: 260)
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.90, green: 0.94, blue: 1.00),
                        Color(red: 0.94, green: 0.96, blue: 0.99),
                        Color(red: 0.89, green: 0.93, blue: 0.99)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(Color(hex: "#38BDF8").opacity(0.26))
                    .frame(width: 340, height: 340)
                    .blur(radius: 90)
                    .offset(x: -120, y: -260)

                Circle()
                    .fill(Color(hex: "#818CF8").opacity(0.18))
                    .frame(width: 300, height: 300)
                    .blur(radius: 95)
                    .offset(x: 130, y: -90)

                Circle()
                    .fill(Color(hex: "#60A5FA").opacity(0.20))
                    .frame(width: 300, height: 300)
                    .blur(radius: 95)
                    .offset(x: -40, y: 280)
            }
        }
        .ignoresSafeArea()
    }
}

struct LiquidGlassCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 22
    var tint: Color? = nil
    var showShadow: Bool = true

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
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
                            ? [Color.white.opacity(0.32), Color.white.opacity(0.10), Color.white.opacity(0.05), Color.white.opacity(0.18)]
                            : [Color.white.opacity(0.92), Color.white.opacity(0.45), Color.white.opacity(0.18), Color.white.opacity(0.55)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
            }
            .clipShape(shape)
            .shadow(
                color: colorScheme == .dark ? Color.black.opacity(0.34) : Color(hex: "#1E3A8A").opacity(0.09),
                radius: showShadow ? 14 : 0,
                x: 0,
                y: showShadow ? 6 : 0
            )
    }
}

struct LiquidGlassHeroModifier: ViewModifier {
    var cornerRadius: CGFloat = 26
    var colors: [Color]

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(
                        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    // Liquid glass specular top sheen
                    shape.fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.34), Color.white.opacity(0.08), Color.clear],
                            startPoint: .topLeading,
                            endPoint: .center
                        )
                    )
                    // Subtle refracted orb inside card
                    Circle()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 170, height: 170)
                        .blur(radius: 36)
                        .offset(x: 110, y: -55)
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.68), Color.white.opacity(0.20), Color.white.opacity(0.08), Color.white.opacity(0.32)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.1
                )
            }
            .clipShape(shape)
            .shadow(color: (colors.first ?? .blue).opacity(0.36), radius: 18, x: 0, y: 10)
    }
}

struct LiquidGlassCapsuleModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var tint: Color? = nil

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    if let tint {
                        Capsule().fill(tint.opacity(colorScheme == .dark ? 0.20 : 0.14))
                    } else {
                        Capsule().fill(
                            LinearGradient(
                                colors: colorScheme == .dark
                                    ? [Color.white.opacity(0.12), Color.white.opacity(0.04)]
                                    : [Color.white.opacity(0.68), Color.white.opacity(0.34)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
            }
            .overlay {
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.38), Color.white.opacity(0.08), Color.white.opacity(0.20)]
                            : [Color.white.opacity(0.95), Color.white.opacity(0.35), Color.white.opacity(0.60)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
            }
            .clipShape(Capsule())
            .shadow(
                color: colorScheme == .dark ? Color.black.opacity(0.35) : Color(hex: "#1E3A8A").opacity(0.10),
                radius: 12,
                x: 0,
                y: 5
            )
    }
}

struct LiquidGlassListRowBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            Rectangle().fill(
                colorScheme == .dark
                    ? Color.white.opacity(0.05)
                    : Color.white.opacity(0.45)
            )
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

    func liquidGlassCapsule(tint: Color? = nil) -> some View {
        modifier(LiquidGlassCapsuleModifier(tint: tint))
    }

    func liquidGlassRow() -> some View {
        listRowBackground(LiquidGlassListRowBackground())
    }
}
