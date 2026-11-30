import UIKit

/// Taptic Engine patterns for the page turn and stamping. Generators are kept
/// warm so taps land in sync with what's on screen.
final class Haptics {
    private let selection = UISelectionFeedbackGenerator()
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)

    init() {
        [soft, light, medium, rigid, heavy].forEach { $0.prepare() }
        selection.prepare()
    }

    func play(_ style: String, intensity: Double) {
        let amount = CGFloat(max(0.05, min(1, intensity)))
        switch style {
        case "selection": selection.selectionChanged(); selection.prepare()
        case "light": light.impactOccurred(intensity: amount); light.prepare()
        case "medium": medium.impactOccurred(intensity: amount); medium.prepare()
        case "rigid": rigid.impactOccurred(intensity: amount); rigid.prepare()
        case "heavy": heavy.impactOccurred(intensity: amount); heavy.prepare()
        default: soft.impactOccurred(intensity: amount); soft.prepare()
        }
    }
}
