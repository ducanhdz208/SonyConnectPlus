import SwiftUI

/// The window's toolbar buttons for the connection: disconnecting, and turning the headphones off.
struct PowerToolbarButtons: View {
    @Environment(HeadphonesStore.self) private var store
    @Binding var confirmPowerOff: Bool

    var body: some View {
        Button(action: store.disconnect) {
            Label("Disconnect", systemImage: "antenna.radiowaves.left.and.right.slash")
        }
        .help("Disconnect")
        Button {
            confirmPowerOff = true
        } label: {
            Label("Turn Off", systemImage: "power")
        }
        .help("Turn off the headphones")
    }
}

/// The menu-bar panel's power button, in the top-right corner: turns the headphones off.
struct PanelPowerButton: View {
    @Environment(HeadphonesStore.self) private var store
    @State private var confirmPowerOff = false

    var body: some View {
        Button {
            confirmPowerOff = true
        } label: {
            Image(systemName: "power")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .help("Turn off the headphones")
        .powerOffConfirmation(isPresented: $confirmPowerOff, deviceName: store.deviceName, action: store.powerOff)
    }
}

extension View {
    /// Asks before turning the headphones off: they can only be turned back on with their own power button.
    func powerOffConfirmation(isPresented: Binding<Bool>, deviceName: String, action: @escaping () -> Void) -> some View {
        confirmationDialog("Turn off \(deviceName)?", isPresented: isPresented) {
            Button("Turn Off", role: .destructive, action: action)
        } message: {
            Text("To turn them back on, hold the power button on the headphones.")
        }
    }
}
