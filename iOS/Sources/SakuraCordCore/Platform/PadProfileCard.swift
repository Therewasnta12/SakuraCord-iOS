import SakuraCordModels
import SwiftUI

extension AppModel {
    /// Opens the phone's profile card for a user, from anywhere that has one.
    func padShowProfile(_ user: User, sourceMessage: Message? = nil) {
        PadLayout.forModel(self).profileRequestID = showProfile(for: user, sourceMessage: sourceMessage)
    }

    /// The frame a profile sheet draws around the card, unless the reader turned frames off.
    func padProfileFrame(_ presentation: ProfilePresentationState?) -> ProfileFrame? {
        presentation?.profile.flatMap { cosmeticPolicy.disables(.frame, for: $0.id) ? nil : $0.frame }
    }
}

/// The phone's one profile card, mounted once at the workspace's root so every caller shares it.
struct PadProfileCard: ViewModifier {
    let model: AppModel
    /// The card keeps showing what it last had while it slides away, rather than collapsing to a spinner first.
    @State private var lastShown = LastShown()

    private final class LastShown { var presentation: ProfilePresentationState? }

    private func remember(_ layout: PadLayout) {
        if let live = model.liveProfilePresentation(for: .contextual), live.requestID == layout.profileRequestID {
            lastShown.presentation = live
        }
    }

    func body(content: Content) -> some View {
        let layout = PadLayout.forModel(model)
        let _ = remember(layout)
        content.padProfileSheet(isPresented: Binding(
            get: { layout.profileRequestID != nil },
            set: { if !$0, let id = layout.profileRequestID { model.dismissContextualProfile(requestID: id); layout.profileRequestID = nil } }
        ), frame: model.padProfileFrame(lastShown.presentation)) {
            if let presentation = layout.profileRequestID == nil || lastShown.presentation?.requestID == layout.profileRequestID ? lastShown.presentation : nil {
                ProfilePresentationContent(presentation: presentation, openProfile: { _ in }) {
                    if !presentation.isCurrentUser {
                        actions(for: presentation.member.user)
                    } else if PadNavigationLayout.isTabs {
                        // Tabs has no account bar under the channel list, so these live on your own card.
                        PadOwnAccountActions(model: model)
                    }
                }
                .environment(\.profileCosmeticPolicy, model.cosmeticPolicy)
                .environment(\.serverTagCardModel, model)
            } else {
                ProgressView("Loading profile…").padding(24)
            }
        }
    }

    private func actions(for user: User) -> some View {
        let relationship = model.relationships.first { $0.id == user.id }?.type ?? .none
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button("Message", systemImage: "bubble.left.fill") {
                    PadLayout.forModel(model).profileRequestID = nil
                    model.openDirectMessage(with: user)
                }
                .buttonStyle(.glassProminent)
                if relationship == .none || relationship == .implicit, !user.username.isEmpty, !user.isBot {
                    Button("Add Friend", systemImage: "person.badge.plus") { model.sendFriendRequest(to: user, location: .profile) }
                        .buttonStyle(.glass)
                } else if relationship == .outgoingRequest {
                    Label("Request Sent", systemImage: "clock").foregroundStyle(.secondary)
                }
            }
            // The root's alert cannot present over this full screen card, so a refused request is explained here.
            if let failure = model.friends.requestFailure {
                Text(failure).font(.footnote).foregroundStyle(.red)
            }
        }
        .controlSize(.large)
        .tint(PadAccent.vivid)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .onDisappear { model.friends.requestFailure = nil }
    }
}

private struct PadOwnAccountActions: View {
    let model: AppModel
    @State private var opensSettings = false

    private static let statuses: [(status: PresenceStatus, name: String)] = [
        (.online, "Online"), (.idle, "Idle"), (.dnd, "Do Not Disturb"), (.invisible, "Invisible"),
    ]

    var body: some View {
        HStack(spacing: 10) {
            Menu(Self.statuses.first { $0.status == model.currentStatus }?.name ?? "Status", systemImage: "circle.fill") {
                ForEach(Self.statuses, id: \.status) { choice in
                    Button(choice.name) { Task { await model.updateStatus(choice.status) } }
                }
            }
            if model.savedAccounts.count > 1 {
                Menu("Accounts", systemImage: "person.2") {
                    ForEach(model.savedAccounts) { account in
                        Button(account.displayName ?? account.username ?? account.accountID) {
                            PadLayout.forModel(model).profileRequestID = nil
                            Task { _ = await model.switchAccount(to: account.accountID) }
                        }
                        .disabled(account.accountID == model.activeAccountID)
                    }
                }
            }
            Button("Settings", systemImage: "gearshape") {
                opensSettings = true
                PadLayout.forModel(model).profileRequestID = nil
            }
        }
        .buttonStyle(.glass)
        .controlSize(.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        // Settings cannot present while the card still covers the screen.
        .onDisappear {
            // NSOpenSettingsAction's notification; its AppKit stand-in is out of this module's reach.
            if opensSettings { NotificationCenter.default.post(name: Notification.Name("SakuraCordOpenSettings"), object: nil) }
        }
    }
}
