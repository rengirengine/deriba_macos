import CoreGraphics
import Foundation
import Testing
@testable import Deriba

/// Tests the positions of the cards and the lines with different widths and numbers of targets.
@Suite("The layout of the Path graph in 2D")
@MainActor
struct PathLayoutTests {
    /// The widths of the drawing on the smallest page, on a usual page and on a wide page.
    private nonisolated static let widths: [CGFloat] = [632, 852, 1_400]

    /// The places of the demonstration with `count` targets on the internet and with additional devices on
    /// the local network.
    private func tokens(targetsOnTheInternet count: Int, devices: Int = 0) async throws -> [PathDrawing.Token] {
        let output = try await DemoRetroRunner().output(of: .diagnose).changingDocument { document in
            let targets = document["targets"] as? [[String: Any]] ?? []
            let isOnTheInternet = { (target: [String: Any]) in target["layer"] as? String == "internet" }
            let first = targets.first(where: isOnTheInternet) ?? [:]
            document["targets"] = targets.filter { target in !isOnTheInternet(target) } + (0..<count).map { index in
                first.merging(["target_identifier": "Internet.Target\(index)"]) { _, new in new }
            } + (0..<devices).map { index in
                first.merging(["target_identifier": "Home.Device\(index)", "layer": "local_network"]) { _, new in new }
            }
        }
        let diagnosis = try RetroJSON.decode(DiagnoseDocument.self, from: output, of: .diagnose)
        return PathDrawing(document: diagnosis, context: .atRest()).tokens
    }

    @Test("All cards stay in the drawing and apart from each other", arguments: [1, 4, 7, 8, 20], widths)
    func cards(count: Int, width: CGFloat) async throws {
        let tokens = try await tokens(targetsOnTheInternet: count)
        #expect(tokens.count { token in token.place == .internet } == count)
        let size = CGSize(width: width, height: PathGraph.spec.height(for: .flat))
        let layout = PathLayout(tokens, in: size)
        let cards = tokens.map(layout.card)
        for (index, card) in cards.enumerated() {
            #expect(CGRect(origin: .zero, size: size).contains(card), "\(tokens[index].name)")
            // A card must have room for one line of text.
            #expect(card.height >= 16 && card.width >= 60, "\(tokens[index].name): \(card)")
            for other in cards[(index + 1)...] {
                #expect(!card.intersects(other), "\(tokens[index].name)")
            }
        }
    }

    @Test("A crowded local network has readable cards, and a gap behind it stays visible", arguments: widths)
    func crowdedLocalNetwork(width: CGFloat) async throws {
        let tokens = try await tokens(targetsOnTheInternet: 3, devices: 9)
        let layout = PathLayout(tokens, in: CGSize(width: width, height: PathGraph.spec.height(for: .flat)))
        let cards = tokens.map(layout.card)
        #expect(cards.allSatisfy { card in card.width >= 60 })
        #expect(!layout.hasFigures || cards.allSatisfy { card in card.width >= PathLayout.widthWithFigure })
        let target = try #require(tokens.first { token in token.place == .internet })
        let way = try #require(layout.way(to: target))
        let gap = CGRect(x: (way.start.x + way.branch.x) / 2 - 7, y: way.start.y - 7, width: 14, height: 14)
        #expect(cards.allSatisfy { card in !card.intersects(gap) })
    }

    @Test("The lines go from left to right and end at their cards", arguments: widths)
    func lines(width: CGFloat) async throws {
        let tokens = try await tokens(targetsOnTheInternet: 4)
        let layout = PathLayout(tokens, in: CGSize(width: width, height: PathGraph.spec.height(for: .flat)))
        for token in tokens {
            guard let way = layout.way(to: token) else {
                #expect(token.column == 0)
                continue
            }
            #expect(way.end == CGPoint(x: layout.card(of: token).minX, y: layout.card(of: token).midY))
            // Both horizontal parts of a line must have room for the gap with a cross that marks a failed
            // connection.
            #expect(way.branch.x - way.start.x >= 18)
            #expect(way.end.x - way.turn.x >= 18)
        }
    }

    @Test("A bead goes along the line at an even pace")
    func bead() {
        let points = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 30, y: 10)]
        #expect(PathLayout.point(on: points, atPart: 0) == CGPoint(x: 0, y: 0))
        #expect(PathLayout.point(on: points, atPart: 0.5) == CGPoint(x: 10, y: 10))
        #expect(PathLayout.point(on: points, atPart: 1) == CGPoint(x: 30, y: 10))
        #expect(PathLayout.point(on: [], atPart: 0.5) == nil)
    }
}
