import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

/// Port of MikuBoxTheme.kt (Material 3 teal scheme, hero palette, extended colours).
struct MikuPalette {
    var primary: Color, onPrimary: Color, primaryContainer: Color, onPrimaryContainer: Color
    var secondaryContainer: Color, surface: Color, onSurface: Color, onSurfaceVariant: Color
    var surfaceVariant: Color, softPanel: Color
    var warning: Color, success: Color, error: Color

    static let light = MikuPalette(
        primary: Color(hex: 0x006B61), onPrimary: .white,
        primaryContainer: Color(hex: 0x9DF2E5), onPrimaryContainer: Color(hex: 0x00201C),
        secondaryContainer: Color(hex: 0xCCE8E3), surface: Color(hex: 0xF4FBF9),
        onSurface: Color(hex: 0x161D1C), onSurfaceVariant: Color(hex: 0x3F4947),
        surfaceVariant: Color(hex: 0xDAE5E2), softPanel: Color(hex: 0xF0F9F8),
        warning: Color(hex: 0xD97706), success: Color(hex: 0x00897B), error: Color(hex: 0xBA1A1A))

    static let dark = MikuPalette(
        primary: Color(hex: 0x67D9C9), onPrimary: Color(hex: 0x003731),
        primaryContainer: Color(hex: 0x005048), onPrimaryContainer: Color(hex: 0x9DF2E5),
        secondaryContainer: Color(hex: 0x324B47), surface: Color(hex: 0x0E1514),
        onSurface: Color(hex: 0xDDE4E2), onSurfaceVariant: Color(hex: 0xBEC9C6),
        surfaceVariant: Color(hex: 0x3F4947), softPanel: Color(hex: 0x132220),
        warning: Color(hex: 0xFBBF24), success: Color(hex: 0x4DD0C4), error: Color(hex: 0xFFB4AB))

    /// Re-tints the teal scheme with a user accent (Miku's Wardrobe → Theme).
    func accented(_ hex: Int, dark: Bool) -> MikuPalette {
        guard hex != 0 else { return self }
        let a = Color(hex: UInt32(hex))
        var p = self
        if dark {
            p.primary = a; p.onPrimary = a.mix(.black, 0.78)
            p.primaryContainer = a.mix(.black, 0.62); p.onPrimaryContainer = a.mix(.white, 0.5)
            p.secondaryContainer = a.mix(.black, 0.7)
        } else {
            p.primary = a.mix(.black, 0.45); p.onPrimary = .white
            p.primaryContainer = a.mix(.white, 0.55); p.onPrimaryContainer = a.mix(.black, 0.8)
            p.secondaryContainer = a.mix(.white, 0.75)
        }
        return p
    }
    var trueBlack: MikuPalette {
        var p = self; p.surface = .black; p.softPanel = Color(hex: 0x101817); return p
    }
}

private struct PaletteKey: EnvironmentKey { static let defaultValue = MikuPalette.light }
extension EnvironmentValues { var miku: MikuPalette { get { self[PaletteKey.self] } set { self[PaletteKey.self] = newValue } } }

struct MikuThemed: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var settings = AppSettings.shared
    func body(content: Content) -> some View {
        let dark = scheme == .dark
        var p = dark ? MikuPalette.dark : MikuPalette.light
        p = p.accented(settings.accentHex, dark: dark)
        if dark && settings.trueBlack { p = p.trueBlack }
        return content
            .environment(\.miku, p)
            .environment(\.legibilityWeight, settings.boldText ? .bold : .regular)
            .dynamicTypeSize(Self.size(for: settings.fontScale))
            .tint(p.primary)
            .background(p.surface.ignoresSafeArea())
    }
}
extension MikuThemed {
    static func size(for scale: Double) -> DynamicTypeSize {
        switch scale {
        case ..<0.85: return .small
        case ..<0.95: return .medium
        case ..<1.07: return .large
        case ..<1.17: return .xLarge
        case ..<1.27: return .xxLarge
        default: return .xxxLarge
        }
    }
}
extension View { func mikuThemed() -> some View { modifier(MikuThemed()) } }

// MARK: - Reusable pieces (MikuComponents.kt)

/// Hero header (port of MikuProfilesHero): gradient + banner backdrop + ♪ watermark + character cutout.
struct MikuHero<Actions: View, Footer: View>: View {
    @Environment(\.miku) private var p
    @AppStorage("banner_key") private var bannerKey = "home"
    @AppStorage("character_key") private var characterKey = "miku_v6"
    let kicker: String, title: String, subtitle: String?
    var showCharacter = false
    let actions: Actions
    let footer: Footer

