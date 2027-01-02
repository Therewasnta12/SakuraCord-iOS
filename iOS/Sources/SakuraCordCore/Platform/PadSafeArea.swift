import SakuraCordModels
import SwiftUI
import UIKit

/// The conversation columns reach the screen's bottom edge, so their footer clears the home indicator itself.
enum PadSafeArea {
    static var bottom: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.safeAreaInsets.bottom ?? 0
    }

    static var top: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.safeAreaInsets.top ?? 0
    }
}

/// The floating sidebar title's height, which grows by a row when a server's buttons don't fit beside its name.
@MainActor @Observable
final class PadSidebarTitleMetrics {
    static let shared = PadSidebarTitleMetrics()
    var height: CGFloat = 44
}

extension EnvironmentValues {
    /// Whether a conversation footer adds the home indicator's height below itself.
    @Entry var padFooterClearsHomeIndicator = true
}

/// Open at the top: a clip edge below the status bar cut the top blur into a box behind the title.
private struct PadSidebarShape: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var tall = rect
        tall.origin.y -= 200
        tall.size.height += 200
        return UnevenRoundedRectangle(bottomLeadingRadius: 28, style: .continuous).path(in: tall)
    }
}

/// Sets a server's buttons beside its name when both fit whole, and centred beneath it otherwise.
private nonisolated struct PadSidebarTitleLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let fitted = sizes(in: proposal.width, subviews: subviews)
        let gaps = spacing * CGFloat(fitted.count - 1)
        let widths = fitted.map(\.width), heights = fitted.map(\.height)
        return fitsBeside(in: proposal.width, subviews: subviews)
            ? CGSize(width: widths.reduce(gaps, +), height: heights.max() ?? 0)
            : CGSize(width: widths.max() ?? 0, height: heights.reduce(gaps, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let beside = fitsBeside(in: proposal.width, subviews: subviews)
        var origin = bounds.origin
        for (subview, size) in zip(subviews, sizes(in: proposal.width, subviews: subviews)) {
            let x = beside ? origin.x : bounds.midX - size.width / 2
            subview.place(at: CGPoint(x: x, y: origin.y), proposal: ProposedViewSize(size))
            if beside { origin.x += size.width + spacing } else { origin.y += size.height + spacing }
        }
    }

    private func fitsBeside(in width: CGFloat?, subviews: Subviews) -> Bool {
        let gaps = spacing * CGFloat(subviews.count - 1)
        return subviews.map { $0.sizeThatFits(.unspecified).width }.reduce(gaps, +) <= width ?? .infinity
    }

    private func sizes(in width: CGFloat?, subviews: Subviews) -> [CGSize] {
        let proposal = fitsBeside(in: width, subviews: subviews) ? .unspecified : ProposedViewSize(width: width, height: nil)
        return subviews.map { $0.sizeThatFits(proposal) }
    }
}

extension View {
    /// The sidebar list style's concentric selection shape is cut off by the phone's full-width sidebar,
    /// and the list's own top margin repeats the space the navigation bar already leaves.
    /// A server's banner starts at the screen's top edge, so the list's own top margin would only push it down.
    func padSidebarListStyle(hasBanner: Bool = false) -> some View {
        // A plain list pins its headers, and a pinned glass pill is cut in half at the cell edge
        // while the next header pushes it out; grouped headers scroll with their rows.
        // The list runs under the navigation bar so rows blur beneath its glass title instead of ending at the bar's edge.
        listStyle(.grouped)
            .listRowSeparator(.hidden)
            .listSectionSeparator(.hidden)
            .environment(\.defaultMinListRowHeight, 36)
            // Tabs stands the server's header above the list, so nothing floats over its top.
            .contentMargins(.top, PadNavigationLayout.isTabs ? 0 : hasBanner ? 0 : PadSafeArea.top + PadSidebarTitleMetrics.shared.height + 16, for: .scrollContent)
    }

    /// The macOS sidebar card's mask would cut the channel list off at the navigation bar, where
    /// a phone lets it scroll beneath the bar's soft edge and glass title. A rounded leading corner
    /// sets the list apart from the server rail instead of a hairline.
    func padSidebarContentClip<S: Shape>(_ shape: S) -> some View {
        clipShape(PadSidebarShape())
    }

    /// On a phone the channel list reaches under the navigation bar, whose glass title floats over it.
    func padSidebarUnderBar() -> some View { ignoresSafeArea(.container, edges: .top) }

