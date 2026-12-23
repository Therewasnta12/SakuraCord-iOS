@testable import SakuraCordCore
import SakuraCordModels
import SwiftUI

/// A phone's bar has no room beside its buttons for the Friends categories or the Message Requests
/// tabs that macOS centres in the toolbar, so they sit in a full-width row beneath it.
struct PadFriendsSectionBar: View {
    let model: AppModel

    var body: some View {
        Group {
            if model.isMessageRequestsPresented {
                let spamCount = model.messageRequestChannels.count { $0.messageRequest == .spam }
                Picker("Message Requests", selection: Binding(
                    get: { model.friends.messageRequestsTab ?? .pending },
                    set: { tab in withAnimation(.snappy) { model.friends.messageRequestsTab = tab } }
                )) {
                    Text("Requests").tag(MessageRequestStatus.pending)
                    Text(spamCount > 0 ? "Spam (\(spamCount))" : "Spam").tag(MessageRequestStatus.spam)
                }
            } else {
                Picker("Friends", selection: Binding(
                    get: { model.friendsSection },
                    set: { section in withAnimation(.snappy) { model.selectFriendsSection(section) } }
                )) {
                    ForEach(model.visibleFriendsSections, id: \.self) { Text(title($0)).tag($0) }
                }
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        // Rows scroll beneath the bar, so they blur out toward it instead of being cut by its edge.
        // No deeper than the gap above the first heading, which would otherwise sit blurred at rest.
        .overlay(alignment: .bottom) { PadEdgeBlur(edge: .top).frame(height: 12).offset(y: 12) }
    }

    private func title(_ section: FriendsSection) -> String {
        switch section {
        case .online: "Online"
        case .all: "All"
        case .pending: model.incomingFriendRequestCount > 0 ? "Pending (\(model.incomingFriendRequestCount))" : "Pending"
        case .addFriend: "Add Friend"
        }
    }
}
