import Foundation

enum MeetingTags {
    static func name(_ text: String) -> String {
        text.precomposedStringWithCompatibilityMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func key(_ name: String) -> String {
        self.name(name).folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    }

    static func unique(_ names: [String], existing: [String] = []) -> [String] {
        var known: [String: String] = [:]
        for label in existing {
            let id = key(label)
            if known[id] == nil { known[id] = name(label) }
        }
        var seen = Set<String>()
        return names.compactMap { label in
            let id = key(label)
            guard !id.isEmpty, seen.insert(id).inserted else { return nil }
            return known[id] ?? name(label)
        }
    }
}
