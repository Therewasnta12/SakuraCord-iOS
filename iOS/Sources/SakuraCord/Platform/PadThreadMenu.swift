@testable import SakuraCordCore
import SwiftUI

/// A thread's actions as a native menu, which UIKit grows out of its button and folds back into it.
struct PadThreadActionsMenu<Label: View>: View {
    let menu: ThreadActionsMenu
    @ViewBuilder let label: Label

    var body: some View {
        Menu {
            ForEach(Array(menu.sections.enumerated()), id: \.offset) { index, section in
                if index == 0, !menu.title.isEmpty {
                    Section(menu.title) { PadThreadMenuEntries(entries: section) }
                } else {
                    Section { PadThreadMenuEntries(entries: section) }
                }
            }
        } label: { label }
            .menuIndicator(.hidden)
    }
}

private struct PadThreadMenuEntries: View {
    let entries: [ThreadMenuEntry]

    var body: some View {
        ForEach(entries) { entry in
            switch entry.content {
            case let .action(action):
                Button(role: entry.isDestructive ? .destructive : nil, action: action) { row(entry) }
                    .disabled(!entry.isEnabled)
            case let .submenu(children):
                Menu { PadThreadMenuEntries(entries: children) } label: { row(entry) }
            case .slot:
                EmptyView()
            }
        }
    }

    @ViewBuilder private func row(_ entry: ThreadMenuEntry) -> some View {
        if let image = entry.isChecked ? "checkmark" : entry.systemImage {
            Label { Text(entry.title); if let subtitle = entry.subtitle { Text(subtitle) } } icon: { SakuraCordSystemSymbol.swiftUIImage(named: image) }
        } else {
            Text(entry.title)
            if let subtitle = entry.subtitle { Text(subtitle) }
        }
    }
}
