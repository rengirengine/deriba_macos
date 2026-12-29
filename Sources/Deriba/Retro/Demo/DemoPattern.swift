import Foundation

/// An alert pattern in the demonstration. This type reads, explains and tests patterns with the texts of
/// Deriba, so the sheet for alert rules does not need the deriba program. RealRetroTests compares both
/// implementations.
struct DemoPattern {
    private enum Element: Equatable {
        /// `==S`: the pattern must cover all minutes since the measurements began.
        case start
        /// `*12*`: up to 12 minutes with any value.
        case upTo(Int)
        /// A condition such as `>10%`. `number` is nil for `==U` and `!=U`, which test for an unknown value.
        case comparison(sign: String, number: Double?)

        var isComparison: Bool {
            if case .comparison = self { true } else { false }
        }
    }

    struct Problem: Error {
        let sentence: String
    }

    private let type: AlertType
    private let elements: [Element]
    /// Longer signs come first. Otherwise, `<=5` would be read as `<` followed by `=5`.
    private static let signs = ["==", "!=", "<=", ">=", "<", ">"]

    init(_ text: String, type: AlertType) throws(Problem) {
        self.type = type
        let example = type == .loss ? ">10%" : ">100"
        if Self.trimmed(text).isEmpty {
            throw Problem(sentence: "The pattern is empty. Write a condition such as \(example)")
        }
        var elements: [Element] = []
        for (index, part) in text.split(separator: ",", omittingEmptySubsequences: false).map(Self.trimmed).enumerated() {
            if part.isEmpty {
                throw Problem(sentence: "Element \(index + 1) of the pattern \"\(text)\" is empty. Remove the superfluous comma")
            }
            let element = try Self.element(part, type: type, example: example)
            if element == .start, index > 0 {
                throw Problem(sentence: "==S, which stands for the beginning of the measurements, must be the first element of the pattern")
            }
            elements.append(element)
        }
        if !elements.contains(where: \.isComparison) {
            throw Problem(sentence: "The pattern \"\(text)\" requires at least one condition such as \(example)")
        }
        self.elements = elements
    }

    static func trimmed(_ text: some StringProtocol) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func element(_ part: String, type: AlertType, example: String) throws(Problem) -> Element {
        if part.count >= 3, part.hasPrefix("*"), part.hasSuffix("*") {
            guard let number = Int(part.dropFirst().dropLast()), (1...10_000).contains(number) else {
                throw Problem(sentence: "The wildcard \"\(part)\" is not valid. Write a number of minutes from 1 to 10000 between the asterisks, as in *12*")
            }
            return .upTo(number)
        }
        func wrong(_ advice: String) -> Problem {
            Problem(sentence: "The pattern element \"\(part)\" is not valid. \(advice)")
        }
        guard let sign = signs.first(where: { sign in part.hasPrefix(sign) }) else {
            throw wrong("Write a condition such as \(example), a wildcard such as *12* for up to 12 minutes with any value, "
                + "or ==S for the beginning of the measurements")
        }
        let operand = trimmed(part.dropFirst(sign.count))
        if operand == "S" {
            guard sign == "==" else {
                throw wrong("Write ==S for the beginning of the measurements")
            }
            return .start
        }
        if operand == "U" {
            guard sign == "==" || sign == "!=" else {
                throw wrong("Write ==U or !=U, because U stands for an unknown value")
            }
            return .comparison(sign: sign, number: nil)
        }
        let hasPercentSign = operand.hasSuffix("%")
        let digits = hasPercentSign ? String(operand.dropLast()) : operand
        guard let number = Double(digits), number.isFinite else {
            throw wrong("Write a number after \(sign), as in \(example)")
        }
        if type == .loss, !hasPercentSign {
            throw Problem(sentence: "The pattern element \"\(part)\" requires a percent sign, because it refers to the packet loss. Write \(sign)\(digits)%")
        }
        if type == .rtt, hasPercentSign {
            throw Problem(sentence: "The pattern element \"\(part)\" must not have a percent sign, because it refers to a round-trip time in milliseconds. "
                + "Write \(sign)\(digits)")
        }
        return .comparison(sign: sign, number: number)
    }

    // MARK: The explanation

