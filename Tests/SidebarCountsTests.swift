import AppKit
import SwiftUI
import Testing

@testable import Shellhand

/// **The counts down the sidebar stand in one column.**
///
/// Ungrouped is why this exists. It carried no count at all while All Hosts
/// above it and every group beside it did, because it was built as a plain
/// `header` — and once it has one, that the number lands in their column
/// rather than near it is a thing nobody could see without driving the
/// sidebar, which this app's views do not answer to.
///
/// So it is measured, the way `TerminalMiniatureTests` reads a palette's
/// pixels and `HostHeaderTests` reads a wrapped line's height: each row is
/// drawn into a bitmap at one width, and the rightmost column holding any ink
/// is read back. All three rows end with the same `Spacer` and count and none
/// is padded at its trailing edge, so all three edges should be the one
/// number.
///
/// `Shellhand.Group` spelled out: SwiftUI brings its own `Group` with it.
@MainActor
@Suite("The sidebar's counts")
struct SidebarCountsTests {
    /// Narrow enough to be a sidebar, wide enough that nothing is squeezed.
    private let width: CGFloat = 220
    /// One digit in every row, so the column is compared glyph for glyph
    /// rather than across "1" and "12".
    private let count = 3
    /// What `SidebarView.indent` gives a row at the groups' depth, where
    /// Ungrouped stands. Written out because that function is the view's own.
    private let depthOne: CGFloat = 14

    private func pixels(of view: some View) -> NSBitmapImageRep? {
        let renderer = ImageRenderer(content: view.frame(width: width, alignment: .leading))
        // Pixels for points, so an edge can be compared with a padding.
        renderer.scale = 1
        guard let image = renderer.nsImage, let data = image.tiffRepresentation
        else { return nil }
        return NSBitmapImageRep(data: data)
    }

    /// The rightmost column of the render holding any ink.
    ///
    /// The rows are drawn on nothing, so anything with alpha is the row
    /// itself. Read before any colour-space conversion: what is wanted here
    /// is where the glyph is, not what colour it came out.
    private func rightEdge(of view: some View) -> Int? {
        guard let rep = pixels(of: view) else { return nil }
        for x in stride(from: rep.pixelsWide - 1, through: 0, by: -1) {
            for y in 0..<rep.pixelsHigh
            where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 {
                return x
            }
        }
        return nil
    }

    private var allHosts: some View {
        AllHostsRow(count: count, here: false)
    }

    private var group: some View {
        GroupRow(
            group: Shellhand.Group(id: "prod", name: "Production"),
            expanded: true,
            count: count,
            drag: ListItem(kind: .group, id: "prod")) {}
            .padding(.leading, depthOne)
    }

    private func ungrouped(depth: CGFloat) -> some View {
        UngroupedRow(count: count).padding(.leading, depth)
    }

    /// **The control first**: without it "all three agree" could pass because
    /// the measurement hands back the frame's own width whatever is in it. A
    /// row pushed in from the trailing edge has to measure that much further
    /// left, or nothing below means anything.
    @Test("the counts of All Hosts, a group and Ungrouped end in one column")
    func oneColumn() throws {
        let edge = try #require(rightEdge(of: ungrouped(depth: depthOne)))
        let pushed = try #require(rightEdge(of: ungrouped(depth: depthOne).padding(.trailing, 10)))
        #expect(abs((edge - pushed) - 10) <= 1,
                "the render is not measuring where the count is")

        let onAllHosts = try #require(rightEdge(of: allHosts))
        let onGroup = try #require(rightEdge(of: group))
        #expect(onAllHosts == edge, "Ungrouped's count is out of All Hosts' column")
        #expect(onGroup == edge, "Ungrouped's count is out of the groups' column")
    }

    /// The indent is on the leading side, and the count is pushed to the
    /// trailing edge by a `Spacer` — so how far in the row sits cannot move
    /// it. That is the arithmetic a group's row already relies on, its
    /// padding being outside its `HStack` too.
    @Test("how far Ungrouped is indented does not move its count")
    func indentLeavesItAlone() throws {
        let edges = try [0, depthOne, depthOne * 2].map {
            try #require(rightEdge(of: ungrouped(depth: $0)))
        }
        #expect(Set(edges).count == 1, "the indent carried the count with it: \(edges)")
    }

    /// It is a header with a number on it, not a row that grew one: the whole
    /// row is caption-sized, so it stands as tall as the label it replaced and
    /// the sidebar's rows stay even.
    @Test("the count does not make the row taller than the label it replaced")
    func sameHeight() throws {
        let label = Text("Ungrouped").font(.caption).foregroundStyle(.secondary)
        let was = try #require(pixels(of: label)).pixelsHigh
        let now = try #require(pixels(of: UngroupedRow(count: count))).pixelsHigh
        #expect(was > 0)
        #expect(abs(now - was) <= 1, "the row is \(now)pt tall where the label was \(was)")
    }
}
