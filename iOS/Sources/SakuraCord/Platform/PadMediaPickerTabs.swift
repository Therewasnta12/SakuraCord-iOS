import SwiftUI

enum PadMediaTab: String, CaseIterable, Identifiable {
    case emoji = "Emoji", gifs = "GIFs", stickers = "Stickers"
    var id: Self { self }
}

/// One panel for the phone's three pickers, so the composer needs a single button for them.
struct PadMediaPickerTabs<Emoji: View, GIFs: View, Stickers: View>: View {
    @Binding var tab: PadMediaTab
    let hasGIFs: Bool
    let hasStickers: Bool
    @ViewBuilder let emoji: Emoji
    @ViewBuilder let gifs: GIFs
    @ViewBuilder let stickers: Stickers

    var body: some View {
        // A bottom sheet: the tabs sit at the top, so the keyboard never covers them.
        VStack(spacing: 0) {
            Picker("Picker", selection: $tab) {
                ForEach(PadMediaTab.allCases.filter { $0 == .emoji || ($0 == .gifs ? hasGIFs : hasStickers) }) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.top, 20)
            .padding(.bottom, 8)
            Group {
                switch tab {
                case .gifs: gifs
                case .stickers: stickers
                case .emoji: emoji
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
            .id(tab)
        }
        .animation(.smooth(duration: 0.25), value: tab)
        .ignoresSafeArea(edges: .bottom)
        // Half open the sheet leaves the bar showing; taller, it would sit over the tabs.
        .onGeometryChange(for: Bool.self) { $0.frame(in: .global).minY < UIScreen.main.bounds.height * 0.3 } action: {
            PadModalPresence.shared.set($0, for: ObjectIdentifier(PadMediaTab.self))
        }
        // Every opening starts on emoji.
        .onDisappear {
            tab = .emoji
            PadModalPresence.shared.set(false, for: ObjectIdentifier(PadMediaTab.self))
        }
    }
}
