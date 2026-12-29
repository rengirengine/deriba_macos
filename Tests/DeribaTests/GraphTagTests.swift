import CoreGraphics
import SwiftUI
import Testing
@testable import Deriba

/// The tags are the labels with the numbers of a graph. Each tag is beside its shape, and tags do not
/// overlap.
@Suite("The tags of the graphs")
struct GraphTagTests {
    private let room: ClosedRange<CGFloat> = 0...200

    @Test("A tag with room stands where it asks to stand")
    func alone() {
        let tops = TagColumn.tops(asked: [10, 100], heights: [20, 20], in: room)
        #expect(tops == [10, 100])
    }

    @Test("Tags that ask for one place stand in a pile around it, in their order")
    func pile() {
        let asked: [CGFloat] = [50, 52, 54]
        let tops = TagColumn.tops(asked: asked, heights: [20, 20, 20], in: room, gap: 3)
        #expect(tops.count == 3)
        for index in 1..<tops.count {
            #expect(tops[index] >= tops[index - 1] + 20 + 3 - 0.001)
        }
        // The tags are centered around the average of the positions that they ask for.
        let middle = (tops[0] + tops[2] + 20) / 2
        #expect(abs(middle - 62) < 0.001)
    }

    @Test("A pile at an end of the room stays in the room")
    func ends() {
        let low = TagColumn.tops(asked: [190, 195], heights: [20, 20], in: room)
        #expect(low[1] + 20 <= room.upperBound)
        #expect(low[1] >= low[0] + 20)
        let high = TagColumn.tops(asked: [-30, -10], heights: [20, 20], in: room)
        #expect(high[0] == room.lowerBound)
        #expect(high[1] >= high[0] + 20)
    }

    @Test("A pile that reaches a tag over it takes that tag in")
    func joins() {
        // The second and the third tag move apart. The second one would then overlap the first one.
        let tops = TagColumn.tops(asked: [40, 70, 72], heights: [20, 20, 20], in: room, gap: 3)
        for index in 1..<tops.count {
            #expect(tops[index] >= tops[index - 1] + 20 + 3 - 0.001)
        }
    }

    @Test("The string of a tag over or under its knot hangs straight")
    func hole() {
        let tag = Tag(title: "5,63 ms", detail: "added here", ink: Inks(scheme: .light, increasesContrast: false).peach)
        let plate = CGRect(x: 100, y: 10, width: 80, height: 36)
        #expect(tag.hole(of: plate, on: .bottom, towards: CGPoint(x: 130, y: 90)) == CGPoint(x: 130, y: 46))
        // The line starts to the left of the tag. The hole, at which the line ends, remains inside the tag.
        #expect(tag.hole(of: plate, on: .top, towards: CGPoint(x: 20, y: 0)).x == 108)
        #expect(tag.hole(of: plate, on: .leading, towards: CGPoint(x: 20, y: 0)) == CGPoint(x: 100, y: 28))
    }
}