    /// A phone list has no sidebar selection fill, so the open row is marked with a tinted glass capsule.
    @ViewBuilder func padSelectedRow(_ isSelected: Bool) -> some View {
        if isSelected {
            padding(.horizontal, 12)
                .padding(.vertical, 11)
                .glassEffect(.regular, in: Capsule())
                .padding(.horizontal, -12)
                .padding(.vertical, -5)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        } else {
            listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        }
    }

    /// On a phone the server name is a free-floating glass layer over the list, with no navigation bar behind it.
    /// A server's `actions` sit beside its name when it fits whole, and in a row of their own beneath it otherwise.
    func padSidebarTitle(
        _ title: String, isServer: Bool, @ViewBuilder leading: () -> some View, @ViewBuilder trailing: () -> some View,
        @ViewBuilder actions: () -> some View
    ) -> some View {
        let name = Text(title)
            .font(.title3.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 20)
            .frame(minHeight: 44)
            .glassEffect(.regular.interactive(), in: Capsule())
            // Text alone takes no touches, so a drag on the title scrolled the list beneath it.
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0))
        let leading = leading().transition(.scale(scale: 0.6).combined(with: .opacity))
        let trailing = trailing().transition(.scale(scale: 0.6).combined(with: .opacity))
        let actions = actions().transition(.scale(scale: 0.6).combined(with: .opacity))
        return toolbarVisibility(.hidden, for: .navigationBar)
            .overlay(alignment: .top) {
                if !PadNavigationLayout.isTabs {
                // A container lets the buttons' glass grow out of and melt back into the title's as they come and go.
                GlassEffectContainer(spacing: 8) {
                    // One row for both, so the search keeps its identity: it closes when it leaves the screen.
                    HStack(alignment: .top, spacing: 8) {
                        if !PadDirectMessageSearchState.shared.isActive {
                            if !isServer { leading }
                            // The one name for every width and page: a second copy would blink out and in instead of morphing.
                            PadSidebarTitleLayout(spacing: 8) {
                                name
                                if isServer { actions }
                            }
                        }
                        trailing
                    }
                    .padding(.horizontal, isServer ? 8 : 0)
                }
                .animation(.spring(duration: 0.35, bounce: 0.2), value: title)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { PadSidebarTitleMetrics.shared.height = $0 }
                // Centred over the channel list, not the server rail beside it.
                .padding(.leading, ChatChromeMetrics.serverRailWidth)
                .padding(.top, 4)
                }
            }
    }

    /// A list running under the floating title and the bottom controls blurs out at both edges instead of ending in a hard line,
    /// as the chat timeline does under its toolbar.
    func padListEdgeBlur(bottom: CGFloat) -> some View {
        overlay {
            VStack(spacing: 0) {
                PadEdgeBlur(edge: .top, hold: 0.5)
                    .frame(height: PadSafeArea.top + PadSidebarTitleMetrics.shared.height + 20)
                Spacer(minLength: 0)
                PadEdgeBlur(edge: .bottom, hold: 0.5)
                    // `bottom` is measured from the screen's edge, and reaching any higher blurs the last row at the end of the list.
                    .frame(height: bottom)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }

    /// A phone opens a profile as a full sheet rather than an anchored preview card.
    @ViewBuilder func padProfileSheet<Content: View>(isPresented: Binding<Bool>, frame: ProfileFrame? = nil, @ViewBuilder content: @escaping () -> Content) -> some View {
        fullScreenCover(isPresented: isPresented) { PadBottomCard(isPresented: isPresented, frame: frame, content: content) }
    }

    @ViewBuilder func padProfileSheet<Item: Identifiable, Content: View>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        fullScreenCover(item: item) { value in
            PadBottomCard(isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }), frame: nil) { content(value) }
        }
    }

    /// A phone's Settings rows sit on translucent cards, so the theme shows through them.
    @ViewBuilder func padSettingsRow() -> some View {
        listRowBackground(Rectangle().fill(.ultraThinMaterial))
    }

    /// Puts the user's theme behind a navigation page. Each page of a stack needs it, as an unset one shows the plain system background.
    func padThemedPage() -> some View {
        scrollContentBackground(.hidden)
            .containerBackground(for: .navigation) { SakuraCordThemeBackground() }
    }

    /// On a phone a section header is a glass pill rather than a full-width band.
    @ViewBuilder func padSectionHeaderPill() -> some View {
        padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(.primary)
            .glassEffect(.regular, in: Capsule())
            .padding(.horizontal, 16)
            .listRowBackground(Color.clear)
    }

    /// On a phone the page list is the root of the Settings sheet, so it takes the
    /// a large title over the transparent page list, and a close button.
    func padSettingsSidebarChrome() -> some View { modifier(PadSettingsSidebarChrome()) }
}

