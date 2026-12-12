import AppKitShim
import Testing
import UniformTypeIdentifiers

struct FileTypeIconTests {
    // Drawing code asks on every card, on the main thread, so a lookup must not render a bitmap again.
    @Test func lookupsOfOneCategoryShareOneImage() throws {
        let first = try #require(AKFileTypeIcon.image(for: .mpeg4Movie))
        let second = try #require(AKFileTypeIcon.image(for: .quickTimeMovie))
        #expect(first === second)
    }

    @Test func categoriesHaveDifferentIcons() throws {
        let movie = try #require(AKFileTypeIcon.image(for: .movie))
        let pdf = try #require(AKFileTypeIcon.image(for: .pdf))
        #expect(movie !== pdf)
    }
}
