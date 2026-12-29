import SwiftUI

extension SolidPathDrawing {
    /// The positions and sizes of all parts of the 3D Path graph for one size of the drawing.
    ///
    /// Each place is a `Figure` on a flat block, the coaster. A place that is not OK also has an emblem, the
    /// figure of its state, above it. A column contains the places of one step of the route. Its first row is
    /// at the front, and the other rows are behind it. The tags of the last column are to the right of the
    /// floor. In each other column, only the first row has a tag, which is below the floor.
    ///
    /// The figures have the largest scale that fits, or a smaller one that leaves enough space for the states
    /// in the tags below the floor. Tags of the last column that do not fit even at the smallest scale are
    /// omitted.
    struct Layout {
        /// In descending order.
        static let figureScales: [CGFloat] = [1.25, 1.1, 1.0, 0.9, 0.8]
        /// The size of a coaster at the largest scale of the figures. Coasters shrink in proportion to the
        /// figures.
        static let largestCoasterSize = CGSize(width: 46, height: 5)
        static let largestCoasterDepth: CGFloat = 26
        static let cableWidth: CGFloat = 3
        /// The scale of the emblems at the largest scale of the figures.
        static let largestEmblemScale: CGFloat = 1.1
        /// The height that a figure and its emblem need above a coaster at the largest scale.
        static let figuresHeight: CGFloat = 76
        /// The distance between two rows at the largest scale if the height of the drawing does not limit it.
        static let widestRowPitch: CGFloat = 48
        /// The smallest distance between two figures, and between an emblem and a cable below it.
        static let figureRoom: CGFloat = 3
        /// The distance between the back of the last column and its tags. `narrowStringLength` applies to
        /// narrow windows.
        static let stringLength: CGFloat = 30
        static let narrowStringLength: CGFloat = 18
        /// The average distance between columns from which the tags of the last column can include the
        /// states.
        static let roomyPitch: CGFloat = 104
        /// How far before its coasters the cable of a column with several rows branches. From this point, the
        /// cable of each row is visible beside the coaster in front of it.
        static let branchRoom: CGFloat = 44
        /// The length of a gap, which marks an interrupted connection in a cable.
        static let gapLength: CGFloat = 10
        /// The shortest cable with space for a gap and 7 points of cable on each side of it. The coasters
        /// hide some of these points. It leads to a single target, or to the branch before the internet
        /// targets.
        static let gapRoom: CGFloat = 24
        /// The shortest visible cable from a branch to the coaster of a row, with space for a gap and 5
        /// points of cable on each side of it. `hiddenCables` is added to it.
        static let rowCableRoom: CGFloat = 20
        /// The shortest cable without space for a gap, such as the one between this Mac and the Wi-Fi, or the
        /// one before the branch to the router and the devices.
        static let plainRoom: CGFloat = 16
        /// The longest distance between the left sides of two columns.
        static let longestPitch: CGFloat = 220
        /// The distance between two tags below the floor.
        static let tagGap: CGFloat = 4
        /// The smallest horizontal distance between a knot, the end of a connecting line at a coaster, and
        /// the side of its tag. It equals the inset in `Tag.hole`, which keeps the line vertical.
        static let knotInset: CGFloat = 8
        /// The smallest horizontal distance between a knot and the side of its coaster.
        static let knotRoom: CGFloat = 3

        let floorY: CGFloat
        /// One of `figureScales`.
        let figureScale: CGFloat
        let emblemScale: CGFloat
        let coasterSize: CGSize
        let coasterDepth: CGFloat
        let columnX: [CGFloat]
        let rowPitch: CGFloat
        /// The depth of the floor from the front of the first row to the back of the last one.
        let depth: CGFloat
        /// The left side of the tags of the last column.
        let tagsX: CGFloat
        /// The width of the widest tag of the last column that fits. Wider tags are omitted.
        let tagsWidth: CGFloat
        /// Whether the tags of the last column include the states. Otherwise, they contain only the names.
        let isRoomy: Bool
        /// Whether the tags below the floor include the states. Each tag must then still fit below its
        /// coaster.
        let hasFrontStates: Bool
        /// The height of the tallest figure in each column. All emblems of a column float above this height,
        /// including those of places that are down, whose figures lie flat.
        let emblemHeights: [CGFloat]
        /// The distance between `emblemHeights` and the emblems. It is larger if the rows are so close that
        /// an emblem would touch the figure behind it or cover the gap of a cable.
        let emblemGap: CGFloat
        /// The length of the hidden end of each cable, by column and row. The coaster at the end of the cable
        /// hides a part of it, and the figure in front of a back row hides more.
        let hiddenCables: [[CGFloat]]
        /// The column of the internet targets. The cable before its branch has space for a gap in the route
        /// of the provider.
        let routeColumn: Int?

