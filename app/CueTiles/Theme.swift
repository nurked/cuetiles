import SwiftUI

struct RGB {
    var r, g, b: Double
    init(_ hex: UInt32) { r = Double((hex >> 16) & 255) / 255; g = Double((hex >> 8) & 255) / 255; b = Double(hex & 255) / 255 }
    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
    /// t = share of `o`
    func mix(_ o: RGB, _ t: Double) -> RGB { RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t) }
    var color: Color { Color(red: r, green: g, blue: b) }
}
extension Color { init(hex: UInt32) { self = RGB(hex).color } }

struct Theme {
    let skin: Skin
    /// Every skin has a dark and a light version.
    let light: Bool
    init(_ s: Skin, light: Bool = false) { skin = s; self.light = light }

    var palette: [RGB] {
        // neon on white is unreadable: the light Tron uses the same hues, deeper
        if skin == .tron && light { return [0xd61f33, 0xc77700, 0xa38f00, 0x109a43, 0x008aa3, 0x1f6fe0, 0x7446e0, 0xc81fbd, 0x3d5560].map { RGB($0) } }
        switch skin {
        case .soft: return [0xec5f57, 0xf08c3a, 0xd6a520, 0x3fb36b, 0x22aaa2, 0x4a8cf0, 0x7b6cf2, 0xd45cc4, 0x6f7896].map { RGB($0) }
        case .ios:  return [0xd8362e, 0xee8418, 0xd4a80f, 0x37a334, 0x16988f, 0x2c70d6, 0x6850c8, 0xc2459d, 0x687080].map { RGB($0) }
        case .tron: return [0xff2d3f, 0xff9d00, 0xffe600, 0x39ff6a, 0x00e5ff, 0x2f8bff, 0x9d6bff, 0xff3df2, 0xe8f6ff].map { RGB($0) }
        }
    }
    func rgb(_ i: Int) -> RGB { palette[((i % palette.count) + palette.count) % palette.count] }

    private func pick(_ soft: UInt32, _ ios: UInt32, _ tron: UInt32, light l: (UInt32, UInt32, UInt32)) -> Color {
        light ? Color(hex: skin == .soft ? l.0 : skin == .ios ? l.1 : l.2) : Color(hex: skin == .soft ? soft : skin == .ios ? ios : tron)
    }
    var dark: RGB { skin == .soft ? RGB(0x1b1d44) : skin == .ios ? RGB(0x1c1c1e) : RGB(0x03070d) }
    /// The ink of the light version: what words are written in, and what tile colours are deepened with.
    var ink: RGB { skin == .soft ? RGB(0x23254f) : skin == .ios ? RGB(0x1c1c1e) : RGB(0x06222b) }
    /// Words on the backdrop and the bars.
    var text: Color { light ? ink.color : .white }
    var accent: Color { pick(0x7c86ff, 0x2f6fe0, 0x00e5ff, light: (0x5560ee, 0x2f6fe0, 0x008aa3)) }
    var editTint: Color { pick(0xf0a03a, 0x2f6fe0, 0xff9d00, light: (0xd9821a, 0x2f6fe0, 0xc77700)) }
    var danger: Color { pick(0xef5148, 0xcf2019, 0xff2d3f, light: (0xdb3a31, 0xcf2019, 0xd61f33)) }
    var ok: Color { pick(0x5fd08a, 0x2fa84f, 0x39ff6a, light: (0x2f9e5b, 0x24893f, 0x109a43)) }
    var warn: Color { pick(0xf0b03a, 0xd98a0b, 0xff9d00, light: (0xb9770a, 0xa86a05, 0xb86c00)) }
    var dim: Color { pick(0xaab0d6, 0xc9cbd2, 0x7fa9b8, light: (0x6b7099, 0x55585f, 0x4a7482)) }
    var radius: CGFloat { skin == .soft ? 22 : skin == .ios ? 14 : 8 }
    var btnRadius: CGFloat { skin == .soft ? 16 : skin == .ios ? 8 : 6 }