/// A glass card rising from the screen's bottom edge, as wide as the screen and as tall as its content.
private struct PadBottomCard<Content: View>: View {
    @Binding var isPresented: Bool
    /// Handed in rather than read from the content's preferences: the own-profile sheet never published one,
    /// and a frame anchored to scrolling content overruns the card.
    let frame: ProfileFrame?
    @ViewBuilder let content: () -> Content
    @State private var contentHeight: CGFloat = 0
    @State private var dragOffset: CGFloat = 0
    @State private var isScrolledToTop = true
    @State private var dragBeganAtTop: Bool?

    var body: some View {
        // Edge to edge, so the card's corners are the display's own.
        let shape = ConcentricRectangle()
        let frameMask = UnevenRoundedRectangle(bottomLeadingRadius: 55, bottomTrailingRadius: 55, style: .continuous).padding(.top, -2000)
        ZStack(alignment: .bottom) {
            // Clear, but still catching taps, so a tap beside the card closes it.
            Color.clear.contentShape(.rect).ignoresSafeArea().onTapGesture { isPresented = false }
            ScrollView {
                content()
                    // Window modals nested in the card (a game's page) size themselves to the card, as they do to a window.
                    .environment(\.windowModalAvailableSize, CGSize(width: UIScreen.appBounds.width - 16, height: UIScreen.appBounds.height * 0.8))
                    .frame(maxWidth: .infinity)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
                .scrollBounceBehavior(.basedOnSize)
                // Once the pull carries the card, the content would also rubber-band under the same finger and drift from the card's back.
                .scrollDisabled(dragOffset > 0)
                // A profile's ideal height runs taller than what it draws, so the card takes the height
                // its content was actually laid out at rather than the scroll view's ideal.
                .frame(height: min(contentHeight, UIScreen.appBounds.height * 0.8))
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y <= -$0.contentInsets.top + 0.5 } action: { isScrolledToTop = $1 }
                // The drag gesture reports only after ~10pt of travel, by which time the scroll view may have
                // reached the top; the touch-down phase is the last moment the offset still says where it began.
                .onScrollPhaseChange { _, phase in if phase == .tracking { dragBeganAtTop = isScrolledToTop } }
                .clipShape(shape)
                .glassEffect(.regular, in: shape)
                // The art's square-cornered border would show outside the display-sized corners; its crystals
                // rise above the card, so the mask keeps the corners and leaves the top open. A concentric shape
                // has no container to resolve against inside a mask, so the corners take a fixed radius.
                .background { if let frame { ProfileFrameOverlay(frame: frame, order: "back").mask(frameMask) } }
                .overlay { if let frame { ProfileFrameOverlay(frame: frame, order: "front").mask(frameMask) } }
                // Animated after the frame is attached, so the border resizes with the card instead of jumping ahead of it.
                .animation(.snappy(duration: 0.2), value: contentHeight)
                // Moves as one, or the glass and frame art can each animate their own position and the frame trails the edge.
                .geometryGroup()
                // Moved by layout, not a render transform: the glass layer trails a transform during a fast drag.
                .padding(.bottom, -dragOffset)
                // A pull down that began at the top carries the card away; one that began lower only scrolls,
                // even if it reaches the top mid-drag.
                // Measured on screen: the card's own space moves with the offset, so the card only trailed the finger.
                .simultaneousGesture(DragGesture(coordinateSpace: .global).onChanged { drag in
                    let beganAtTop = dragBeganAtTop ?? isScrolledToTop
                    dragBeganAtTop = beganAtTop
                    if beganAtTop { dragOffset = max(0, drag.translation.height) }
                }.onEnded { drag in
                    dragBeganAtTop = nil
                    // A pull past half the card, or a flick that would carry it there, dismisses it.
                    if dragOffset > 0, drag.predictedEndTranslation.height > min(contentHeight, UIScreen.appBounds.height * 0.8) / 2 {
                        withAnimation(.smooth(duration: 0.25)) { dragOffset = UIScreen.appBounds.height } completion: { isPresented = false }
                    } else {
                        withAnimation(.snappy) { dragOffset = 0 }
                    }
                })
        }
        .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
        .presentationBackground(.clear)
    }
}

