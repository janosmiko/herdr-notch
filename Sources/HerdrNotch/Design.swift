import AppKit
import SwiftUI

// Sizes, colours, motion and the frosted-glass surface shared by every view.

// MARK: - Design values

struct Geometry: Equatable {
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    var hasNotch = true                      // false: the middle is free, so it shows the most urgent agent
    static let headlineWidth: CGFloat = 320
    static let minHeadlineWidth: CGFloat = 180  // about a MacBook notch, so a short title still reads as a bar
    static let ear: CGFloat = 58
    static let wideEar: CGFloat = 98           // room for a wait time, or for an announcement under the notch
    static let panelWidth: CGFloat = 420
    static let traceWidth: CGFloat = 720
    static let announceHeight: CGFloat = 30
    static let maxPanelHeight: CGFloat = 540
    static let cardWidth: CGFloat = 340
    static let cardGap: CGFloat = 10
    static let margin: CGFloat = 44          // room around everything for shadows

    /// How far below the top of the screen the open panel floats. Without a hardware notch to fill the gap above it,
    /// the panel hangs from the top edge instead, or the menu bar shows an empty strip where the pill was.
    var detach: CGFloat { hasNotch ? notchHeight + 8 : 0 }
    var openTopRadius: CGFloat { hasNotch ? 22 : 0 }

    func closedWidth(ear: CGFloat) -> CGFloat { notchWidth + 2 * ear }

    /// The closed bar, set with `defaults write local.herdr-notch barHeight|barTop|barRadius`, for example to match menu bar pills.
    var customBarHeight: CGFloat?
    var barTop: CGFloat = 0
    var barRadius: CGFloat = 10
    var barHeight: CGFloat { customBarHeight ?? notchHeight }
    /// A bar with a gap above it floats, so its top corners round too.
    var barTopRadius: CGFloat { barTop > 0 ? barRadius : 0 }

    mutating func applyBar(_ d: UserDefaults) {
        if d.object(forKey: "barHeight") != nil { customBarHeight = d.double(forKey: "barHeight") }
        if d.object(forKey: "barTop") != nil { barTop = d.double(forKey: "barTop") }
        if d.object(forKey: "barRadius") != nil { barRadius = d.double(forKey: "barRadius") }
    }
}

/// Text strengths, from the herdr-radar sidebar on TokyoNight Storm.
enum Ink {
    static let primary = Color(hex: 0xc0caf5)
    static let secondary = Color(hex: 0xa8abbd)
    static let tertiary = Color(hex: 0x8b8e9c)
    static let hairline = Color.white.opacity(0.09)
    static let hover = Color(hex: 0x414868).opacity(0.7)
    static let selected = Color(hex: 0x414868)
    static let surface = Color(hex: 0x1f2335)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }
}

/// The terminal's look: Ghostty's font, and the herdr-radar icon font for agent logos and state marks.
enum Term {
    static let family = NSFont(name: "IosevkaTermNFM", size: 12) != nil ? "IosevkaTerm Nerd Font Mono" : nil
    static let hasIcons = NSFont(name: "Herdr-Agent-Icons-Max-Regular", size: 12) != nil
    static let spinner = ["⣷", "⣯", "⣟", "⡿", "⢿", "⣻", "⣽", "⣾"]
    /// herdr-cmd-status's running icon: the Nerd Font terminal glyph.
    static let shell = family != nil ? "\u{F489}" : "$"
    /// herdr-cmd-status's failed icon: the Nerd Font xmark.
    static let failed = family != nil ? "\u{F00D}" : "✗"

    /// The radar's mark for a state. Without its font, the radar's own text marks.
    static func glyph(_ s: AgentState) -> String {
        switch s {
        case .done: return hasIcons ? "\u{E1C0}" : "✓"
        case .blocked: return hasIcons ? "\u{E1C1}" : "?"
        case .working: return hasIcons ? "\u{E1C2}" : "○"
        case .idle: return hasIcons ? "\u{E1C2}" : "·"
        }
    }

