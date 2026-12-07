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

enum MeetingTagFilter: Equatable, Identifiable {
    case all
    case untagged
    case tag(String)

    var id: String {
        switch self {
        case .all: return "*"
        case .untagged: return "-"
        case .tag(let name): return "#" + MeetingTags.key(name)
        }
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

    static func next(in options: [Self], after selection: Self?, step: Int) -> Self? {
        guard !options.isEmpty else { return nil }
        guard let selection, let index = options.firstIndex(of: selection) else {
            return step > 0 ? options.first : options.last
        }
        return options[(index + (step > 0 ? 1 : -1) + options.count) % options.count]
    }

    func meetings(in sessions: [Session], query: String) -> [Session] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if self == .all && query.isEmpty { return sessions }
        let key: String?
        if case .tag(let name) = self { key = MeetingTags.key(name) } else { key = nil }
        return sessions.filter { session in
            switch self {
            case .all: break
            case .untagged:
                if session.tags?.contains(where: { !MeetingTags.name($0).isEmpty }) == true { return false }
            case .tag:
                guard session.tags?.contains(where: { MeetingTags.key($0) == key }) == true else { return false }
            }
            if query.isEmpty || session.matchesTitle(query) { return true }
            let terms = TranscriptSearch.terms(query, notes: session.notes?.terms ?? [])
            return session.lines.contains { TranscriptSearch.matches($0, terms) }
        }
    }
}

struct MeetingTagCatalog {
    let labels: [String]
    private let counts: [String: Int]
    private let total: Int
    private let untagged: Int

    init(_ records: [[String]?]) {
        var names: [String: String] = [:]
        var counts: [String: Int] = [:]
        var untagged = 0
        for tags in records {
            let labels = MeetingTags.unique(tags ?? [])
            if labels.isEmpty { untagged += 1 }
            for label in labels {
                let key = MeetingTags.key(label)
                if names[key] == nil { names[key] = label }
                counts[key, default: 0] += 1
            }
        }
        labels = names.keys.sorted { a, b in
            let first = counts[a, default: 0], second = counts[b, default: 0]
            return first == second ? a < b : first > second
        }.compactMap { names[$0] }
        total = records.count
        self.counts = counts
        self.untagged = untagged
    }

    func count(for filter: MeetingTagFilter) -> Int {
        switch filter {
        case .all: return total
        case .untagged: return untagged
        case .tag(let name): return counts[MeetingTags.key(name), default: 0]
        }
    }

    func shortcuts(for active: MeetingTagFilter) -> [MeetingTagFilter] {
        var quick = labels.prefix(2).map(MeetingTagFilter.tag)
        if active != .all && !quick.contains(active) {
            if quick.count == 2 { quick.removeLast() }
            quick.append(active)
        }
        return [.all] + quick
    }

    func options(for active: MeetingTagFilter) -> [MeetingTagFilter] {
        var options = labels.map(MeetingTagFilter.tag)
        if case .tag = active, !options.contains(active) { options.append(active) }
        return options + [.untagged]
    }
}
