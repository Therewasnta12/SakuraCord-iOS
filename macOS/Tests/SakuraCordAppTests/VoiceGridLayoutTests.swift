@testable import SakuraCord
import CoreGraphics
import Testing

@MainActor
@Test func `voice grid draws participants as squares and a stream two squares wide`() {
    let layout = VoiceGridLayout.fitted(in: CGSize(width: 400, height: 900), spans: [1, 1, 2])

    #expect(layout.frames[0].width == layout.frames[0].height)
    #expect(layout.frames[2].width == layout.frames[0].width * 2 + VoiceGridLayout.spacing)
    #expect(layout.frames[2].minY > layout.frames[0].maxY)
}
