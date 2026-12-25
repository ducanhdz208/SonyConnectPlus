import SwiftUI
import SonyKit

/// The colour field behind the glass. Liquid Glass refracts what's under it, so this is what gives it life:
/// a soft mesh in the current mode's colours that flows to the next mode's when it changes.
struct Backdrop: View {
    let mode: NoiseMode
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let c = mode.palette(scheme)
        MeshGradient(
            width: 3, height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.45], [0.62, 0.38], [1, 0.55],
                [0, 1], [0.4, 1], [1, 1],
            ],
            colors: [
                c[0], c[1], c[0],
                c[2], c[0], c[1],
                c[0], c[2], c[0],
            ],
            smoothsColors: true
        )
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.8), value: mode)
        .animation(.easeInOut(duration: 0.8), value: scheme)
    }
}
