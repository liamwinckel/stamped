import UIKit
#if os(visionOS)
/// Apple Vision Pro has no Taptic Engine: haptics are quietly skipped.
final class Haptics {
    init(view: UIView?) {}
    func play(_ style: String, intensity: Double) {}
}
#else
import CoreHaptics

/// Taptic Engine patterns for the page turn and stamping. Uses Core Haptics
/// (crisp, tunable taps) and falls back to UIKit feedback generators.
final class Haptics {
    private var engine: CHHapticEngine?
    private weak var view: UIView?
    private lazy var selection = UISelectionFeedbackGenerator()
    private var impacts: [UIImpactFeedbackGenerator.FeedbackStyle: UIImpactFeedbackGenerator] = [:]

    init(view: UIView?) {
        self.view = view
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let engine = try CHHapticEngine()
            engine.playsHapticsOnly = true
            engine.isAutoShutdownEnabled = true
            engine.resetHandler = { [weak engine] in try? engine?.start() }
            try engine.start()
            self.engine = engine
        } catch {
            engine = nil
        }
    }

    func play(_ style: String, intensity: Double) {
        let amount = Float(max(0.05, min(1, intensity)))
        // Sharpness gives each style its character: soft = thud, rigid = knock, selection = click.
        let (scale, sharpness): (Float, Float) = {
            switch style {
            case "selection": return (0.55, 0.9)
            case "light": return (0.6, 0.5)
            case "medium": return (0.8, 0.5)
            case "rigid": return (0.9, 0.95)
            case "heavy": return (1.0, 0.3)
            default: return (0.75, 0.15)   // soft
            }
        }()
        if let engine, playCore(engine, intensity: min(1, amount * scale + 0.1), sharpness: sharpness) { return }
        playUIKit(style, amount: CGFloat(amount))
    }

    private func playCore(_ engine: CHHapticEngine, intensity: Float, sharpness: Float) -> Bool {
        do {
            let event = CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
            ], relativeTime: 0)
            try engine.start()
            try engine.makePlayer(with: CHHapticPattern(events: [event], parameters: [])).start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            return false
        }
    }

    private func playUIKit(_ style: String, amount: CGFloat) {
        if style == "selection" { selection.selectionChanged(); return }
        let kind: UIImpactFeedbackGenerator.FeedbackStyle = {
            switch style {
            case "light": return .light
            case "medium": return .medium
            case "rigid": return .rigid
            case "heavy": return .heavy
            default: return .soft
            }
        }()
        let generator = impacts[kind] ?? {
            let g: UIImpactFeedbackGenerator
            if #available(iOS 17.5, *), let view { g = UIImpactFeedbackGenerator(style: kind, view: view) } else { g = UIImpactFeedbackGenerator(style: kind) }
            impacts[kind] = g
            return g
        }()
        generator.impactOccurred(intensity: amount)
        generator.prepare()
    }
}
#endif