        /// The sizes and distances at one scale of the figures.
        private struct Measures {
            let scale: CGFloat
            let coasterSize: CGSize
            let coasterDepth: CGFloat
            let rowPitch: CGFloat
            let depth: CGFloat
            /// How far the projection shifts the back of the last column to the right.
            let lastShift: CGFloat
            /// How far the side of the floor extends to the right of the last column at the height of its
            /// tags, plus a margin of 1 point.
            let floorReach: CGFloat
            let emblemHeights: [CGFloat]
            let emblemGap: CGFloat
            let hiddenCables: [[CGFloat]]
            /// The smallest distances between the coasters of neighboring columns.
            let shortestGaps: [CGFloat]
        }

        init(_ tokens: [Token], in size: CGSize) {
            let columns = (tokens.map(\.column).max() ?? 0) + 1
            let rows = (tokens.map(\.row).max() ?? 0) + 1
            // The tokens by column and row.
            var grid = [[Token?]](repeating: [], count: columns)
            for token in tokens {
                grid[token.column] += [Token?](repeating: nil, count: max(token.row + 1 - grid[token.column].count, 0))
                grid[token.column][token.row] = token
            }
            let last = tokens.filter { token in token.column == columns - 1 }
            let lastRows = grid[columns - 1].count
            let routeColumn = tokens.first { token in token.place == .internet }?.column
            // The space below the floor is for the tags of the first row.
            let floorY = (size.height - 56).rounded()
            /// The ratio of a scale to the largest one.
            func share(_ scale: CGFloat) -> CGFloat {
                scale / Self.figureScales[0]
            }
            /// The smallest distance between two rows at which the widest emblem, the tortoise, fits beside
            /// the globe or the device in the row behind it.
            func shortestRowPitch(_ scale: CGFloat) -> CGFloat {
                let reach = Figure.tortoise.size.width * Self.largestEmblemScale * share(scale) + Figure.globe.size.width * scale
                return (reach / 2 + Self.figureRoom) / Stage.lean.width
            }
            /// The distance between the rows at a scale. The last row must have enough height above it for a
            /// figure and its emblem.
            func rowPitch(_ scale: CGFloat) -> CGFloat {
                let widest = max(Self.widestRowPitch * share(scale), shortestRowPitch(scale))
                guard rows > 1 else {
                    return widest
                }
                let room = (Self.largestCoasterSize.height + Self.figuresHeight) * share(scale)
                let deepest = (floorY - room - 2) / -Stage.lean.height - Self.largestCoasterDepth * share(scale)
                return min(widest, max(deepest / CGFloat(rows - 1), 8))
            }
            func measures(_ scale: CGFloat) -> Measures {
                let coasterSize = CGSize(
                    width: Self.largestCoasterSize.width * share(scale), height: Self.largestCoasterSize.height * share(scale)
                )
                let coasterDepth = Self.largestCoasterDepth * share(scale)
                let emblemScale = Self.largestEmblemScale * share(scale)
                let rowPitch = rowPitch(scale)
                func middleDepth(ofRow row: Int) -> CGFloat {
                    rowPitch * CGFloat(row) + coasterDepth / 2
                }
                let heights = grid.map { places in (places.compactMap { token in token?.figure.size.height }.max() ?? 0) * scale }
                // The coaster hides the end of the cable that leads to it. In a back row, the figure in front
                // hides more of the cable. No cable leads to the first column, which contains this Mac.
                let lid = Stage.lean.width * (coasterSize.height - Self.cableWidth / 2) / -Stage.lean.height
                let hidden = grid.indices.map { column in
                    grid[column].indices.map { row -> CGFloat in
                        guard column > 0 else {
                            return 0
                        }
                        guard row > 0, let inFront = grid[column][row - 1] else {
                            return lid
                        }
                        let reach = inFront.figure.size.width * scale - coasterSize.width
                        return max(Stage.lean.width * rowPitch + reach / 2, lid)
                    }
                }
                func behind(_ token: Token, by rows: Int) -> Token? {
                    let places = grid[token.column]
                    return token.row + rows < places.count ? places[token.row + rows] : nil
                }
                var emblemGap: CGFloat = 6
                for token in tokens {
                    guard let emblem = token.emblem else {
                        continue
                    }
                    if let behind = behind(token, by: 1) {
                        let apart = Stage.lean.width * rowPitch
                        let touching = emblem.size.width * emblemScale / 2 + behind.figure.size.width * scale / 2 + Self.figureRoom
                        if apart < touching {
                            let over = behind.figure.size.height * scale - heights[token.column] - Stage.lean.height * rowPitch + 2
                            emblemGap = max(emblemGap, over)
                        }
                    }
                    // The cable two rows behind is at the height of the emblem. If that place is down and the
                    // emblem would cover the gap in its cable, the emblem moves above the cable.
                    guard token.column > 0, let down = behind(token, by: 2), down.isDown else {
                        continue
                    }
                    let middle = middleDepth(ofRow: token.row)
                    let cableMiddle = middleDepth(ofRow: down.row)
                    // Positions along that cable, relative to the left side of its coaster: `x` is the middle
                    // of the emblem, and `shown` is the visible end of the cable.
                    let x = coasterSize.width / 2 + Stage.lean.width * (middle - cableMiddle)
                    let reach = (emblem.size.width / 2 + Stage.lean.width * emblem.middleDepth) * emblemScale
                    let shown = -hidden[token.column][down.row]
                    guard x - reach < shown, x + reach > shown - Self.rowCableRoom else {
                        continue
                    }
                    // Heights above the floor: the lower end of the emblem without `emblemGap`, and the
                    // middle of the cable.
                    let foot = coasterSize.height + heights[token.column] - Stage.lean.height * (middle - emblem.middleDepth * emblemScale)
                    let cable = Self.cableWidth / 2 - Stage.lean.height * cableMiddle
                    emblemGap = max(emblemGap, cable + Self.cableWidth + Self.figureRoom - foot)
                }
                // The areas of the figure and the emblem of each token. The x-coordinate is relative to the
                // middle of the column at depth 0, and the y-coordinate is the height above the first row of
                // coasters.
                let boxes = grid.map { places in
                    places.map { token -> [CGRect] in
                        guard let token else {
                            return []
                        }
                        let middle = middleDepth(ofRow: token.row)
                        func box(_ figure: Figure, scale: CGFloat, height: CGFloat) -> CGRect {
                            let reach = (figure.size.width / 2 + Stage.lean.width * figure.middleDepth) * scale
                            let base = height - Stage.lean.height * (middle - figure.middleDepth * scale)
                            return CGRect(x: Stage.lean.width * middle - reach, y: base, width: reach * 2, height: figure.size.height * scale)
                        }
                        let figure = box(token.figure, scale: scale, height: 0)
                        guard let emblem = token.emblem else {
                            return [figure]
                        }
                        return [figure, box(emblem, scale: emblemScale, height: heights[token.column] + emblemGap)]
                    }
                }
                /// How far the coaster of a row extends to the right beside a box, in the coordinates of the
                /// boxes. The result is nil if the box is above or below the coaster. The right side of the
                /// coaster is slanted, so the result depends on the height of the box.
                func coasterEnd(ofRow row: Int, beside box: CGRect) -> CGFloat? {
                    let near = rowPitch * CGFloat(row)
                    let bottom = -Stage.lean.height * near - coasterSize.height
                    guard box.maxY > bottom, box.minY < -Stage.lean.height * (near + coasterDepth) else {
                        return nil
                    }
                    let rise = min(box.maxY - bottom, -Stage.lean.height * coasterDepth)
                    return coasterSize.width / 2 + Stage.lean.width * (near + rise / -Stage.lean.height)
                }
                // The cable before a column needs space for the gaps that it can have: the gap before each
                // target that is down, and the gap in the provider's route before the internet targets. In
                // addition, the figures of a column must not touch the back rows of the columns before it,
                // which the projection shifts to the right.
                var gaps: [CGFloat] = []
                for column in 1..<columns {
                    let places = grid[column]
                    let own = Self.rowCableRoom + (hidden[column].max() ?? 0)
                    var shortest = places.count > 1
                        ? (column == routeColumn ? Self.gapRoom : Self.plainRoom) + own
                        : places.contains { token in token?.isTarget == true } ? Self.gapRoom : Self.plainRoom
                    for backColumn in 0..<column {
                        // The distance between the two columns without the cable directly before `column`.
                        let between = CGFloat(column - backColumn) * coasterSize.width + gaps[backColumn..<(column - 1)].reduce(0, +)
                        for (backRow, lefts) in boxes[backColumn].enumerated() {
                            for rights in boxes[column].prefix(backRow + 1) {
                                for right in rights {
                                    var reach = coasterEnd(ofRow: backRow, beside: right) ?? -.infinity
                                    for left in lefts where left.maxY > right.minY && right.maxY > left.minY {
                                        reach = max(reach, left.maxX)
                                    }
                                    shortest = max(shortest, reach + Self.figureRoom - right.minX - between)
                                }
                            }
                        }
                    }
                    gaps.append(shortest)
                }
                let depth = rowPitch * CGFloat(rows - 1) + coasterDepth
                // The tags of the last column are at the heights of their knots (`TagColumn`) and must not
                // overlap the right side of the floor. This side is 4 points thick and slants to the right up
                // to the back of the floor, which can be deeper than the last column.
                let back = floorY + Stage.lean.height * (depth + 8)
                let knots = last.map { token in floorY - coasterSize.height / 2 + Stage.lean.height * middleDepth(ofRow: token.row) }.sorted()
                let tops = TagColumn.tops(
                    asked: knots.map { knot in knot - Tag.height.one / 2 },
                    heights: knots.map { _ in Tag.height.one },
                    in: 2...max(size.height - 2, 2)
                )
                let floorReach = tops.filter { top in top + Tag.height.one > back }.map { top -> CGFloat in
                    let side: CGFloat = (floorY + 4 - max(top, back)) / -Stage.lean.height
                    return 12 + Stage.lean.width * min(max(side, -8), depth + 8) + 1
                }.max() ?? 0
                return Measures(
                    scale: scale, coasterSize: coasterSize, coasterDepth: coasterDepth, rowPitch: rowPitch, depth: depth,
                    lastShift: Stage.lean.width * (rowPitch * CGFloat(lastRows - 1) + coasterDepth), floorReach: floorReach,
                    emblemHeights: heights, emblemGap: emblemGap, hiddenCables: hidden, shortestGaps: gaps
                )
            }
            /// The distance from the coasters of the last column to its tags. The tags are to the right of
            /// the back row, the connecting lines and the floor.
            func tagsShift(_ measures: Measures, string: CGFloat) -> CGFloat {
                max(measures.lastShift + string, measures.floorReach)
            }
            /// The total width available for the distances between the columns. `widestTag` is nil if the
            /// last column has no tags. The floor extends 12 points beyond the coasters and 8 points behind
            /// the last row.
            func freeWidth(_ measures: Measures, first: CGFloat, string: CGFloat, widestTag: CGFloat?) -> CGFloat {
                let tableRoom = 12 + Stage.lean.width * (measures.depth + 8) + 2
                let tagsRoom = columns > 1 ? widestTag.map { widest in tagsShift(measures, string: string) + widest + 2 } ?? 0 : 0
                return size.width - first - measures.coasterSize.width * CGFloat(columns) - max(tableRoom, tagsRoom)
            }
            // The widths of the tags below the floor if they contain only the names.
            let frontWidths = columns > 1
                ? grid.dropLast().map { places in places.first.flatMap { token in token }.map { token in Self.tagWidth(title: token.name, detail: nil) } ?? 0 }
                : []
            /// How much longer than the shortest one each distance must be to keep the tags below the floor
            /// under their coasters. Each tag is as far to the left as the previous tag allows, and its knot
            /// is at least `knotInset` inside it. The last column has no tag below the floor.
            func tagNeeds(_ measures: Measures, first: CGFloat) -> [CGFloat] {
                var needs: [CGFloat] = []
                var x = first
                var end = 2 - Self.tagGap
                for (column, tagWidth) in frontWidths.enumerated() {
                    if column > 0 {
                        x += measures.coasterSize.width + measures.shortestGaps[column - 1]
                        let need = max(end + Self.tagGap + Self.knotInset - x - measures.coasterSize.width / 2, 0)
                        needs.append(need)
                        x += need
                    }
                    end = max(x + measures.coasterSize.width / 2 - tagWidth / 2, end + Self.tagGap) + tagWidth
                }
                return columns > 1 ? needs + [0] : []
            }
            /// The x-coordinates of the columns. `free` is the total width for the distances between them.
            func places(_ measures: Measures, first: CGFloat, free: CGFloat) -> [CGFloat] {
                let gaps = Self.gaps(
                    shortest: measures.shortestGaps,
                    needs: tagNeeds(measures, first: first),
                    free: free,
                    longest: Self.longestPitch - measures.coasterSize.width
                )
                var columnX = [first]
                for gap in gaps {
                    columnX.append(columnX[columnX.count - 1] + measures.coasterSize.width + gap)
                }
                return columnX
            }
            // The tags below the floor, including their states.
            let front = grid.prefix(max(columns - 1, 1)).compactMap { places in places.first ?? nil }
            let frontStates = front.map { token in Self.tagWidth(title: token.name, detail: token.state) }
            /// Whether the tags below the floor have enough space for their states. The calculation must
            /// match `tags(of:layout:size:stage:)`, which positions the tags.
            func statesFit(_ measures: Measures, first: CGFloat, string: CGFloat, free: CGFloat) -> Bool {
                let columnX = places(measures, first: first, free: free)
                let tagsX = columnX[columnX.count - 1] + measures.coasterSize.width + tagsShift(measures, string: string)
                return Self.hang(
                    widths: frontStates,
                    under: front.map { token in columnX[token.column] + measures.coasterSize.width / 2 },
                    in: 2...max(columns > 1 ? tagsX - 6 : size.width - 2, 2)
                )
            }
            // The largest scale at which the rows fit into the height of the drawing.
            let deepScale = Self.figureScales.first { scale in rowPitch(scale) >= shortestRowPitch(scale) } ?? Self.figureScales.last ?? 1
            let deep = measures(deepScale)
            // The tags of the last column include the states if the columns fit beside them at this scale and
            // the tags below the floor can include their states as well.
            let states = last.map { token in Self.tagWidth(title: token.name, detail: token.state, isInline: true) }
            let roomyWidth = freeWidth(deep, first: 20, string: Self.stringLength, widestTag: states.max())
            let isRoomy = columns == 1 || roomyWidth >= (deep.shortestGaps + tagNeeds(deep, first: 20)).reduce(0, +)
                && roomyWidth / CGFloat(columns - 1) + deep.coasterSize.width >= Self.roomyPitch
                && statesFit(deep, first: 20, string: Self.stringLength, free: roomyWidth)
            // In a narrow window, the floor starts closer to the edge, and the connecting lines are shorter.
            let first: CGFloat = isRoomy ? 20 : 14
            let string = isRoomy ? Self.stringLength : Self.narrowStringLength
            var tags = isRoomy ? states : last.map { token in Self.tagWidth(title: token.name, detail: nil, isInline: true) }
            var chosen = deep
            var free: CGFloat? = isRoomy ? roomyWidth : nil
            var hasFrontStates = isRoomy && (columns > 1 || statesFit(deep, first: first, string: string, free: roomyWidth))
            if !isRoomy {
                let scales = Self.figureScales.filter { scale in scale <= deepScale }
                let all = scales.map { scale in scale == deepScale ? deep : measures(scale) }
                let rooms = all.map { measures in freeWidth(measures, first: first, string: string, widestTag: tags.max()) }
                // The width that remains at each scale. The smallest scale is the last resort, so it does not
                // reserve width for the tags below the floor.
                let spares = all.indices.map { index in
                    rooms[index] - all[index].shortestGaps.reduce(0, +)
                        - (index == all.count - 1 ? 0 : tagNeeds(all[index], first: first).reduce(0, +))
                }
                /// The width for the distances between the columns if the drawing were narrower by `narrower`
                /// points, or nil if the columns would not fit.
                func room(_ index: Int, narrower: CGFloat) -> CGFloat? {
                    spares[index] >= narrower ? rooms[index] - narrower : nil
                }
                /// Whether the tags below the floor could include their states if the drawing were narrower
                /// by `narrower` points. If the width is insufficient, only the smallest scale is possible,
                /// with the shortest distances.
                func keepsStates(_ index: Int, narrower: CGFloat) -> Bool {
                    let measures = all[index]
                    let free = room(index, narrower: narrower) ?? min(
                        measures.shortestGaps.reduce(0, +), freeWidth(measures, first: first, string: string, widestTag: nil) - narrower
                    )
                    return statesFit(measures, first: first, string: string, free: free)
                }
                // The largest scale that fits if the tags contain only the names.
                let named = all.indices.first { index in spares[index] >= 0 } ?? all.count - 1
                // `since` is the scale at which the states fit for the first time while the window grows.
                // Wider windows use this scale or a larger one that also leaves space for the states.
                // Otherwise, the states would disappear again as soon as larger figures fit beside the names.
                let since = (named..<all.count).reversed().first { index in
                    // Test the widest window in which the names alone would lead to this scale. In wider
                    // windows, a larger scale fits.
                    let larger = spares[..<index].max() ?? -.infinity
                    guard index == all.count - 1 || spares[index] >= 0 && spares[index] > larger else {
                        return false
                    }
                    return keepsStates(index, narrower: max(larger, 0))
                }
                let withStates = since.flatMap { since in
                    (named...since).first { index in (spares[index] >= 0 || index == all.count - 1) && keepsStates(index, narrower: 0) }
                }
                let index = withStates ?? named
                chosen = all[index]
                free = room(index, narrower: 0)
                hasFrontStates = withStates != nil
            }
            let shortest = chosen.shortestGaps.reduce(0, +)
            if free == nil {
                // Omit the tags that do not fit even at the smallest scale. The scale and the shortest
                // distances remain, so the columns do not move when such a tag returns in a wider window.
                tags = tags.filter { width in freeWidth(chosen, first: first, string: string, widestTag: width) >= shortest }
            }
            let coasterWidth = chosen.coasterSize.width
            let columnX = places(chosen, first: first, free: free ?? min(shortest, freeWidth(chosen, first: first, string: string, widestTag: nil)))
            self.floorY = floorY
            self.isRoomy = isRoomy
            self.hasFrontStates = hasFrontStates
            self.routeColumn = routeColumn
            self.rowPitch = chosen.rowPitch
            figureScale = chosen.scale
            emblemScale = Self.largestEmblemScale * share(chosen.scale)
            coasterSize = chosen.coasterSize
            coasterDepth = chosen.coasterDepth
            emblemHeights = chosen.emblemHeights
            emblemGap = chosen.emblemGap
            hiddenCables = chosen.hiddenCables
            self.columnX = columnX
            depth = chosen.depth
            tagsX = columnX[columnX.count - 1] + coasterWidth + tagsShift(chosen, string: string)
            tagsWidth = tags.max() ?? 0
        }

