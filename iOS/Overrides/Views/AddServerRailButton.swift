import SwiftUI

struct AddServerRailButton: View {
    let createServer: () -> Void
    let joinServer: () -> Void

    var body: some View {
        Menu {
            Button("Create a Server", systemImage: "plus.circle", action: createServer)
            Button("Join a Server", systemImage: "link", action: joinServer)
        } label: {
            Image(systemName: "plus")
                .font(.interfaceSystem(size: 22, weight: .medium))
                .frame(width: InterfaceScale.metric(44), height: InterfaceScale.metric(44))
                .foregroundStyle(.green)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: InterfaceScale.metric(13)))
                // A menu's glass takes its whole label, so the Tabs server strip frames it to the tile alone.
                .frame(width: PadNavigationLayout.isTabs ? InterfaceScale.metric(44) : ChatChromeMetrics.serverRailWidth, height: InterfaceScale.metric(46))
                .contentShape(Rectangle())
        }
        .buttonStyle(ServerRailButtonStyle())
        .accessibilityLabel("Add Server")
        .accessibilityIdentifier("add-server")
    }
}
