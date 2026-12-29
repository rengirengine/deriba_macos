import CoreGraphics
import SwiftUI
import Testing
@testable import Deriba

/// Tests that the tags of a narrow drawing stay inside it, and that the numbers under its blocks do not
/// overlap.
@MainActor
@Suite("The tags and the numbers of narrow drawings")
struct NarrowDrawingTests {
    // MARK: The numbers of the hops

    /// The horizontal centers of the blocks of a route. `pitch` is the distance between two neighboring
    /// centers.
    private func middles(of hopNumbers: [Int], pitch: CGFloat) -> [CGFloat] {
        hopNumbers.indices.map { index in 60 + pitch * CGFloat(index) }
    }

    @Test("Each hop has its number while the numbers fit between the blocks")
    func numbersFit() {
        let hopNumbers = Array(1...12)
        let numbered = RouteDrawing.numberedHops(
            hopNumbers, middles: middles(of: hopNumbers, pitch: 30), pitch: 30, favored: [1, 12]
        )
        #expect(numbered == Set(hopNumbers))
    }

    @Test("Numbers that would run together keep 4 points apart", arguments: [9.7, 10.6, 11.7, 14.6, 16.4, 17.9])
    func numbersApart(pitch: CGFloat) {
        let hopNumbers = Array(1...24)
        let middles = middles(of: hopNumbers, pitch: pitch)
        let favored = [1, 24, 13, 4]
        let numbered = RouteDrawing.numberedHops(hopNumbers, middles: middles, pitch: pitch, favored: favored)
        #expect(numbered.count < hopNumbers.count)
        // The first hop, the target, the hop under the pointer and the hop with the largest increase keep
        // their numbers.
        #expect(favored.allSatisfy(numbered.contains))
        let spans = hopNumbers.indices.filter { index in numbered.contains(hopNumbers[index]) }.map { index in
            let width = GraphText.width(of: String(hopNumbers[index]), weight: .semibold)
            return (middles[index] - width / 2)...(middles[index] + width / 2)
        }
        for (left, right) in zip(spans, spans.dropFirst()) {
            #expect(right.lowerBound - left.upperBound >= 4 - 0.001)
        }
    }

    @Test("Between the favored numbers stands the number of every k-th hop")
    func everyKthHop() {
        // A number with two digits and the gap beside it need the space of two blocks, so every second hop
        // can have a number.
        let hopNumbers = Array(1...20)
        let numbered = RouteDrawing.numberedHops(
            hopNumbers, middles: middles(of: hopNumbers, pitch: 13), pitch: 13, favored: [1, 20]
        )
        #expect(numbered == [1, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20])
    }

    @Test("A favored number stands before the numbers beside it")
    func favoredFirst() {
        let hopNumbers = Array(1...24)
        let numbered = RouteDrawing.numberedHops(
            hopNumbers, middles: middles(of: hopNumbers, pitch: 10), pitch: 10, favored: [1, 24, 13, 12]
        )
        #expect(numbered.contains(13))
        #expect(!numbered.contains(12))
        #expect(!numbered.contains(14))
    }

    // MARK: The tags of the rows of Under Load

    @Test(
        "The tags of the rows of Under Load stay inside the drawing",
        arguments: [1, 4, 5, 6, 7, 8], [GraphStyle.solid, .flat]
    )
    func loadTagsInside(groups: Int, style: GraphStyle) async throws {
        let document = try await Retro(runner: DemoRetroRunner()).load(.standard)
        let template = try #require(document.targets.first)
        let targets = (0..<groups).map { index in
            LoadedTarget(
                targetIdentifier: "Internet.Target\(index)",
                idle: template.idle, receiving: template.receiving, sending: template.sending,
                receivingEffect: template.receivingEffect, sendingEffect: template.sendingEffect
            )
        }
        let crowded = LoadDocument(busyAboveBitsPerSecond: document.busyAboveBitsPerSecond, findings: [], targets: targets)
        // Both widths are smaller than that of the drawing on the smallest page (`PageSize.smallestWidth`).
        for width: CGFloat in [412, 572] {
            let size = CGSize(width: width, height: LoadGraph.spec.height)
            for increasesContrast in [false, true] {
                let context = GraphContext.atRest(increasesContrast: increasesContrast, style: style)
                let right = try #require(try DrawingInk.rightEnd(of: LoadDrawing(document: crowded, test: nil, context: context), size: size))
                // If the edge of the drawing cut off a tag, the last points would contain a part of the tag.
                #expect(right <= width - 1, "\(groups) groups in \(width) points end at \(right)")
            }
        }
    }
}

/// Measures how far a drawing extends to the right, in points.
@MainActor
enum DrawingInk {
    static func rightEnd(of view: some View, size: CGSize) throws -> CGFloat? {
        let scale: CGFloat = 2
        let pixels = try Pixels(of: view.frame(width: size.width, height: size.height).image(scale: scale))
        var maxX = -1
        for y in 0..<pixels.height {
            for x in stride(from: pixels.width - 1, to: maxX, by: -1) where pixels.hasInk(x: x, y: y) {
                maxX = x
                break
            }
        }
        return maxX < 0 ? nil : CGFloat(maxX + 1) / scale
    }
}
