import SwiftUI
import SonyKit

/// Presets as chips, the curve they make, and the band faders. Every preset shows its own curve on the faders;
/// only Custom lets you drag them.
struct EqualizerCard: View {
    @Environment(HeadphonesStore.self) private var store

    var body: some View {
        if let eq = store.equalizer {
            let tint = store.mode.accent
            let editable = eq.preset == .manual
            GlassCard(spacing: 16) {
                CardHeader(title: "Equalizer", symbol: "slider.vertical.3") {
                    Text(eq.preset.name)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .contentTransition(.interpolate)
                }
                EQCurve(bands: eq.bands, range: eq.bandRange, tint: tint)
                    .frame(height: 96)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: eq.isTenBand ? 2 : 5), spacing: 8) {
                    ForEach(eq.presets) { preset in
                        ChoiceChip(title: preset.name, selected: eq.preset == preset, tint: tint) {
                            store.setEqualizerPreset(preset)
                        }
                    }
                }
                BandFaders(eq: eq, tint: tint, editable: editable)
                Label(editable ? "Drag a band to shape your own sound" : "Choose Custom to adjust the bands",
                      systemImage: editable ? "hand.draw" : "lock")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                    .contentTransition(.interpolate)
            }
            .animation(.snappy, value: eq.preset)
        }
    }
}

/// A smooth curve through the band values, filled down to the zero line. It morphs from one preset's shape to
/// the next instead of jumping.
struct EQCurve: View {
    let bands: [Int]
    let range: ClosedRange<Int>
    let tint: Color