    // Codepoints from herdr-radar lib/logos.js.
    static let logos: [String: String] = [
        "claude": "\u{E1A0}", "codex": "\u{E1A1}", "opencode": "\u{E1A2}", "cline": "\u{E1A4}", "kimi": "\u{E1A6}",
        "kilo": "\u{E1A7}", "pi": "\u{E1A9}", "cursor": "\u{E1AB}", "copilot": "\u{E1AC}", "gemini": "\u{E1AE}",
        "qwen": "\u{E1B0}", "kiro": "\u{E1B3}", "amp": "\u{E1B4}", "muse": "\u{E1B9}", "crush": "\u{E1BA}",
    ]
    static func logo(_ app: String) -> String? { hasIcons ? logos[app == "claude-code" ? "claude" : app] : nil }
    static func logoColor(_ app: String) -> Color { app == "claude-code" ? Color(hex: 0xd97757) : Color(hex: 0xe9e9f0) }

    /// The width of text in `Font.term`. The font is monospaced, so bold text has the same width.
    static func textWidth(_ s: String, size: CGFloat) -> CGFloat {
        let font = NSFont(name: "IosevkaTermNFM", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        return ceil((s as NSString).size(withAttributes: [.font: font]).width)
    }
}

extension Font {
    static func term(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        guard let family = Term.family else { return .system(size: size, weight: weight, design: .monospaced) }
        return .custom(family, size: size).weight(weight)
    }
    static func icons(size: CGFloat) -> Font { .custom("Herdr Agent Icons Max", size: size) }
}

enum Motion {
    static let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    static let quick = Animation.easeOut(duration: 0.14)
    static var open: Animation { reduced ? quick : .spring(response: 0.5, dampingFraction: 0.84) }
    static var close: Animation { reduced ? quick : .spring(response: 0.36, dampingFraction: 1) }
    static var card: Animation { reduced ? quick : .spring(response: 0.38, dampingFraction: 0.9) }
    static var select: Animation { reduced ? quick : .spring(response: 0.34, dampingFraction: 0.86) }
    static var glide: Animation { reduced ? quick : .spring(response: 0.26, dampingFraction: 0.88) }

    /// How long the pointer stays outside before the panel closes. A switch between list and trace
    /// shrinks the panel away from a pointer that did not move, so the panel waits longer then.
    static func closeDelay(sinceResize: TimeInterval?) -> TimeInterval {
        guard let s = sinceResize, s < 1.5 else { return 0.28 }
        return 1.2
    }
}

// MARK: - Frost

/// The system's frosted glass: a live blur of whatever is behind the window.
/// A behind-window blur ignores ordinary clipping, so it is cut to shape with a mask drawn from the very same
/// path as the visible edge, at the view's real size. One source for both means the corners cannot disagree.
final class FrostView: NSVisualEffectView {
    var radius: CGFloat = 0 { didSet { if radius != oldValue { masked = .zero; needsLayout = true } } }
    var topRadius: CGFloat = 0 { didSet { if topRadius != oldValue { masked = .zero; needsLayout = true } } }
    private var masked = NSSize.zero

    override func layout() {
        super.layout()
        let size = bounds.size
        guard size != masked, size.width > 0, size.height > 0 else { return }
        masked = size
        let path = NotchShape(radius: radius, topRadius: topRadius).path(in: CGRect(origin: .zero, size: size)).cgPath
        maskImage = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.addPath(path); ctx.setFillColor(.black); ctx.fillPath()
            return true
        }
    }
}

struct Frost: NSViewRepresentable {
    var radius: CGFloat
    var topRadius: CGFloat

    func makeNSView(context: Context) -> FrostView {
        let v = FrostView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .vibrantDark)
        v.radius = radius; v.topRadius = topRadius
        return v
    }
    func updateNSView(_ v: FrostView, context: Context) { v.radius = radius; v.topRadius = topRadius }
}

/// The notch's surface: frosted glass both closed, where it hugs the hardware notch, and open, where it floats free.
struct PanelBackdrop: View {
    let open: Bool
    var closedRadius: CGFloat = 10
    var topRadius: CGFloat = 0
    var body: some View {
        ZStack {
            Frost(radius: open ? 22 : closedRadius, topRadius: topRadius)
            Ink.surface.opacity(open ? 0.82 : 0.9)
        }
    }
}

/// Content arrives out of a blur and leaves back into one.
struct FrostFade: ViewModifier {
    let amount: CGFloat
    func body(content: Content) -> some View {
        content.blur(radius: Motion.reduced ? 0 : amount * 9).opacity(1 - amount)
    }
}
extension AnyTransition {
    static var frost: AnyTransition { .modifier(active: FrostFade(amount: 1), identity: FrostFade(amount: 0)) }
}
