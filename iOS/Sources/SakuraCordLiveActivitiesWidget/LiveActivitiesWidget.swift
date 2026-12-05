import SakuraCordLiveActivityKit
import SwiftUI
import UIKit
import WidgetKit

@main
struct SakuraCordLiveActivitiesBundle: WidgetBundle {
    var body: some Widget {
        OngoingCallActivity()
        IncomingCallActivity()
        ScheduledEventActivity()
    }
}

extension Color {
    /// The widget process cannot read the app's theme, so the accent is fixed.
    static let sakura = Color(red: 0.93, green: 0.45, blue: 0.62)
}

extension View {
    func sakuraActivityStyle() -> some View {
        activityBackgroundTint(Color.black.opacity(0.25))
            .activitySystemActionForegroundColor(.sakura)
    }
}

/// A round image from the App Group asset store, or `fallback` when the app has not written one.
struct ActivityImage<Fallback: View>: View {
    var file: String?
    var size: CGFloat
    @ViewBuilder var fallback: Fallback

    var body: some View {
        Group {
            if let file, let image = UIImage(contentsOfFile: ActivityAssetStore.url(for: file).path()) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
    }
}

extension ActivityImage where Fallback == InitialsCircle {
    init(file: String?, name: String, size: CGFloat) {
        self.init(file: file, size: size) { InitialsCircle(name: name, size: size) }
    }
}

struct InitialsCircle: View {
    var name: String
    var size: CGFloat

    var body: some View {
        Text(name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased())
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color.sakura.gradient, in: .circle)
    }
}