enum PadAccent {
    /// The chosen accent, or the theme's own hue kept bright rather than darkened for text contrast.
    @MainActor static var vivid: Color {
        if let accent = PadAccentStore.shared.choice.uiColor { return Color(accent) }
        let source = SakuraCordThemeStore.shared.committedTheme.activeColors.first ?? SakuraCordGradientTheme.defaultTheme.colors[0]
        let rgb = SakuraCordThemeRGB(hue: source.hue, saturation: max(source.saturation, 0.55), brightness: 0.86)
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}

private struct PadSettingsSidebarChrome: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } }
            }
    }
}

/// The keyboard's safe area already clears the home indicator, so a conversation above it closes the gap that leaves,
/// and trims the composer's own window inset, which looks too loose against the keyboard.
/// The messages and the composer move together, so the footer's height, and the timeline's inset with it, never changes.
struct PadKeyboardGap: ViewModifier {
    func body(content: Content) -> some View {
        // Read in the layout pass that makes room for the keyboard, so both land in its one animated resize.
        GeometryReader { geometry in
            let isKeyboardUp = geometry.safeAreaInsets.bottom > PadSafeArea.bottom * 1.5
            let overlap = isKeyboardUp ? PadSafeArea.bottom + ChatChromeMetrics.composerWindowInset * 0.6 - 15 : 0
            content.frame(width: geometry.size.width, height: geometry.size.height + overlap)
        }
    }
}

/// The soundboard's popover has no room on a phone, so there it opens as a sheet instead.
func padPopoverBinding(_ binding: Binding<Bool>) -> Binding<Bool> {
    .constant(false)
}

func padSheetBinding(_ binding: Binding<Bool>) -> Binding<Bool> {
    binding
}

/// Window modals are centred in a frame-placed host that never sees the keyboard's safe area,
/// so on a phone the whole surface, glass included, is centred in the space above the keyboard and
/// `windowModalSize` shrinks to fit it. The host already keeps clear of the other safe areas,
/// including the home indicator's strip that the keyboard's frame covers.
struct PadModalKeyboardAvoidance: ViewModifier {
    @State private var keyboardHeight: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(.bottom, max(0, keyboardHeight - PadSafeArea.bottom))
            .scrollDismissesKeyboard(.interactively)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
                // The keyboard's own curve, so the content rides its top edge instead of lagging behind it.
                withAnimation(.interpolatingSpring(mass: 3, stiffness: 1000, damping: 500)) {
                    keyboardHeight = max(0, UIScreen.appBounds.height - frame.minY)
                }
            }
    }
}

extension SettingsPageID {
    /// The tile colour behind a page's icon in the phone's Settings list, after the system Settings app's palette.
    var padSettingsTint: Color {
        switch self {
        case .profiles, .myAccount: .gray
        case .general, .keyboardShortcuts, .importExport: .gray
        case .interface, .appearance: .blue
        case .notifications: .red
        case .voiceVideo: .green
        case .accessibility: .blue
        case .features, .experiments, .experimental: .purple
        case .privacySafety: .indigo
        case .contentSocial: .cyan
        case .storageDownloads: .gray
        case .diagnostics: .orange
        case .softwareUpdates: .gray
        case .extensions: .teal
        case .liveActivities: .pink
        case .appIntents: .indigo
        case .about: .pink
        }
    }
}

extension UIScreen {
    /// The app's screen, found through its scene since `UIScreen.main` is deprecated. Nonisolated because
    /// static layout metrics read it.
    nonisolated static var appBounds: CGRect {
        let read: @MainActor @Sendable () -> CGRect = {
            UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first?.screen.bounds ?? .zero
        }
        return Thread.isMainThread ? MainActor.assumeIsolated(read) : DispatchQueue.main.sync(execute: read)
    }
}

/// Keeps a top-anchored modal panel clear of the keyboard. It measures the keyboard itself, since a modal's
/// window-level host can't be relied on to make room.
struct PadAboveKeyboard: ViewModifier {
    @State private var overlap: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(.bottom, overlap + 8)
            .frame(maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea(.keyboard)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
                withAnimation(.easeOut(duration: 0.25)) { overlap = max(0, UIScreen.appBounds.height - frame.minY) }
            }
    }
}
