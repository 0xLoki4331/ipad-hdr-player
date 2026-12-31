import SwiftUI

/// How the player looks and moves. Chosen on the preview page, used by the preview page and the player alike.
struct Look: DynamicProperty {
    // No dots in these names: @AppStorage would then miss changes made elsewhere, such as a reset.
    @AppStorage("look_logoSize") var logoSize = 1.0
    /// 0 is the left and top end of where the logo may go, 1 the right and bottom.
    @AppStorage("look_logoAcross") var logoAcross = 0.0
    @AppStorage("look_logoDown") var logoDown = 0.0
    @AppStorage("look_logoFade") var logoFade = 0.45
    @AppStorage("look_logoGlass") var logoGlass = GlassKind.clear
    @AppStorage("look_logoStay") var logoStay = 4.0
    @AppStorage("look_logoEntrance") var logoEntrance = Entrance.grow
    @AppStorage("look_lettering") var lettering = Lettering.together
    @AppStorage("look_logoDuration") var logoDuration = 0.7

    @AppStorage("look_tapEffect") var tapEffect = TapEffect.bounce
    @AppStorage("look_playSwap") var playSwap = PlaySwap.morph

    @AppStorage("look_controlsEntrance") var controlsEntrance = Entrance.glide
    @AppStorage("look_controlsFeel") var controlsFeel = Feel.smooth
    @AppStorage("look_controlsDuration") var controlsDuration = 0.35

    @AppStorage("look_panelEntrance") var panelEntrance = Entrance.grow
    @AppStorage("look_panelFeel") var panelFeel = Feel.bouncy
    @AppStorage("look_panelDuration") var panelDuration = 0.4

    static func reset() {
        let defaults = UserDefaults.standard
        defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("look_") }.forEach(defaults.removeObject)
    }
}

enum GlassKind: String, CaseIterable {
    case clear = "Clear", frosted = "Frosted"
    var glass: Glass { self == .clear ? .clear : .regular }
}

/// How something comes on screen. It leaves the same way.
enum Entrance: String, CaseIterable {
    case glide = "Glide", grow = "Grow", shrink = "Shrink", blur = "Blur", fade = "Fade"
    /// Apple's own for Liquid Glass. Works only inside a GlassEffectContainer.
    case glass = "Glass"

    /// `edge` is where a glide starts, `corner` what growing and shrinking are anchored to.
    @MainActor func transition(from edge: CGSize, corner: UnitPoint) -> AnyTransition {
        switch self {
        case .glide: return AnyTransition.offset(edge).combined(with: .opacity)
        case .grow: return AnyTransition.scale(scale: 0.8, anchor: corner).combined(with: .opacity)
        case .shrink: return AnyTransition.scale(scale: 1.3, anchor: corner).combined(with: .opacity)
        case .blur: return AnyTransition(.blurReplace)
        case .fade, .glass: return .opacity
        }
    }
}

extension View {
    func arrives(_ entrance: Entrance, from edge: CGSize, corner: UnitPoint, reduceMotion: Bool) -> some View {
        glassEffectTransition(entrance == .glass ? .materialize : .matchedGeometry)
            .transition(reduceMotion ? .opacity : entrance.transition(from: edge, corner: corner))
    }
}

/// How the name inside the logo's glass appears.
enum Lettering: String, CaseIterable {
    case together = "Slide Together", focus = "Focus", flip = "Flip", roll = "Roll Up", light = "Light Up"
}

/// Apple's springs, and a plain ease.
enum Feel: String, CaseIterable {
    case smooth = "Smooth", snappy = "Snappy", bouncy = "Bouncy", springy = "Extra Bouncy", even = "Even"

    func animation(_ duration: Double) -> Animation {
        switch self {
        case .smooth: return .smooth(duration: duration)
        case .snappy: return .snappy(duration: duration)
        case .bouncy: return .bouncy(duration: duration)
        case .springy: return .bouncy(duration: duration, extraBounce: 0.25)
        case .even: return .easeInOut(duration: duration)
        }
    }
}

/// Apple's symbol effects that play once and work on every symbol. Variable colour and drawing need special symbols.
enum TapEffect: String, CaseIterable {
    case bounce = "Bounce", wiggle = "Wiggle", rotate = "Rotate", breathe = "Breathe", pulse = "Pulse"
}

/// How play and pause change into each other.
enum PlaySwap: String, CaseIterable {
    case morph = "Morph", downUp = "Down, Up", upUp = "Up, Up", offUp = "Off, Up"

    var transition: ContentTransition {
        switch self {
        case .morph: return .symbolEffect(.replace)
        case .downUp: return .symbolEffect(.replace.downUp)
        case .upUp: return .symbolEffect(.replace.upUp)
        case .offUp: return .symbolEffect(.replace.offUp)
        }
    }
}
