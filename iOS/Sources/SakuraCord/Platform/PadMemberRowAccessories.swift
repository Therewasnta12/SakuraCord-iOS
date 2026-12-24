@testable import SakuraCordCore
import AppKitShim
import SwiftUI
import UIKit

/// macOS shows a row's trailing controls (a friend request's Accept and Ignore) over the hovered row
/// only. A phone has no hover, so every visible row keeps its own.
extension NativeMemberListCanvasView {
    func installPadRowAccessories(in range: Range<Int>) {
        guard let rowAccessory else { return }
        var spare: [NSHostingView<AnyView>] = []
        let visible = Set(range.map { items[$0].id })
        for (id, accessory) in padRowAccessories where !visible.contains(id) {
            padRowAccessories[id] = nil
            spare.append(accessory.host)
        }
        let width = InterfaceScale.metric(presentation.trailingAccessoryWidth + 8)
        for index in range {
            guard case .member(let member, _) = items[index] else { continue }
            let id = items[index].id
            let host = padRowAccessories[id]?.host ?? spare.popLast() ?? {
                let host = NSHostingView(rootView: AnyView(EmptyView()))
                host.sizingOptions = []
                host.safeAreaRegions = []
                host.layer.zPosition = 11
                addSubview(host)
                return host
            }()
            // Rebuilt only when the row changes, such as a request becoming a friend, not on every scroll step.
            if padRowAccessories[id]?.member != member {
                host.rootView = AnyView(
                    rowAccessory(member)
                        .padding(.trailing, InterfaceScale.metric(8))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                )
                padRowAccessories[id] = (member, host)
            }
            let row = itemRect(at: index)
            host.frame = CGRect(x: bounds.maxX - NativeMemberListMetrics.horizontalInset - width, y: row.minY, width: width, height: row.height)
        }
        spare.forEach { $0.removeFromSuperview() }
    }
}
