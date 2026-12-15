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

extension EnvironmentValues {
    /// Whether a conversation footer adds the home indicator's height below itself.
    @Entry var padFooterClearsHomeIndicator = true
}

extension View {
    /// The sidebar list style's concentric selection shape is cut off by the phone's full-width sidebar,
    /// and the list's own top margin repeats the space the navigation bar already leaves.
    @ViewBuilder func padSidebarListStyle() -> some View {
        if UIDevice.current.userInterfaceIdiom == .phone {
            // A plain list pins its headers, and a pinned glass pill is cut in half at the cell edge
            // while the next header pushes it out; grouped headers scroll with their rows.
            // The list runs under the navigation bar so rows blur beneath its glass title instead of ending at the bar's edge.
            listStyle(.grouped)
                .listRowSeparator(.hidden)
                .listSectionSeparator(.hidden)
                .environment(\.defaultMinListRowHeight, 36)
                .contentMargins(.top, PadSafeArea.top + 60, for: .scrollContent)
        } else {
            listStyle(.sidebar)
        }
    }

    /// The macOS sidebar card's mask would cut the channel list off at the navigation bar, where
    /// a phone lets it scroll beneath the bar's soft edge and glass title.
    @ViewBuilder func padSidebarContentClip<S: Shape>(_ shape: S) -> some View {
        if UIDevice.current.userInterfaceIdiom == .phone {
            self
        } else {
            clipShape(shape)
        }
    }

    /// On a phone the channel list reaches under the navigation bar, whose glass title floats over it.
    @ViewBuilder func padSidebarUnderBar() -> some View {
        if UIDevice.current.userInterfaceIdiom == .phone { ignoresSafeArea(.container, edges: .top) } else { self }
    }

    /// A phone list has no sidebar selection fill, so the open row is marked with a tinted glass capsule.
    @ViewBuilder func padSelectedRow(_ isSelected: Bool) -> some View {
        if UIDevice.current.userInterfaceIdiom == .phone, isSelected {
            padding(.horizontal, 12)
                .padding(.vertical, 11)
                .glassEffect(.regular, in: Capsule())
                .padding(.horizontal, -12)
                .padding(.vertical, -5)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        } else if UIDevice.current.userInterfaceIdiom == .phone {
            listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        } else {
            self
        }
    }

    /// On a phone the server name is a free-floating glass layer over the list, with no navigation bar behind it.
    @ViewBuilder func padSidebarTitle(_ title: String, @ViewBuilder leading: () -> some View = { EmptyView() }, @ViewBuilder trailing: () -> some View = { EmptyView() }) -> some View {
        if UIDevice.current.userInterfaceIdiom == .phone {
            toolbarVisibility(.hidden, for: .navigationBar)
                .overlay(alignment: .top) {
                    HStack(spacing: 8) {
                        leading()
                        Text(title)
                            .font(.title3.weight(.semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 20)
                            .frame(height: 44)
                            .glassEffect(.regular.interactive(), in: Capsule())
                            // Text alone takes no touches, so a drag on the title scrolled the list beneath it.
                            .contentShape(Capsule())
                            .gesture(DragGesture(minimumDistance: 0))
                        trailing()
                    }
                    // Centred over the channel list, not the server rail beside it.
                    .padding(.leading, ChatChromeMetrics.serverRailWidth)
                    .padding(.top, 4)
                }
        } else {
            self
        }
    }

    /// A phone opens a profile as a full sheet rather than an anchored preview card.
    @ViewBuilder func padProfileSheet<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .phone {
            fullScreenCover(isPresented: isPresented) { PadBottomCard(isPresented: isPresented, content: content) }
        } else {
            stableMemberProfilePopover(isPresented: isPresented, content: content)
        }
    }

    @ViewBuilder func padProfileSheet<Item: Identifiable, Content: View>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .phone {
            fullScreenCover(item: item) { value in
                PadBottomCard(isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })) { content(value) }
            }
        } else {
            windowModal(item: item, content: content)
        }
    }

    /// A phone's Settings rows sit on translucent cards, so the theme shows through them.
    @ViewBuilder func padSettingsRow() -> some View {
        if UIDevice.current.userInterfaceIdiom == .phone { listRowBackground(Rectangle().fill(.ultraThinMaterial)) } else { self }
    }

    /// On a phone a section header is a glass pill rather than a full-width band.
    @ViewBuilder func padSectionHeaderPill() -> some View {
        if UIDevice.current.userInterfaceIdiom == .phone {
            padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(.primary)
                .glassEffect(.regular, in: Capsule())
                .padding(.horizontal, 16)
                .listRowBackground(Color.clear)
        } else {
            self
        }
    }

    /// On a phone the page list is the root of the Settings sheet, so it takes the
    /// a large title over the transparent page list, and a close button.
    func padSettingsSidebarChrome() -> some View { modifier(PadSettingsSidebarChrome()) }
}

