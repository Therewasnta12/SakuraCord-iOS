import AppKit

extension NativeMessageTimelineCoordinator {
    func updateTimestampObservation() {
        // Parse once per update; the clock ticks every second and only needs to reformat.
        timestampTokens = items.reduce(into: [:]) { tokens, item in
            let content = if let row = item.messageRow {
                TimestampMentionPresentation.sources(in: row.message, replyContent: row.replyPreview?.content)
            } else {
                // The beginning row shows the channel topic, which can hold timestamps too.
                item.beginning?.topic.map { [$0] } ?? []
            }
            let parsed = content.flatMap(TimestampMentionPresentation.tokens(in:))
            guard !parsed.isEmpty else { return }
            tokens[item.identifier] = parsed
        }
        timestampLabels = timestampLabels.filter { timestampTokens[$0.key] != nil }
        timestampWindowChanged()
    }

    func timestampWindowChanged() {
        guard scrollView?.window != nil, !timestampTokens.isEmpty else {
            RelativeTimestampClock.shared.remove(self)
            return
        }
        RelativeTimestampClock.shared.observe(self) { [weak self] date in
            self?.refreshTimestampPresentation(at: date)
        }
        refreshTimestampPresentation(at: .now)
    }

    func refreshTimestampPresentation(at date: Date) {
        guard let scrollView, let window = scrollView.window,
              window.occlusionState.contains(.visible), !scrollView.isHiddenOrHasHiddenAncestor
        else { return }
        refreshTimestampLayouts(at: date)
    }

    func refreshTimestampLayouts(at date: Date) {
        guard !isApplyingUpdate, layoutPreparation == nil, pendingLayoutWidth == nil,
              let canvas, let scrollView, layoutWidth > 0,
              let visibleRange = visiblePreviewRange()
        else { return }
        // Rows out of view keep their labels until they scroll in, when the
        // next tick refreshes them, so a tick lays out only a screenful.
        let visibleIdentifiers = Set(items[visibleRange].map(\.identifier))
        let changedIdentifiers = Set(timestampTokens.compactMap { identifier, tokens in
            guard visibleIdentifiers.contains(identifier) else { return nil as NativeMessageTimelineItem.Identifier? }
            let labels = tokens.reduce(into: [String: String]()) { result, token in
                result[token.rawToken] = token.formatted(relativeTo: date)
            }
            guard timestampLabels[identifier] != labels else { return nil as NativeMessageTimelineItem.Identifier? }
            timestampLabels[identifier] = labels
            return identifier
        })
        guard !changedIdentifiers.isEmpty else { return }
        cachedItemLayouts = cachedItemLayouts.filter { !changedIdentifiers.contains($0.key.identifier) }
        let wasNearBottom = scrollState().isNearBottom
        let anchor = visibleAnchor()
        var changed = IndexSet()
        var changesHeight = false
        isApplyingUpdate = true
        defer { isApplyingUpdate = false }
        for index in items.indices where changedIdentifiers.contains(items[index].identifier) {
            // Deliberately bypass layoutPreparation and recent-conversation caches.
            let updated = NativeTimelineRowLayout.make(
                item: items[index], width: layoutWidth, source: parent.model, relativeTo: date
            )
            changesHeight = changesHeight || abs(updated.height - rowHeights[index]) >= 0.5
            layouts[index] = updated
            rowHeights[index] = updated.height
            canvas.invalidateBitmap(items[index].identifier)
            canvas.mentionPointerRegionCache[items[index].identifier] = nil
            canvas.codeBlockPointerRegionCache[items[index].identifier] = nil
            canvas.accessibilityProxies.remove(items[index].identifier)
            changed.insert(index)
        }
        guard !changed.isEmpty else { return }
        if changesHeight { rebuildOrigins() }
        applySnapshot(to: canvas, in: scrollView)
        canvas.window?.invalidateCursorRects(for: canvas)
        if changesHeight {
            canvas.invalidateVisibleContent()
            if wasNearBottom {
                _ = scroll(to: .bottom, in: scrollView)
            } else if let anchor {
                restore(anchor)
            }
        } else {
            canvas.invalidateRows(changed)
        }
    }
}
