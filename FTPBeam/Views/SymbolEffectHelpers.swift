import SwiftUI

struct RotateSymbolEffectModifier: ViewModifier {
    let trigger: Int

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.symbolEffect(.rotate, value: trigger)
        } else {
            content.symbolEffect(.bounce, value: trigger)
        }
    }
}

extension View {
    func rotateSymbolEffect(trigger: Int) -> some View {
        modifier(RotateSymbolEffectModifier(trigger: trigger))
    }
}
