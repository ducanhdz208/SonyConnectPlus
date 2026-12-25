import SwiftUI
import SonyKit

// The app's one look: Liquid Glass over a colour field that follows the noise mode.

extension NoiseMode {
    var symbol: String {
        switch self {
        case .noiseCancelling: "waveform.path.badge.minus"
        case .ambient: "ear"
        case .off: "speaker.wave.2"
        }
    }

    var shortName: String {
        switch self {
        case .noiseCancelling: "Noise Canceling"
        case .ambient: "Ambient"
        case .off: "Off"
        }
    }

    /// Tints the selected mode, the controls that belong to it and the backdrop.
    var accent: Color {
        switch self {
        case .noiseCancelling: Color(red: 0.36, green: 0.42, blue: 1.0)
        case .ambient: Color(red: 0.12, green: 0.78, blue: 0.70)
        case .off: Color(red: 0.62, green: 0.60, blue: 0.70)
        }
    }

    /// Three colours for the backdrop's mesh.
    func palette(_ scheme: ColorScheme) -> [Color] {
        let dark = scheme == .dark
        switch self {
        case .noiseCancelling:
            return dark ? [Color(red: 0.05, green: 0.06, blue: 0.20), Color(red: 0.24, green: 0.20, blue: 0.75), Color(red: 0.55, green: 0.18, blue: 0.70)]
                        : [Color(red: 0.80, green: 0.84, blue: 1.00), Color(red: 0.55, green: 0.60, blue: 1.00), Color(red: 0.85, green: 0.70, blue: 1.00)]
        case .ambient:
            return dark ? [Color(red: 0.02, green: 0.12, blue: 0.14), Color(red: 0.05, green: 0.55, blue: 0.52), Color(red: 0.20, green: 0.45, blue: 0.80)]
                        : [Color(red: 0.78, green: 0.97, blue: 0.93), Color(red: 0.45, green: 0.88, blue: 0.80), Color(red: 0.65, green: 0.82, blue: 1.00)]
        case .off:
            return dark ? [Color(red: 0.07, green: 0.07, blue: 0.09), Color(red: 0.25, green: 0.24, blue: 0.30), Color(red: 0.35, green: 0.30, blue: 0.38)]
                        : [Color(red: 0.93, green: 0.93, blue: 0.95), Color(red: 0.78, green: 0.78, blue: 0.84), Color(red: 0.86, green: 0.82, blue: 0.88)]
        }
    }
}

/// A rounded pane of glass holding one group of controls.
struct GlassCard<Content: View>: View {
    var spacing: CGFloat = 14
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

struct CardHeader<Trailing: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension CardHeader where Trailing == EmptyView {
    init(title: String, symbol: String) {
        self.init(title: title, symbol: symbol) { EmptyView() }
    }
}

/// A switch with a title and a one-line explanation.
struct SettingToggle: View {
    let title: String
    let subtitle: String
    let isOn: Bool
    let action: @MainActor (Bool) -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Toggle(title, isOn: Binding(get: { isOn }, set: { action($0) }))
                .toggleStyle(.switch)
                .labelsHidden()
        }
    }
}

/// A small capsule button for actions inside a glass card.
struct PillButton: View {
    let title: String
    var tint: Color?
    let action: () -> Void

    init(_ title: String, tint: Color? = nil, action: @escaping () -> Void) {
        self.title = title
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .foregroundStyle(tint == nil ? Color.primary : Color.white)
                .background(Capsule().fill(tint.map { AnyShapeStyle($0.gradient) } ?? AnyShapeStyle(.primary.opacity(0.09))))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// A small selectable capsule, for choices inside a glass card (glass on glass would muddy it).
struct ChoiceChip: View {
    let title: String
    let selected: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background {
                    Capsule().fill(selected ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(.primary.opacity(0.07)))
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.25), value: selected)
    }
}

/// The product cutout for the connected model and colour ("WH-1000XM5", silver -> asset "wh-1000xm5-silver"),
/// or a headphones glyph.
struct ProductImage: View {
    let deviceName: String
    var finish = ProductFinish.standard
    let size: CGFloat

    var body: some View {
        if let image = NSImage(named: finish.assetName(model: deviceName)) ?? NSImage(named: ProductFinish.standard.assetName(model: deviceName)) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "headphones")
                .font(.system(size: size * 0.46, weight: .thin))
                .frame(width: size, height: size)
        }
    }
}

extension BatteryState {
    static func symbol(_ level: Int?, charging: Bool) -> String {
        guard let level else { return "battery.0percent" }
        if charging { return "battery.100percent.bolt" }
        return switch level {
        case ...10: "battery.0percent"
        case ...35: "battery.25percent"
        case ...60: "battery.50percent"
        case ...85: "battery.75percent"
        default: "battery.100percent"
        }
    }
}