    func font(_ size: CGFloat, _ w: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: skin == .ios ? .bold : w, design: skin == .soft ? .rounded : .default)
    }

    static let gloss = LinearGradient(stops: [
        .init(color: .white.opacity(0.42), location: 0), .init(color: .white.opacity(0.14), location: 0.5),
        .init(color: .black.opacity(0.04), location: 0.5), .init(color: .black.opacity(0.22), location: 1)],
        startPoint: .top, endPoint: .bottom)
}

/// Full-screen background of the skin.
struct Backdrop: View {
    let th: Theme
    var body: some View {
        if th.light { lightBody } else { darkBody }
    }
    @ViewBuilder private var lightBody: some View {
        switch th.skin {
        case .soft:
            ZStack {
                Color(hex: 0xeef0fb)
                RadialGradient(colors: [Color(hex: 0xd3d7ff), .clear], center: UnitPoint(x: 0.12, y: 0), startRadius: 0, endRadius: 700)
                RadialGradient(colors: [Color(hex: 0xf1d6f3), .clear], center: UnitPoint(x: 1, y: 1), startRadius: 0, endRadius: 700)
                RadialGradient(colors: [Color(hex: 0xcfe9f6), .clear], center: UnitPoint(x: 0.7, y: 0.1), startRadius: 0, endRadius: 500)
            }
        case .ios:
            ZStack {
                RadialGradient(colors: [Color(hex: 0xf1f2f5), Color(hex: 0xcdd0d7)], center: UnitPoint(x: 0.5, y: 0.4), startRadius: 0, endRadius: 900)
                Canvas { ctx, size in   // linen weave
                    var y: CGFloat = 0
                    while y < size.height { ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.black.opacity(0.03))); y += 3 }
                    var x: CGFloat = 0
                    while x < size.width { ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(.black.opacity(0.025))); x += 2 }
                }
            }
        case .tron:
            ZStack {
                Color(hex: 0xf3fafc)
                Canvas { ctx, size in
                    let c = GraphicsContext.Shading.color(Color(hex: 0x008aa3).opacity(0.11))
                    var y: CGFloat = 0
                    while y < size.height { ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: c); y += 43 }
                    var x: CGFloat = 0
                    while x < size.width { ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: c); x += 43 }
                }
            }
        }
    }
    @ViewBuilder private var darkBody: some View {
        switch th.skin {
        case .soft:
            ZStack {
                Color(hex: 0x12132b)
                RadialGradient(colors: [Color(hex: 0x2c2f7a), .clear], center: UnitPoint(x: 0.12, y: 0), startRadius: 0, endRadius: 700)
                RadialGradient(colors: [Color(hex: 0x4a2168), .clear], center: UnitPoint(x: 1, y: 1), startRadius: 0, endRadius: 700)
                RadialGradient(colors: [Color(hex: 0x123f63), .clear], center: UnitPoint(x: 0.7, y: 0.1), startRadius: 0, endRadius: 500)
            }
        case .ios:
            ZStack {
                RadialGradient(colors: [Color(hex: 0x4a4c52), Color(hex: 0x2a2b2f)], center: UnitPoint(x: 0.5, y: 0.4), startRadius: 0, endRadius: 900)
                Canvas { ctx, size in   // linen weave
                    var y: CGFloat = 0
                    while y < size.height { ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.white.opacity(0.035))); y += 3 }
                    var x: CGFloat = 0
                    while x < size.width { ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(.white.opacity(0.03))); x += 2 }
                }
            }
        case .tron:
            ZStack {
                Color(hex: 0x02060c)
                Canvas { ctx, size in
                    let c = GraphicsContext.Shading.color(Color(hex: 0x00e5ff).opacity(0.055))
                    var y: CGFloat = 0
                    while y < size.height { ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: c); y += 43 }
                    var x: CGFloat = 0
                    while x < size.width { ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: c); x += 43 }
                }
            }
        }
    }
}

