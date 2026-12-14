import SwiftUI
import SonyKit

/// The headphones themselves: product image on a glow, the model name, and glass chips for battery and codec.
struct HeroView: View {
    @Environment(HeadphonesStore.self) private var store

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(store.mode.accent.gradient)
                    .frame(width: 170, height: 170)
                    .blur(radius: 60)
                    .opacity(0.65)
                ProductImage(deviceName: store.deviceName, finish: store.finish, size: 210)
                    .shadow(color: .black.opacity(0.25), radius: 18, y: 12)
            }
            .frame(height: 220)

            Text(store.deviceName)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            StatusChips()
        }
        .animation(.easeInOut(duration: 0.6), value: store.mode)
    }
}

/// Battery (per earbud and case on true-wireless models), codec and demo state, as glass capsules.
struct StatusChips: View {
    @Environment(HeadphonesStore.self) private var store
    /// Smaller chips, and no demo badge, for the menu-bar panel.
    var compact = false

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 6) {
                if let battery = store.battery {
                    if battery.isDual {
                        chip(budText("L", battery.left), symbol: BatteryState.symbol(battery.left, charging: battery.leftCharging),
                             warn: (battery.left ?? 100) <= 20 && !battery.leftCharging, dimmed: battery.left == nil)
                        chip(budText("R", battery.right), symbol: BatteryState.symbol(battery.right, charging: battery.rightCharging),
                             warn: (battery.right ?? 100) <= 20 && !battery.rightCharging, dimmed: battery.right == nil)
                        if let caseLevel = battery.caseLevel {
                            chip("Case \(caseLevel)%", symbol: BatteryState.symbol(caseLevel, charging: battery.caseCharging))
                        }
                    } else if let level = battery.level {
                        chip("\(level)%", symbol: BatteryState.symbol(level, charging: battery.charging),
                             warn: level <= 20 && !battery.charging)
                    }
                }
                if let codec = store.capabilities.codec {
                    chip(codec, symbol: "waveform")
                }
                if store.isDemo, !compact, !Self.hideDemoBadge {
                    chip("Demo", symbol: "sparkles")
                }
            }
        }
    }

    #if DEBUG
    /// `-demoNoBadge`, for README screenshots.
    private static let hideDemoBadge = ProcessInfo.processInfo.arguments.contains("-demoNoBadge")
    #else
    private static let hideDemoBadge = false
    #endif

    private func budText(_ side: String, _ level: Int?) -> String {
        level.map { "\(side) \($0)%" } ?? "\(side) in case"
    }

    private func chip(_ text: String, symbol: String, warn: Bool = false, dimmed: Bool = false) -> some View {
        Label(text, systemImage: symbol)
            .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(warn ? AnyShapeStyle(Color.red) : AnyShapeStyle(.primary))
            .opacity(dimmed ? 0.55 : 1)
            .padding(.horizontal, compact ? 8 : 11)
            .padding(.vertical, compact ? 4 : 6)
            .glassEffect(.regular, in: Capsule())
    }
}
