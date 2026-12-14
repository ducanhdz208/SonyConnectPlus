import SwiftUI
import SonyKit

/// Before a connection: a glass orb, the connect button, and the paired devices when none was picked for you.
struct DisconnectedView: View {
    @Environment(HeadphonesStore.self) private var store
    @State private var breathing = false

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Spacer(minLength: 20)
                orb
                VStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                    Text("Connect your headphones in Bluetooth settings, keep audio playing, then connect here.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 280)
                }

                if store.isConnecting {
                    ProgressView().controlSize(.small)
                } else {
                    GlassEffectContainer(spacing: 12) {
                        VStack(spacing: 10) {
                            Button {
                                store.connect()
                            } label: {
                                Label("Connect", systemImage: "headphones")
                                    .font(.system(size: 14, weight: .semibold))
                                    .frame(width: 200)
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.glassProminent)
                            .tint(NoiseMode.noiseCancelling.accent)
                            .controlSize(.large)
                            .keyboardShortcut(.defaultAction)

                            Button("Try the Demo") { store.connectDemo() }
                                .buttonStyle(.glass)
                                .help("Explore the app with a simulated WH-1000XM5")
                        }
                    }
                }

                if !store.choices.isEmpty {
                    chooser
                }
                ErrorBanner()
                    .frame(maxWidth: 360)
                Spacer(minLength: 20)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical) { height, _ in height }
        }
        .scrollIndicators(.never)
        .onAppear { breathing = true }
    }

    private var title: String {
        if case .connecting(let name) = store.phase { return "Connecting to \(name)…" }
        return "No headphones connected"
    }

    private var orb: some View {
        Image(systemName: "headphones")
            .font(.system(size: 64, weight: .light))
            .foregroundStyle(.primary.opacity(0.85))
            .frame(width: 170, height: 170)
            .glassEffect(.regular.interactive(), in: Circle())
            .scaleEffect(breathing ? 1.0 : 0.94)
            .animation(store.isConnecting ? .easeInOut(duration: 0.9).repeatForever() : .easeInOut(duration: 3).repeatForever(),
                       value: breathing)
    }

    private var chooser: some View {
        GlassCard(spacing: 4, padding: 10) {
            ForEach(store.choices) { headset in
                Button {
                    store.connect(to: headset)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: headset.looksLikeSony ? "headphones" : "dot.radiowaves.left.and.right")
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(headset.name).font(.system(size: 13, weight: .medium))
                            Text(headset.isConnected ? "Connected" : "Paired")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: 360)
    }
}
