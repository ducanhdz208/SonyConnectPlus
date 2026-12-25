import SwiftUI
import SonyKit

/// Noise Canceling / Ambient / Off as three pieces of glass that melt together into one bar. At rest the
/// selected one takes the mode's tint. Press and hold drops the tint and lifts a clear glass lens you can
/// drag to another mode; on release the tint comes back on the new mode.
struct ModeSwitcher: View {
    @Environment(HeadphonesStore.self) private var store
    var compact = false

    /// Centre x of the lens while the pointer is down; nil when idle.
    @State private var dragX: CGFloat?
    @State private var lifted = false

    private var gap: CGFloat { compact ? 4 : 6 }
    private var merge: CGFloat { compact ? 10 : 14 }
    private var height: CGFloat { compact ? 52 : 66 }
    private var corner: CGFloat { compact ? 16 : 20 }
    /// How far the lifted lens grows past the segment's outline, the same on every side.
    private var lensGrow: CGFloat { compact ? 5 : 7 }

    private let lift = Animation.spring(response: 0.32, dampingFraction: 0.72)
    private let settle = Animation.spring(response: 0.42, dampingFraction: 0.8)

    private var modes: [NoiseMode] { Array(NoiseMode.allCases) }

    var body: some View {
        GeometryReader { geo in
            let count = CGFloat(modes.count)
            let segW = (geo.size.width - gap * (count - 1)) / count
            let lensX = dragX ?? center(of: store.mode, segW)
            let hot = lifted ? mode(at: lensX, segW) : store.mode

            ZStack(alignment: .leading) {
                // Three glass segments that melt into each other at the seams
                GlassEffectContainer(spacing: merge) {
                    HStack(spacing: gap) {
                        ForEach(modes) { m in
                            Color.clear
                                .frame(width: segW, height: height)
                                .glassEffect(m == store.mode && !lifted ? .regular.tint(m.accent) : .regular,
                                             in: .rect(cornerRadius: corner, style: .continuous))
                        }
                    }
                }

                // Draggable lens, only while pressed
                // Starts exactly on the segment's outline and grows evenly past it while lifted.
                // Not mounted at rest, so no idle glass layer.
                if lifted {
                    Color.clear
                        .glassEffect(.clear.interactive(),
                                     in: .rect(cornerRadius: corner + lensGrow, style: .continuous))
                        .frame(width: segW + lensGrow * 2, height: height + lensGrow * 2)
                        .position(x: lensX, y: height / 2)
                        .transition(.opacity)
                }

                // Labels
                HStack(spacing: gap) {
                    ForEach(modes) { m in
                        label(m, isOn: m == hot)
                            .frame(width: segW, height: height)
                    }
                }
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(drag(segW: segW, width: geo.size.width))
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Noise control, \(store.mode.shortName)")
        .accessibilityAdjustableAction { dir in
            guard let i = modes.firstIndex(of: store.mode) else { return }
            if dir == .increment, i < modes.count - 1 { store.setMode(modes[i + 1]) }
            if dir == .decrement, i > 0 { store.setMode(modes[i - 1]) }
        }
    }

    // MARK: Gesture

    private func drag(segW: CGFloat, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                let x = clamp(v.location.x, segW, width)
                if !lifted {
                    withAnimation(lift) { lifted = true; dragX = x }
                } else {
                    withAnimation(.interactiveSpring(response: 0.22, dampingFraction: 0.86)) { dragX = x }
                }
            }
            .onEnded { v in
                let target = mode(at: clamp(v.location.x, segW, width), segW)
                withAnimation(settle) {
                    if target != store.mode { store.setMode(target) }
                    dragX = nil
                    lifted = false
                }
            }
    }

    private func clamp(_ x: CGFloat, _ segW: CGFloat, _ width: CGFloat) -> CGFloat {
        min(max(x, segW / 2), width - segW / 2)
    }

    private func center(of m: NoiseMode, _ segW: CGFloat) -> CGFloat {
        let i = CGFloat(modes.firstIndex(of: m) ?? 0)
        return segW / 2 + i * (segW + gap)
    }

    private func mode(at x: CGFloat, _ segW: CGFloat) -> NoiseMode {
        let i = Int((x / (segW + gap)).rounded(.down))
        return modes[min(max(i, 0), modes.count - 1)]
    }

    // MARK: Label

    private func label(_ m: NoiseMode, isOn: Bool) -> some View {
        VStack(spacing: compact ? 3 : 6) {
            Image(systemName: m.symbol)
                .font(.system(size: compact ? 14 : 17, weight: .semibold))
                .symbolEffect(.bounce, value: isOn)
            Text(m.shortName)
                .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 6)
        .foregroundStyle(labelStyle(isOn))
        .animation(.snappy(duration: 0.18), value: isOn)
        .animation(.snappy(duration: 0.18), value: lifted)
    }

    /// Rest: white on the tinted mode, primary on the others. Lifted: the mode under the lens stands out.
    private func labelStyle(_ isOn: Bool) -> Color {
        if lifted { return isOn ? .primary : .secondary }
        return isOn ? .white : .primary
    }
}