    init(kicker: String, title: String, subtitle: String? = nil,
         @ViewBuilder actions: () -> Actions, @ViewBuilder footer: () -> Footer) {
        self.kicker = kicker; self.title = title; self.subtitle = subtitle
        self.actions = actions(); self.footer = footer()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) { Spacer(); actions }
            Spacer().frame(height: 6)
            Text(kicker).font(.subheadline).foregroundStyle(MikuHeroInk.color.opacity(0.75))
            Text(title).font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(MikuHeroInk.color)
                .lineLimit(1).minimumScaleFactor(0.6)
            if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(MikuHeroInk.color.opacity(0.8)).lineLimit(1) }
            footer
            Spacer().frame(height: 26)
        }
        .padding(.horizontal, 16).padding(.top, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(backdrop.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) {
            UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous)
                .fill(p.surface).frame(height: 28).offset(y: 1)
        }
    }

    @ObservedObject private var settings = AppSettings.shared
    private var heroColors: [Color] {
        let base = settings.accentHex == 0 ? Color(hex: 0x67D9C9) : Color(hex: UInt32(settings.accentHex))
        return [base.mix(.white, 0.05), base.mix(.black, 0.14), base.mix(.black, 0.28)]
    }

    private var backdrop: some View {
        // Layout size comes from the gradient only; the banner/character are overlays so
        // images with other aspect ratios can never push the character out of the card.
        LinearGradient(colors: heroColors, startPoint: .top, endPoint: .bottom)
            .overlay {
                GeometryReader { geo in
                    if UIImage(named: "banner_\(bannerKey)") != nil {
                        Image("banner_\(bannerKey)").resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height).clipped()
                            .opacity(0.26)
                            .mask(LinearGradient(colors: [.black, .black.opacity(0.0)], startPoint: .top, endPoint: .bottom))
                    }
                }
            }
            .overlay(alignment: .bottomLeading) {
                Text("♪").font(.system(size: 150, weight: .bold)).foregroundStyle(MikuHeroInk.color.opacity(0.10))
                    .offset(x: 190, y: -10).allowsHitTesting(false)
            }
            .overlay(alignment: .bottomTrailing) {
                if showCharacter, UIImage(named: "char_\(characterKey)") != nil {
                    Image("char_\(characterKey)").resizable().scaledToFit()
                        .frame(height: 200).offset(x: -34, y: -22).allowsHitTesting(false)
                }
            }
            .clipped()
    }
}

extension MikuHero {
    func character(_ on: Bool = true) -> MikuHero { var c = self; c.showCharacter = on; return c }
}
extension MikuHero where Footer == EmptyView {
    init(kicker: String, title: String, subtitle: String? = nil, @ViewBuilder actions: () -> Actions) {
        self.init(kicker: kicker, title: title, subtitle: subtitle, actions: actions, footer: { EmptyView() })
    }
}

extension Color {
    func mix(_ other: Color, _ t: Double) -> Color {
        let a = UIColor(self), b = UIColor(other)
        var ar: CGFloat = 0, ag: CGFloat = 0, ab: CGFloat = 0, aa: CGFloat = 0
        var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
        a.getRed(&ar, green: &ag, blue: &ab, alpha: &aa); b.getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        return Color(red: ar + (br - ar) * t, green: ag + (bg - ag) * t, blue: ab + (bb - ab) * t)
    }
}

enum MikuHeroInk { static let color = Color(hex: 0x0E1B18) }

struct GlassPill: View {
    let text: String
    var systemImage: String? = nil
    var body: some View {
        HStack(spacing: 4) {
            if let s = systemImage { Image(systemName: s).font(.caption2) }
            Text(text).font(.callout.weight(.medium)).lineLimit(1)
        }
        .foregroundStyle(MikuHeroInk.color)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(MikuHeroInk.color.opacity(0.06), in: Capsule())
        .overlay(Capsule().stroke(MikuHeroInk.color.opacity(0.28), lineWidth: 1))
    }
}

/// Square-rounded glass button used in the hero's top row.
struct GlassIconLabel: View {
    let systemImage: String
    var body: some View {
        Image(systemName: systemImage).font(.system(size: 18, weight: .semibold))
            .foregroundStyle(MikuHeroInk.color).frame(width: 46, height: 46)
            .background(MikuHeroInk.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(MikuHeroInk.color.opacity(0.28), lineWidth: 1))
    }
}

struct GlassIconButton: View {
    let systemImage: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { GlassIconLabel(systemImage: systemImage) }.buttonStyle(.plain)
    }
}

struct SoftCard<Content: View>: View {
    @Environment(\.miku) private var p
    var selected = false
    let content: Content
    init(selected: Bool = false, @ViewBuilder content: () -> Content) {
        self.selected = selected; self.content = content()
    }
    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? p.primaryContainer : p.softPanel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(selected ? p.primary.opacity(0.6) : p.surfaceVariant.opacity(0.5), lineWidth: selected ? 1.5 : 1))
    }
}

struct SectionHeader: View {
    @Environment(\.miku) private var p
    let text: String
    var body: some View {
        Text(text).font(.title3.weight(.medium))
            .foregroundStyle(p.primary).padding(.horizontal, 8).padding(.top, 8)
    }
}

func formatSpeed(_ b: Int64) -> String { formatBytes(b) + "/s" }


/// Gentle falling snowflakes overlay (show_snowflakes in the Android app).
struct SnowfallView: View {
    private struct Flake { let x: Double, size: Double, speed: Double, phase: Double, drift: Double }
    private let flakes: [Flake] = (0..<45).map { _ in
        Flake(x: .random(in: 0...1), size: .random(in: 2...5), speed: .random(in: 0.04...0.11),
              phase: .random(in: 0...1), drift: .random(in: 8...26))
    }
    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { ctx, size in
                let t = tl.date.timeIntervalSinceReferenceDate
                for f in flakes {
                    let y = ((t * f.speed + f.phase).truncatingRemainder(dividingBy: 1)) * (size.height + 20) - 10
                    let x = f.x * size.width + sin(t * 0.8 + f.phase * 6.28) * f.drift
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: f.size, height: f.size)), with: .color(.white.opacity(0.75)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Soft pulsing ring behind the connect button while connecting / connected.
struct PulseRing: View {
    let color: Color
    let active: Bool
    @State private var go = false
    var body: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(color.opacity(active ? 0.45 : 0), lineWidth: 3)
            .scaleEffect(go ? 1.45 : 1).opacity(go ? 0 : 1)
            .onAppear { withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { go = true } }
            .allowsHitTesting(false)
    }
}