        /// The 8 latest layouts, the most recent last. Each frame of an animation requests the same layout
        /// again. The lock also protects `tagWidths`.
        private static let layoutsLock = NSLock()
        nonisolated(unsafe) private static var layouts: [(size: CGSize, shapes: [Shape], layout: Layout)] = []

        /// The measured widths of tags. While the user resizes the window, each size needs a new layout with
        /// the same texts.
        nonisolated(unsafe) private static var tagWidths: [TagText: CGFloat] = [:]

        /// The key of `tagWidths`.
        private struct TagText: Hashable {
            let title: String
            let detail: String?
            let isInline: Bool
        }

        /// The cached result of `Tag.width`. The states change with each diagnosis, so the cache is emptied
        /// when it contains 64 widths.
        private static func tagWidth(title: String, detail: String?, isInline: Bool = false) -> CGFloat {
            let text = TagText(title: title, detail: detail, isInline: isInline)
            if let width = layoutsLock.withLock({ tagWidths[text] }) {
                return width
            }
            let width = Tag.width(title: title, detail: detail, isInline: isInline)
            layoutsLock.withLock {
                if tagWidths.count >= 64 {
                    tagWidths.removeAll()
                }
                tagWidths[text] = width
            }
            return width
        }

        /// The properties of a token that affect the layout. If one is missing here, `of(_:in:)` returns an
        /// outdated layout.
        private struct Shape: Equatable {
            let column: Int
            let row: Int
            let figure: Figure
            let emblem: Figure?
            let isDown: Bool
            let isTarget: Bool
            let place: Place
            let name: String
            let state: String

