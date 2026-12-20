import ActivityKit
import AppIntents
import SakuraCordLiveActivityKit
import SwiftUI
import WidgetKit

struct OngoingCallActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: OngoingCallAttributes.self) { context in
            // The Lock Screen cuts an activity off at about 160pt, so with the member list open the chips replace the avatar row and the server name.
            let listed = context.state.showsParticipants && !context.isStale
            VStack(alignment: .leading, spacing: listed ? 8 : 10) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let guildName = context.attributes.guildName, !listed {
                            Text(guildName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Text(context.attributes.channelName).font(.headline).lineLimit(1)
                    }
                    Spacer()
                    if context.isStale {
                        Text("Call ended").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        CallTimer(startedAt: context.attributes.startedAt).font(.subheadline.weight(.semibold)).foregroundStyle(.green).layoutPriority(1)
                    }
                }
                if listed { ParticipantList(state: context.state, limit: 4) } else { AvatarStack(state: context.state, size: 32) }
                // On its own row, so five buttons keep their full width instead of sharing it with the avatars.
                if !context.isStale { CallControls(state: context.state) }
            }
            .padding(.horizontal)
            .padding(.top, listed ? 12 : 16)
            // The buttons are the last row; without extra room they sit against the card's rounded bottom edge.
            .padding(.bottom, listed ? 14 : 22)
            .sakuraActivityStyle()
        } dynamicIsland: { context in
            DynamicIsland {
                // Each region stays short: the corner ones are clipped by the island's curve.
                DynamicIslandExpandedRegion(.leading) {
                    AvatarStack(state: context.state, size: 28, limit: 3)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.isStale {
                        Text("Ended").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        CallTimer(startedAt: context.attributes.startedAt).font(.title3.weight(.semibold)).foregroundStyle(.green)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 1) {
                        Text(context.attributes.channelName).font(.headline).lineLimit(1)
                        if let guildName = context.attributes.guildName {
                            Text(guildName).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !context.isStale {
                        // The island's height is capped, so the buttons are shorter here than on the Lock Screen.
                        VStack(spacing: 6) {
                            if context.state.showsParticipants { ParticipantList(state: context.state, limit: 4, singleRow: true) }
                            CallControls(state: context.state, height: 34)
                        }
                        .padding(.top, 2)
                        .padding(.bottom, 4)
                    }
                }
            } compactLeading: {
                // Whoever is talking, or the first person in the call; the ring lights while they speak.
                if context.isStale { Image(systemName: "phone.down.fill").foregroundStyle(.secondary) } else { LeadingParticipant(state: context.state) }
            } compactTrailing: {
                if !context.isStale { CallWaveform(state: context.state) }
            } minimal: {
                if context.isStale { Image(systemName: "phone.down.fill").foregroundStyle(.secondary) } else { CallWaveform(state: context.state) }
            }
            .keylineTint(.green)
        }
    }
}

/// The speaker the compact island shows on its left.
private struct LeadingParticipant: View {
    var state: OngoingCallAttributes.ContentState

    var body: some View {
        if let participant = state.participants.first(where: { state.speakingIDs.contains($0.id) }) ?? state.participants.first {
            ParticipantAvatar(participant: participant, isSpeaking: state.speakingIDs.contains(participant.id), size: 22)
        } else {
            Image(systemName: "phone.fill").foregroundStyle(.green)
        }
    }
}

private struct CallTimer: View {
    var startedAt: Date

    var body: some View {
        Text(startedAt, style: .timer)
            .contentTransition(.numericText(countsDown: false))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 64, alignment: .trailing)
    }
}

/// Bars that rise and fall with how loud your microphone is, and a red slashed microphone while you are muted.
/// A Live Activity cannot animate on its own, so each update redraws the bars for the new level.
private struct CallWaveform: View {
    var state: OngoingCallAttributes.ContentState
    private static let shape: [CGFloat] = [0.5, 0.8, 1, 0.7, 0.45]

    var body: some View {
        Group {
        if state.isMuted {
            Image(systemName: "mic.slash.fill").foregroundStyle(.red).accessibilityLabel("Muted")
                .transition(.scale.combined(with: .opacity))
        } else {
            HStack(spacing: 2) {
                ForEach(Self.shape.indices, id: \.self) { index in
                    Capsule()
                        .fill(.green)
                        .frame(width: 3, height: 4 + 14 * Self.shape[index] * CGFloat(state.inputLevel) / 4)
                }
            }
            .frame(height: 18)
            .animation(.easeOut(duration: 0.2), value: state.inputLevel)
            .accessibilityLabel("In call")
            .transition(.opacity)
        }
        }
        .animation(.snappy(duration: 0.25), value: state.isMuted)
    }
}

