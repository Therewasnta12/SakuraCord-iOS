import ActivityKit
import AppIntents
import SakuraCordLiveActivityKit
import SwiftUI
import WidgetKit

struct OngoingCallActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: OngoingCallAttributes.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        if let guildName = context.attributes.guildName {
                            Text(guildName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Text(context.attributes.channelName).font(.headline).lineLimit(1)
                    }
                    Spacer()
                    CallTimer(startedAt: context.attributes.startedAt).font(.title3).foregroundStyle(.green)
                }
                AvatarStack(state: context.state, size: 32)
                // On its own row, so five buttons keep their full width instead of sharing it with the avatars.
                CallControls(state: context.state)
            }
            .padding()
            .sakuraActivityStyle()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    AvatarStack(state: context.state, size: 24)
                }
                // The corner regions are cut by the island's curve, so the timer sits beside the title instead.
                DynamicIslandExpandedRegion(.center) {
                    HStack(spacing: 8) {
                        Text(context.attributes.channelName).font(.headline).lineLimit(1)
                        CallTimer(startedAt: context.attributes.startedAt).font(.subheadline).foregroundStyle(.green)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    CallControls(state: context.state)
                }
            } compactLeading: {
                // Like the Phone app: the running time in green on the left, the sound on the right.
                CallTimer(startedAt: context.attributes.startedAt).font(.caption.weight(.semibold)).foregroundStyle(.green)
            } compactTrailing: {
                CallWaveform(state: context.state)
            } minimal: {
                CallWaveform(state: context.state)
            }
            .keylineTint(.green)
        }
    }
}

private struct CallTimer: View {
    var startedAt: Date

    var body: some View {
        Text(startedAt, style: .timer)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 60, alignment: .trailing)
    }
}

/// A green waveform that moves while someone is speaking, and a red slashed microphone while you are muted.
private struct CallWaveform: View {
    var state: OngoingCallAttributes.ContentState

    var body: some View {
        Image(systemName: state.isMuted ? "mic.slash.fill" : "waveform")
            .foregroundStyle(state.isMuted ? .red : .green)
            .symbolEffect(.variableColor.iterative.dimInactiveLayers, options: .repeating, isActive: !state.isMuted && !state.speakingIDs.isEmpty)
            .contentTransition(.symbolEffect(.replace))
            .accessibilityLabel(state.isMuted ? "Muted" : "In call")
    }
}

private struct ParticipantAvatar: View {
    var participant: CallParticipant
    var isSpeaking: Bool
    var size: CGFloat

    var body: some View {
        ActivityImage(file: participant.avatarFile, name: participant.id, size: size)
            .overlay { Circle().strokeBorder(.green, lineWidth: isSpeaking ? 2 : 0) }
    }
}

/// Up to five overlapping avatars; whoever is speaking gets a green ring.
private struct AvatarStack: View {
    var state: OngoingCallAttributes.ContentState
    var size: CGFloat

    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(state.participants) { participant in
                ParticipantAvatar(participant: participant, isSpeaking: state.speakingIDs.contains(participant.id), size: size)
            }
        }
    }
}

/// Mute, deafen, camera and speaker are filled when they are in effect; hanging up is always red.
private struct CallControls: View {
    var state: OngoingCallAttributes.ContentState

    var body: some View {
        HStack(spacing: 8) {
            control(ToggleMuteIntent(), state.isMuted ? "mic.slash.fill" : "mic.fill", highlighted: state.isMuted, label: "Mute")
            control(ToggleDeafenIntent(), "headphones", highlighted: state.isDeafened, label: "Deafen")
            control(ToggleCameraIntent(), state.isCameraOn ? "video.fill" : "video.slash.fill", highlighted: state.isCameraOn, label: "Camera")
            control(ToggleSpeakerIntent(), "speaker.wave.3.fill", highlighted: state.isSpeakerOn, label: "Speaker")
            Button(intent: LeaveCallIntent()) { glyph("phone.down.fill", tint: .red, filled: true) }
                .buttonStyle(.plain).accessibilityLabel("Hang up")
        }
    }

    private func control(_ intent: some LiveActivityIntent, _ symbol: String, highlighted: Bool, label: LocalizedStringKey) -> some View {
        Button(intent: intent) { glyph(symbol, tint: highlighted ? .white : .gray, filled: highlighted) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func glyph(_ symbol: String, tint: Color, filled: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(filled && tint != .red ? Color.black : tint)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(filled ? (tint == .red ? Color.red.opacity(0.3) : tint) : Color.white.opacity(0.14), in: .capsule)
    }
}