            init(_ token: Token) {
                column = token.column
                row = token.row
                figure = token.figure
                emblem = token.emblem
                isDown = token.isDown
                isTarget = token.isTarget
                place = token.place
                name = token.name
                state = token.state
            }
        }

        /// Returns the cached layout, or creates it.
        static func of(_ tokens: [Token], in size: CGSize) -> Layout {
            let shapes = tokens.map(Shape.init)
            if let made = layoutsLock.withLock({ layouts.last { made in made.size == size && made.shapes == shapes } }) {
                return made.layout
            }
            let layout = Layout(tokens, in: size)
            layoutsLock.withLock {
                layouts = Array(layouts.suffix(7)) + [(size, shapes, layout)]
            }
            return layout
        }

        /// The distances between the columns. The remaining width goes first to `needs`, the additional
        /// distances for the tags below the floor, from left to right. Then the shortest distances grow until
        /// all are equal. The result changes continuously with `free`, so the columns do not jump while the
        /// user resizes the window.
        static func gaps(shortest: [CGFloat], needs: [CGFloat], free: CGFloat, longest: CGFloat) -> [CGFloat] {
            let total = shortest.reduce(0, +)
            guard free >= total, !shortest.isEmpty else {
                // If the width is insufficient, all distances shrink in proportion.
                return shortest.map { gap in gap * max(free, 0) / max(total, 1) }
            }
            var gaps = shortest
            var spare = free - total
            for (index, need) in zip(gaps.indices, needs) {
                let more = min(need, spare)
                gaps[index] += more
                spare -= more
            }
            var level = free / CGFloat(gaps.count)
            for _ in gaps {
                let kept = gaps.filter { gap in gap > level }
                guard kept.count < gaps.count else {
                    break
                }
                level = (free - kept.reduce(0, +)) / CGFloat(gaps.count - kept.count)
            }
            return gaps.map { gap in min(max(gap, level), longest) }
        }

