import SakuraCordModels
import SwiftUI

extension AppModel {
    /// Opens the phone's profile card for a user, from anywhere that has one.
    func padShowProfile(_ user: User, sourceMessage: Message? = nil) {
        PadLayout.forModel(self).profileRequestID = showProfile(for: user, sourceMessage: sourceMessage)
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
        )) {
            if let presentation = layout.profileRequestID == nil || lastShown.presentation?.requestID == layout.profileRequestID ? lastShown.presentation : nil {
                ProfilePresentationContent(presentation: presentation, openProfile: { _ in }) {
                    if !presentation.isCurrentUser { actions(for: presentation.member.user) }
                }
                .environment(\.profileCosmeticPolicy, model.cosmeticPolicy)
                .environment(\.serverTagCardModel, model)
                // The sheet draws the profile frame around the card, as the expanded profile does.
                .anchorPreference(key: ProfileFrameAnchorKey.self, value: .bounds) { bounds in
                    presentation.profile.flatMap { profile in
                        model.cosmeticPolicy.disables(.frame, for: profile.id) ? nil : profile.frame.map { ProfileFrameAnchor(frame: $0, bounds: bounds) }
                    }
                }
            } else {
                ProgressView("Loading profile…").padding(24)
            }
        }
    }

    private func actions(for user: User) -> some View {
        let relationship = model.relationships.first { $0.id == user.id }?.type ?? .none
        return HStack(spacing: 10) {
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
        .controlSize(.large)
        .tint(PadAccent.vivid)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
    }
}