    var body: some View {
        let values = AnimatableValues(bands.map(Double.init))
        ZStack {
            ZeroLine(range: range)
                .stroke(.primary.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            EQCurveShape(values: values, range: range, closed: true)
                .fill(LinearGradient(colors: [tint.opacity(0.45), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
            EQCurveShape(values: values, range: range, closed: false)
                .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .shadow(color: tint.opacity(0.6), radius: 6)
        }
        .animation(.spring(duration: 0.6, bounce: 0.25), value: bands)
    }
}

private nonisolated struct ZeroLine: Shape {
    let range: ClosedRange<Int>

    func path(in rect: CGRect) -> Path {
        let y = EQCurveShape.y(Double(max(range.lowerBound, min(0, range.upperBound))), range: range, in: rect)
        return Path { path in
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
    }
}

nonisolated struct EQCurveShape: Shape {
    var values: AnimatableValues
    let range: ClosedRange<Int>
    let closed: Bool

    var animatableData: AnimatableValues {
        get { values }
        set { values = newValue }
    }

    static func y(_ value: Double, range: ClosedRange<Int>, in rect: CGRect) -> CGFloat {
        let span = Double(range.upperBound - range.lowerBound)
        let fraction = (value - Double(range.lowerBound)) / span
        return rect.minY + 6 + (1 - fraction) * (rect.height - 12)
    }

    func path(in rect: CGRect) -> Path {
        let bands = values.values
        guard bands.count > 1 else { return Path() }
        let step = rect.width / CGFloat(bands.count - 1)
        let points = bands.enumerated().map { CGPoint(x: rect.minX + CGFloat($0.offset) * step, y: Self.y($0.element, range: range, in: rect)) }
        return Path { path in
            path.move(to: points[0])
            // Catmull-Rom through the points.
            for index in 0..<(points.count - 1) {
                let p0 = points[max(index - 1, 0)], p1 = points[index], p2 = points[index + 1], p3 = points[min(index + 2, points.count - 1)]
                path.addCurve(to: p2,
                              control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                              control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
            }
            if closed {
                path.addLine(to: CGPoint(x: points[points.count - 1].x, y: rect.maxY))
                path.addLine(to: CGPoint(x: points[0].x, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}

/// A list of numbers SwiftUI can interpolate, so a shape can animate between two sets of band values.
nonisolated struct AnimatableValues: VectorArithmetic {
    var values: [Double]

    init(_ values: [Double]) { self.values = values }

    static var zero: AnimatableValues { AnimatableValues([]) }

    // Lists of different lengths are padded with zeros.
    private static func combine(_ a: AnimatableValues, _ b: AnimatableValues, _ op: (Double, Double) -> Double) -> AnimatableValues {
        let count = max(a.values.count, b.values.count)
        return AnimatableValues((0..<count).map {
            op($0 < a.values.count ? a.values[$0] : 0, $0 < b.values.count ? b.values[$0] : 0)
        })
    }

    static func + (a: AnimatableValues, b: AnimatableValues) -> AnimatableValues { combine(a, b, +) }
    static func - (a: AnimatableValues, b: AnimatableValues) -> AnimatableValues { combine(a, b, -) }

    mutating func scale(by rhs: Double) {
        values = values.map { $0 * rhs }
    }

    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
}

/// One vertical fader per band, plus Clear Bass on the five-band layout.
struct BandFaders: View {
    @Environment(HeadphonesStore.self) private var store
    let eq: EqualizerState
    let tint: Color
    let editable: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: eq.isTenBand ? 4 : 10) {
            if !eq.isTenBand {
                Fader(label: "Bass", value: eq.clearBass, range: -10...10, tint: tint, editable: editable, highlighted: true) {
                    store.setClearBass($0)
                }
                Divider().frame(height: 150).padding(.horizontal, 2)
            }
            ForEach(Array(zip(eq.bandLabels, eq.bands).enumerated()), id: \.offset) { index, band in
                Fader(label: band.0, value: band.1, range: eq.bandRange, tint: tint, editable: editable) {
                    store.setBand(index, to: $0)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct Fader: View {
    let label: String
    let value: Int
    let range: ClosedRange<Int>
    let tint: Color
    var editable = true
    var highlighted = false
    let onChange: (Int) -> Void

    @State private var dragValue: Int?

    var body: some View {
        let shown = dragValue ?? value
        VStack(spacing: 8) {
            Text(range.lowerBound < 0 && shown > 0 ? "+\(shown)" : "\(shown)")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(highlighted ? tint : .primary)
                .contentTransition(.numericText(value: Double(shown)))
                .frame(height: 14)
            GeometryReader { proxy in
                let height = proxy.size.height
                let fraction = CGFloat(shown - range.lowerBound) / CGFloat(range.upperBound - range.lowerBound)
                let zero = range.lowerBound < 0 ? CGFloat(-range.lowerBound) / CGFloat(range.upperBound - range.lowerBound) : 0
                ZStack(alignment: .bottom) {
                    Capsule().fill(.primary.opacity(0.08))
                    // The fill grows from the zero line, up or down.
                    Capsule()
                        .fill(tint.gradient)
                        .opacity(editable ? 1 : 0.55)
                        .frame(height: max(abs(fraction - zero) * height, 4))
                        .offset(y: -min(fraction, zero) * height)
                    Circle()
                        .fill(editable ? Color.white : Color.white.opacity(0.75))
                        .shadow(color: .black.opacity(editable ? 0.3 : 0.12), radius: 3, y: 1)
                        .frame(width: editable ? 18 : 12, height: editable ? 18 : 12)
                        .offset(y: -fraction * (height - 18) - (editable ? 0 : 3))
                }
                .frame(width: 18)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let fraction = 1 - min(max((drag.location.y - 9) / (height - 18), 0), 1)
                            let newValue = range.lowerBound + Int((fraction * CGFloat(range.upperBound - range.lowerBound)).rounded())
                            if newValue != shown {
                                dragValue = newValue
                                onChange(newValue)
                            }
                        }
                        .onEnded { _ in dragValue = nil },
                    isEnabled: editable
                )
            }
            .frame(height: 140)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(highlighted ? tint : .secondary)
                .lineLimit(1)
                .fixedSize()
        }
        .frame(minWidth: 26, maxWidth: .infinity)
        // A preset change slides the faders to the new curve; a drag follows the pointer without lag.
        .animation(dragValue == nil ? .spring(duration: 0.6, bounce: 0.25) : nil, value: shown)
        .animation(.snappy, value: editable)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(shown)")
        .accessibilityAdjustableAction { direction in
            guard editable else { return }
            switch direction {
            case .increment: onChange(min(value + 1, range.upperBound))
            case .decrement: onChange(max(value - 1, range.lowerBound))
            @unknown default: break
            }
        }
    }
}