        /// The x-coordinates of the tags below the floor. Each tag is centered below its coaster unless it
        /// would overlap another tag.
        static func frontStarts(widths: [CGFloat], middles: [CGFloat], in room: ClosedRange<CGFloat>) -> [CGFloat] {
            TagColumn.tops(
                asked: zip(widths, middles).map { width, middle in middle - width / 2 },
                heights: widths,
                in: room,
                gap: tagGap
            )
        }

        /// Whether tags of these widths fit side by side below their coasters without leaving `room`.
        static func hang(widths: [CGFloat], under middles: [CGFloat], in room: ClosedRange<CGFloat>) -> Bool {
            let starts = frontStarts(widths: widths, middles: middles, in: room)
            return zip(zip(widths, starts), middles).allSatisfy { placed, middle in
                let (width, start) = placed
                return start + knotInset <= middle && middle <= start + width - knotInset && start + width <= room.upperBound
            }
        }

        static func gap(from start: CGFloat, to end: CGFloat) -> ClosedRange<CGFloat> {
            let middle = (start + end) / 2
            return (middle - gapLength / 2)...(middle + gapLength / 2)
        }

        func depth(ofRow row: Int) -> ClosedRange<CGFloat> {
            let start = rowPitch * CGFloat(row)
            return start...(start + coasterDepth)
        }

