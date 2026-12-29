import Foundation

/// Reads the JSON documents of Deriba. wiki/json.md describes each document in the section of its command.
///
/// * A field in snake_case decodes into the property in camelCase: `signal_dbm` becomes `signalDbm`.
/// * Times are Unix seconds. A field that ends in `_unix_seconds` decodes into a `Date`, and its property
///   does not have this suffix: `window_start_unix_seconds` becomes `windowStart`.
/// * Unknown numbers are `null` and decode into `nil`.
/// * Unknown fields are ignored, so later versions of Deriba can add fields.
/// * Fields with a fixed set of values conform to `RetroValue`, which accepts unknown values.
enum RetroJSON {
    static func decode<Document: Decodable>(
        _ type: Document.Type,
        from data: Data,
        of command: RetroCommand
    ) throws -> Document {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        decoder.keyDecodingStrategy = .custom { codingPath in
            let key = codingPath[codingPath.count - 1]
            if key.intValue != nil {
                return key
            }
            return FieldKey(propertyName(ofField: key.stringValue))
        }
        do {
            return try decoder.decode(type, from: data)
        } catch let error as DecodingError {
            throw RetroFailure(sentence: sentence(for: error, of: command))
        }
    }

    static func propertyName(ofField field: String) -> String {
        var name = field[...]
        let unixSecondsSuffix = "_unix_seconds"
        if name.hasSuffix(unixSecondsSuffix) {
            name = name.dropLast(unixSecondsSuffix.count)
        }
        let words = name.split(separator: "_")
        guard let firstWord = words.first else {
            return field
        }
        var propertyName = String(firstWord)
        for word in words.dropFirst() {
            propertyName += word.prefix(1).uppercased() + word.dropFirst()
        }
        return propertyName
    }

    private static func sentence(for error: DecodingError, of command: RetroCommand) -> String {
        let detail: String
        switch error {
        case .keyNotFound(let key, _):
            detail = "the field \(key.stringValue) is missing"
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
            let path = context.codingPath.map(\.stringValue).joined(separator: ".")
            detail = path.isEmpty ? context.debugDescription : "the field \(path) has an unexpected value"
        @unknown default:
            detail = error.localizedDescription
        }
        return "The app could not read the output of `\(command)`: \(detail)."
    }

    private struct FieldKey: CodingKey {
        let stringValue: String
        let intValue: Int? = nil

        init(_ stringValue: String) {
            self.stringValue = stringValue
        }

        init?(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue: Int) {
            return nil
        }
    }
}

/// A field with a fixed set of values, such as `location` or `state`. Later versions of Deriba can add values.
/// An unknown value decodes as `unrecognized`, so the app can still read the rest of the document.
protocol RetroValue: RawRepresentable, Decodable, Hashable, Sendable where RawValue == String {
    static var unrecognized: Self { get }
}

extension RetroValue {
    init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: text) ?? Self.unrecognized
    }
}