    /// Consecutive equal conditions become one phrase with a count.
    var explanation: String {
        if type == .loss, elements.contains(.comparison(sign: "==", number: nil)) {
            return "The pattern never matches, because Deriba does not evaluate minutes with an unknown packet loss."
        }
        let beginsWithMeasurements = elements.first == .start
        var runs: [(element: Element, count: Int)] = []
        for element in elements where element != .start {
            if element.isComparison, runs.last?.element == element {
                runs[runs.count - 1].count += 1
            } else {
                runs.append((element, 1))
            }
        }
        if runs.count == 1, case .comparison(let sign, let number) = runs[0].element {
            let minutes = switch (beginsWithMeasurements, runs[0].count) {
            case (false, 1): "the latest minute"
            case (false, let count): "all of the latest \(count) minutes"
            case (true, 1): "the first minute of the measurements"
            case (true, let count): "all of the first \(count) minutes of the measurements"
            }
            return "The pattern matches if \(condition(sign, number)) in \(minutes)."
        }
        let minutes = beginsWithMeasurements ? "all minutes since the beginning of the measurements" : "the latest minutes"
        let phrases = runs.map { run in describe(run.element, count: run.count) }
        let list = [phrases.dropLast().joined(separator: ", "), phrases.last ?? ""].joined(separator: " and ")
        return "The pattern matches if \(minutes) are, in chronological order, \(list)."
    }

    /// For example "3 minutes with a packet loss higher than 5%".
    private func describe(_ element: Element, count: Int) -> String {
        let minutes = count == 1 ? "a minute" : "\(count) minutes"
        switch element {
        case .start: return ""
        case .upTo(let most): return "up to \(most) \(most == 1 ? "minute" : "minutes") with any value"
        case .comparison(let sign, nil):
            return type == .loss ? "\(minutes) with a known packet loss" : "\(minutes) in which \(condition(sign, nil))"
        case .comparison(let sign, let number?):
            return "\(minutes) with a \(quantity) \(["<", ">", "!="].contains(sign) ? "" : "of ")\(comparison(sign, number))"
        }
    }

    /// For example "the packet loss is higher than 5%".
    private func condition(_ sign: String, _ number: Double?) -> String {
        guard let number else {
            return type == .loss ? "the packet loss is known"
                : sign == "==" ? "all pings were lost" : "the target responded to at least one ping"
        }
        return "the \(quantity) is \(comparison(sign, number))"
    }

    private var quantity: String { type == .loss ? "packet loss" : "median round-trip time" }

    /// For example "higher than 5%" or "at least 100 ms".
    private func comparison(_ sign: String, _ number: Double) -> String {
        let threshold = number.formatted(.number.grouping(.never).precision(.fractionLength(0...12)).locale(Locale(identifier: "en_US_POSIX")))
            + (type == .loss ? "%" : " ms")
        return switch sign {
        case "==": "exactly \(threshold)"
        case "!=": "different from \(threshold)"
        case "<": "\(type == .loss ? "lower" : "shorter") than \(threshold)"
        case ">": "\(type == .loss ? "higher" : "longer") than \(threshold)"
        case "<=": "at most \(threshold)"
        default: "at least \(threshold)"
        }
    }

    // MARK: The match

    /// `history` contains one value per minute, oldest first, and nil for unknown values. `isWhole` is true
    /// if it begins with the first measured minute.
    func matches(_ history: [Double?], isWhole: Bool) -> Bool {
        if elements.first == .start {
            return isWhole && matches(elements.dropFirst(), history[...])
        }
        // The pattern has to match the latest minutes. Any values can precede them.
        return history.indices.contains { start in matches(elements[...], history[start...]) }
    }

    private func matches(_ elements: ArraySlice<Element>, _ history: ArraySlice<Double?>) -> Bool {
        guard let element = elements.first else {
            return history.isEmpty
        }
        let rest = elements.dropFirst()
        switch element {
        case .start:
            return false
        case .upTo(let count):
            return (0...min(count, history.count)).contains { skipped in matches(rest, history.dropFirst(skipped)) }
        case .comparison(let sign, let number):
            guard let value = history.first, accepts(value, sign: sign, number: number) else {
                return false
            }
            return matches(rest, history.dropFirst())
        }
    }

    /// An unknown value matches only `==U`.
    private func accepts(_ value: Double?, sign: String, number: Double?) -> Bool {
        guard let number else {
            return (value == nil) == (sign == "==")
        }
        guard let value else {
            return false
        }
        switch sign {
        case "<": return value < number
        case ">": return value > number
        case "<=": return value <= number
        case ">=": return value >= number
        case "==": return value == number
        default: return value != number
        }
    }
}