/// Background of the top and bottom bars.
struct BarBack: View {
    let th: Theme
    var editing = false
    var body: some View {
        switch th.skin {
        case .soft: th.light ? Color.white.opacity(0.55) : Color.white.opacity(0.05)
        case .ios:
            ZStack {
                Color(hex: th.light ? 0xc3c6ce : 0x1d1d1f)
                LinearGradient(stops: [
                    .init(color: .white.opacity(0.34), location: 0), .init(color: .white.opacity(0.1), location: 0.5),
                    .init(color: .clear, location: 0.5), .init(color: .black.opacity(0.25), location: 1)], startPoint: .top, endPoint: .bottom)
            }
        case .tron:
            Color(hex: th.light ? 0xe6f3f6 : 0x060d17).overlay(alignment: .bottom) { Rectangle().fill((editing ? th.editTint : th.accent).opacity(0.3)).frame(height: 1) }
                .overlay(alignment: .top) { Rectangle().fill(th.accent.opacity(0.22)).frame(height: 1) }
        }
    }
}

/// Button look shared by the bars and dialogs.
/// An iPhone in landscape has less than half an iPad's height: bars, buttons and gaps are smaller there.
let isPhone = UIDevice.current.userInterfaceIdiom == .phone

struct Btn: ButtonStyle {
    let th: Theme
    var lit = false
    var tint: Color? = nil
    var height: CGFloat = isPhone ? 36 : 52
    var size: CGFloat = isPhone ? 15 : 18
    var dimmed = false
    /// Space left and right of the words; smaller in a narrow window.
    var pad: CGFloat = isPhone ? 12 : 20

    func makeBody(configuration: Configuration) -> some View {
        let t = tint ?? th.accent
        let shape = RoundedRectangle(cornerRadius: th.btnRadius, style: .continuous)
        return configuration.label
            .font(th.font(size)).lineLimit(1)
            .foregroundStyle(fg(t))
            .padding(.horizontal, pad).frame(height: height)
            .background { back(t, shape) }
            .opacity(configuration.isPressed ? 0.65 : 1)
            .contentShape(shape)
    }
    private func fg(_ t: Color) -> Color {
        if th.light {
            switch th.skin {
            case .soft: return lit ? .white : dimmed ? th.dim : th.text
            case .ios: return lit ? .white : th.text
            case .tron: return lit ? .white : (dimmed ? Color(hex: 0x9db8c0) : t)
            }
        }
        switch th.skin {
        case .soft: return dimmed ? th.dim : .white
        case .ios: return .white
        case .tron: return lit ? Color(hex: 0x02060c) : (dimmed ? Color(hex: 0x4d6f7a) : t)
        }
    }
    @ViewBuilder private func back(_ t: Color, _ shape: RoundedRectangle) -> some View {
        switch th.skin {
        case .soft:
            shape.fill(lit ? t : th.light ? th.ink.color.opacity(dimmed ? 0.05 : 0.1) : Color.white.opacity(dimmed ? 0.08 : 0.16))
        case .ios:
            shape.fill(lit ? t : Color(hex: th.light ? 0xeceef1 : 0x4b4d55)).overlay(shape.fill(Theme.gloss)).overlay(shape.stroke(th.light ? Color(hex: 0x6f727a) : .black, lineWidth: 1))
                .shadow(color: .black.opacity(th.light ? 0.2 : 0.4), radius: 2, y: 2)
        case .tron:
            shape.fill(lit ? t : th.light ? Color.white.opacity(0.7) : Color.black.opacity(0.35)).overlay(shape.stroke(dimmed ? Color(hex: th.light ? 0x9db8c0 : 0x4d6f7a) : t, lineWidth: 1.5))
                .shadow(color: (lit ? t : .clear).opacity(0.6), radius: 10)
        }
    }
}
