import SwiftUI
import SonyKit

/// Noise Canceling / Ambient / Off as three pieces of glass that flow together into one bar. The selected
/// one takes the mode's tint, and the tint slides across as the glass reshapes.
struct ModeSwitcher: View {
    @Environment(HeadphonesStore.self) private var store
    var compact = false
    @Namespace private var glass

    var body: some View {
        GlassEffectContainer(spacing: compact ? 10 : 14) {
            HStack(spacing: 0) {
                ForEach(NoiseMode.allCases) { mode in
                    segment(mode)
                }
            }
        }
        .animation(.bouncy(duration: 0.45), value: store.mode)
    }

    private func segment(_ mode: NoiseMode) -> some View {
        let selected = store.mode == mode
        return Button {
            store.setMode(mode)
        } label: {
            VStack(spacing: compact ? 3 : 6) {
                Image(systemName: mode.symbol)
                    .font(.system(size: compact ? 14 : 17, weight: .semibold))
                    .symbolEffect(.bounce, value: selected)
                Text(mode.shortName)
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(selected ? Color.white : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, compact ? 9 : 14)
            .padding(.horizontal, 6)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .glassEffect(selected ? .regular.tint(mode.accent).interactive() : .regular.interactive(),
                     in: RoundedRectangle(cornerRadius: compact ? 16 : 20, style: .continuous))
        .glassEffectID(mode, in: glass)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