/// A glass card rising from the screen's bottom edge, inset a little, as tall as its content.
private struct PadBottomCard<Content: View>: View {
    @Binding var isPresented: Bool
    @ViewBuilder let content: () -> Content
    @State private var contentHeight: CGFloat = 0
    @State private var dragOffset: CGFloat = 0
    @State private var isScrolledToTop = true
    @State private var dragBeganAtTop: Bool?

    var body: some View {
        // Lower corners follow the display's own; upper ones match the profile surface the frame art is cut for.
        let top = MemberProfilePopover<EmptyView>.surfaceCornerRadius
        let shape = ConcentricRectangle(topLeadingCorner: .fixed(top), topTrailingCorner: .fixed(top), bottomLeadingCorner: .concentric(minimum: 32), bottomTrailingCorner: .concentric(minimum: 32))
        ZStack(alignment: .bottom) {
            // Clear, but still catching taps, so a tap beside the card closes it.
            Color.clear.contentShape(.rect).ignoresSafeArea().onTapGesture { isPresented = false }
            ScrollView {
                content()
                    // Window modals nested in the card (a game's page) size themselves to the card, as they do to a window.
                    .environment(\.windowModalAvailableSize, CGSize(width: UIScreen.main.bounds.width - 16, height: UIScreen.main.bounds.height * 0.8))
                    .frame(maxWidth: .infinity)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
                .scrollBounceBehavior(.basedOnSize)
                // A profile's ideal height runs taller than what it draws, so the card takes the height
                // its content was actually laid out at rather than the scroll view's ideal.
                .frame(height: min(contentHeight, UIScreen.main.bounds.height * 0.8))
                .animation(.snappy(duration: 0.2), value: contentHeight)
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y <= -$0.contentInsets.top + 0.5 } action: { isScrolledToTop = $1 }
                // The drag gesture reports only after ~10pt of travel, by which time the scroll view may have
                // reached the top; the touch-down phase is the last moment the offset still says where it began.
                .onScrollPhaseChange { _, phase in if phase == .tracking { dragBeganAtTop = isScrolledToTop } }
                // Inset from the screen's edges, so the card's corners follow the display's instead of sitting in them.
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
                // Set inside the clip and glass, which would otherwise resolve their concentric corners against it
                // (32) instead of the display's, leaving the card's corners short of the screen's.
                // Everything inside takes its corners from this shape, less its own inset.
                .containerShape(UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: 32, bottomTrailingRadius: 32, topTrailingRadius: top, style: .continuous))
                .clipShape(shape)
                .glassEffect(.regular, in: shape)
                .backgroundPreferenceValue(ProfileFrameAnchorKey.self) { ProfileFrameDecoration(anchor: $0, order: "back") }
                .overlayPreferenceValue(ProfileFrameAnchorKey.self) { ProfileFrameDecoration(anchor: $0, order: "front") }
                // Moved at render time, so the glass, frame art and content shift in one pass instead of
                // each catching up on its own layout update (which drew as ghosted, torn copies).
                .visualEffect { [dragOffset] content, _ in content.offset(y: dragOffset) }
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
                    if dragOffset > 0, drag.predictedEndTranslation.height > min(contentHeight, UIScreen.main.bounds.height * 0.8) / 2 {
                        withAnimation(.smooth(duration: 0.25)) { dragOffset = UIScreen.main.bounds.height } completion: { isPresented = false }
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
        if UIDevice.current.userInterfaceIdiom == .phone {
            content
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .scrollEdgeEffectStyle(.soft, for: .top)
                .navigationTitle("Settings")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } }
                }
        } else {
            content.listStyle(.sidebar)
        }
    }
}

/// The soundboard's popover has no room on a phone, so there it opens as a sheet instead.
func padPopoverBinding(_ binding: Binding<Bool>) -> Binding<Bool> {
    UIDevice.current.userInterfaceIdiom == .phone ? .constant(false) : binding
}

func padSheetBinding(_ binding: Binding<Bool>) -> Binding<Bool> {
    UIDevice.current.userInterfaceIdiom == .phone ? binding : .constant(false)
}

/// The keyboard's safe area already clears the home indicator, so a footer above it closes the gap that leaves.
/// A phone's conversation ignores the bottom container edge, so there the keyboard leaves no gap to close.
struct PadKeyboardGap: ViewModifier {
    @State private var isKeyboardUp = false

    func body(content: Content) -> some View {
        content
            .padding(.bottom, isKeyboardUp && UIDevice.current.userInterfaceIdiom != .phone ? -PadSafeArea.bottom : 0)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isKeyboardUp = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isKeyboardUp = false }
    }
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
                guard UIDevice.current.userInterfaceIdiom == .phone,
                      let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
                withAnimation(.easeOut(duration: 0.25)) {
                    keyboardHeight = max(0, UIScreen.main.bounds.height - frame.minY)
                }
            }
    }
}