        /// The depth of the middle of the coasters in a row, at which the cable of the row ends.
        func middleDepth(ofRow row: Int) -> CGFloat {
            rowPitch * CGFloat(row) + coasterDepth / 2
        }

        /// The front of the coaster of a token. `grown` scales its height during the entrance animation.
        func coaster(of token: Token, grown: Double = 1) -> CGRect {
            let height = coasterSize.height * grown
            return CGRect(x: columnX[token.column], y: floorY - height, width: coasterSize.width, height: height)
        }

        /// The right side of the coasters in the column before.
        func cableStart(ofColumn column: Int) -> CGFloat {
            columnX[column - 1] + coasterSize.width
        }

        /// The x-coordinate from which the cable before a column is visible. The coaster before it hides its
        /// start.
        func shownCableStart(ofColumn column: Int) -> CGFloat {
            cableStart(ofColumn: column) + Stage.lean.width * Self.cableWidth / 2 / -Stage.lean.height
        }

        /// The x-coordinate at which the cable of a column branches to its rows. The cables before and after
        /// the branch keep the length that their gaps need.
        func branchX(ofColumn column: Int) -> CGFloat {
            let end = columnX[column]
            let own = Self.rowCableRoom + (hiddenCables[column].max() ?? 0)
            let shared = column == routeColumn ? Self.gapRoom : Self.plainRoom
            return min(max(end - max(Self.branchRoom, own), cableStart(ofColumn: column) + shared), end - own)
        }

        /// The x-coordinate up to which the cable of a row is visible (`hiddenCables`).
        func shownCableEnd(ofRow row: Int, column: Int) -> CGFloat {
            columnX[column] - hiddenCables[column][row]
        }
    }
}
