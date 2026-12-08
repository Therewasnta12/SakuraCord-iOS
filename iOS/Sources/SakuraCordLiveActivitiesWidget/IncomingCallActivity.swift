import ActivityKit
import SakuraCordLiveActivityKit
import SwiftUI
import WidgetKit

struct IncomingCallActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: IncomingCallAttributes.self) { context in
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    CallerAvatar(attributes: context.attributes, size: 44)
                    CallerText(attributes: context.attributes)
                    Spacer()
                }
                AnswerButtons(attributes: context.attributes)
            }
            .padding()
            .sakuraActivityStyle()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    CallerAvatar(attributes: context.attributes, size: 36)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RingGlyph(isVideo: context.attributes.isVideo).font(.title3)
                }
                DynamicIslandExpandedRegion(.center) {
                    CallerText(attributes: context.attributes)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    AnswerButtons(attributes: context.attributes).padding(.top, 4)
                }
            } compactLeading: {
                CallerAvatar(attributes: context.attributes, size: 22)
            } compactTrailing: {
                RingGlyph(isVideo: context.attributes.isVideo)
            } minimal: {
                RingGlyph(isVideo: context.attributes.isVideo, pulses: false)
            }
            .keylineTint(.green)
        }
    }
}

private struct CallerAvatar: View {
    var attributes: IncomingCallAttributes
    var size: CGFloat

    var body: some View {
        ActivityImage(file: attributes.callerAvatarFile, name: attributes.callerName, size: size)
    }
}

private struct CallerText: View {
    var attributes: IncomingCallAttributes

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(attributes.callerName) is calling…").font(.headline).lineLimit(2)
            Text(attributes.isVideo ? "Video call" : "Voice call").font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct RingGlyph: View {
    var isVideo: Bool
    var pulses = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: isVideo ? "video.fill" : "phone.fill")
            .foregroundStyle(.green)
            .symbolEffect(.pulse, isActive: pulses && !reduceMotion)
    }
}

private struct AnswerButtons: View {
    var attributes: IncomingCallAttributes

    var body: some View {
        HStack(spacing: 10) {
            Button(intent: DeclineCallIntent(callID: attributes.callID)) {
                Label("Decline", systemImage: "phone.down.fill").frame(maxWidth: .infinity)
            }
            .tint(.red)
            Button(intent: AcceptCallIntent(callID: attributes.callID)) {
                Label("Accept", systemImage: attributes.isVideo ? "video.fill" : "phone.fill").frame(maxWidth: .infinity)
            }
            .tint(.green)
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
    }
}