private struct ParticipantAvatar: View {
    var participant: CallParticipant
    var isSpeaking: Bool
    var size: CGFloat

    var body: some View {
        Group {
            if let data = participant.avatar, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill().frame(width: size, height: size).clipShape(.circle)
            } else {
                InitialsCircle(name: participant.name ?? "?", size: size)
            }
        }
        .overlay { Circle().strokeBorder(.green, lineWidth: 2).opacity(isSpeaking ? 1 : 0) }
            .animation(.easeOut(duration: 0.25), value: isSpeaking)
    }
}

/// Everyone in the call as chips, two to a row: picture, name, and a green ring while they speak.
private struct ParticipantList: View {
    var state: OngoingCallAttributes.ContentState
    /// Chips past this many are counted instead, to stay inside the system's height cap.
    var limit = Int.max
    /// The island has room for one row only, so its chips are smaller.
    var singleRow = false

    var body: some View {
        Group {
            if singleRow { HStack(spacing: 4) { chips } } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) { chips }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy(duration: 0.3), value: state.participants.map(\.id))
    }

    @ViewBuilder private var chips: some View {
        ForEach(state.participants.prefix(limit)) { participant in
            HStack(spacing: singleRow ? 3 : 6) {
                ParticipantAvatar(participant: participant, isSpeaking: state.speakingIDs.contains(participant.id), size: singleRow ? 18 : 22)
                Text(participant.name ?? "Unknown").font(singleRow ? .caption2.weight(.medium) : .caption.weight(.medium)).lineLimit(1)
                if !singleRow { Spacer(minLength: 0) }
            }
            .padding(.vertical, singleRow ? 3 : 4)
            .padding(.horizontal, singleRow ? 4 : 6)
            .background(Color.white.opacity(0.12), in: .capsule)
            .transition(.scale(scale: 0.85).combined(with: .opacity))
        }
        if state.participants.count > limit {
            Text("+\(state.participants.count - limit)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
    }
}

/// Up to five overlapping avatars; whoever is speaking gets a green ring.
private struct AvatarStack: View {
    var state: OngoingCallAttributes.ContentState
    var size: CGFloat
    var limit = 5

    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(state.participants.prefix(limit)) { participant in
                ParticipantAvatar(participant: participant, isSpeaking: state.speakingIDs.contains(participant.id), size: size)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.3), value: state.participants.map(\.id))
    }
}

/// Mute, deafen, camera and speaker are filled when they are in effect; hanging up is always red.
private struct CallControls: View {
    var state: OngoingCallAttributes.ContentState
    var height: CGFloat = 44

    var body: some View {
        HStack(spacing: 8) {
            control(ToggleMuteIntent(), state.isMuted ? "mic.slash.fill" : "mic.fill", highlighted: state.isMuted, label: "Mute")
            control(ToggleDeafenIntent(), "headphones", highlighted: state.isDeafened, label: "Deafen")
            control(ToggleCameraIntent(), state.isCameraOn ? "video.fill" : "video.slash.fill", highlighted: state.isCameraOn, label: "Camera")
            control(ToggleSpeakerIntent(), "speaker.wave.3.fill", highlighted: state.isSpeakerOn, label: "Speaker")
            control(ToggleParticipantsIntent(), "person.2.fill", highlighted: state.showsParticipants, label: "Participants", count: state.participants.count)
            Button(intent: LeaveCallIntent()) { glyph("phone.down.fill", tint: .red, filled: true) }
                .buttonStyle(.plain).accessibilityLabel("Hang up")
        }
    }

    private func control(_ intent: some LiveActivityIntent, _ symbol: String, highlighted: Bool, label: LocalizedStringKey, count: Int? = nil) -> some View {
        Button(intent: intent) { glyph(symbol, tint: highlighted ? .white : .gray, filled: highlighted, count: count) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func glyph(_ symbol: String, tint: Color, filled: Bool, count: Int? = nil) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).contentTransition(.symbolEffect(.replace))
            if let count { Text("\(count)").contentTransition(.numericText()).font(.system(size: 15, weight: .semibold)).monospacedDigit().minimumScaleFactor(0.7).lineLimit(1) }
        }
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(filled && tint != .red ? Color.black : tint)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(filled ? (tint == .red ? Color.red.opacity(0.3) : tint) : Color.white.opacity(0.14), in: .capsule)
            .animation(.easeOut(duration: 0.2), value: filled)
            .animation(.easeOut(duration: 0.2), value: symbol)
            .animation(.easeOut(duration: 0.2), value: count)
    }
}
