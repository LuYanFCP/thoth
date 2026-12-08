import CryptoKit
import Foundation

enum ObsidianProblem: LocalizedError {
    case changed, boundaries, missing, format, pending, index, outdated

    var errorDescription: String? {
        switch self {
        case .changed: return L("笔记中的会议片段已更改，请对照预览后再更新。")
        case .boundaries: return L("无法确定会议片段的范围，请修复标记或选择另一篇笔记。")
        case .missing: return L("找不到关联笔记，请重新选择。")
        case .format: return L("请选择 UTF-8 编码的 Markdown 笔记。")
        case .pending: return L("请先核对纪要中待确认的细节。")
        case .index: return L("无法读取本机的笔记关联。")
        case .outdated: return L("会议或笔记已更改，请刷新预览。")
        }
    }
}

struct ObsidianBlock {
    let id: String
    let markdown: String

    static func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private var key: String { Self.hash(id) }
    private var content: String {
        let body = markdown.replacingOccurrences(of: "<!-- thoth:meeting:", with: "&lt;!-- thoth:meeting:")
        return "<!-- thoth:meeting:\(key):start -->\n\(body)\n<!-- thoth:meeting:\(key):end -->"
    }
    var digest: String { Self.hash(content) }

    private static let marks = try! NSRegularExpression(pattern: #"(?m)^<!-- thoth:meeting:([0-9a-f]{64}):(start|end) -->(?=\r?$)"#)

    func range(in file: String) throws -> Range<String.Index>? {
        var opened: (String, String.Index)?
        var result: Range<String.Index>?
        for match in Self.marks.matches(in: file, range: NSRange(file.startIndex..., in: file)) {
            guard let whole = Range(match.range, in: file), let keyRange = Range(match.range(at: 1), in: file),
                  let side = Range(match.range(at: 2), in: file) else { throw ObsidianProblem.boundaries }
            let found = String(file[keyRange])
            if file[side] == "start" {
                guard opened == nil else { throw ObsidianProblem.boundaries }
                opened = (found, whole.lowerBound)
            } else {
                guard let (startKey, startIndex) = opened, startKey == found else { throw ObsidianProblem.boundaries }
                if found == key {
                    guard result == nil else { throw ObsidianProblem.boundaries }
                    result = startIndex..<whole.upperBound
                }
                opened = nil
            }
        }
        guard opened == nil else { throw ObsidianProblem.boundaries }
        return result
    }

    func merging(into file: String, previous: String?) throws -> String {
        guard let range = try range(in: file) else {
            guard previous == nil else { throw ObsidianProblem.boundaries }
            let separator = file.isEmpty ? "" : (file.hasSuffix("\n") || file.hasSuffix("\r\n") ? "\n" : "\n\n")
            return file + separator + content + "\n"
        }
        let existing = Self.hash(String(file[range]))
        if existing == digest { return file }
        guard existing == previous else { throw ObsidianProblem.changed }
        return file.replacingCharacters(in: range, with: content)
    }

    static func meeting(_ s: Session, transcript: Bool) -> Self {
        var heading = "## \(s.displayTitle)\n\n\(TranscriptExport.header(s))"
        if let tags = s.tags, !tags.isEmpty { heading += "\n\n" + tags.joined(separator: " · ") }
        return Self(id: s.id, markdown: heading + "\n\n" + TranscriptExport.notesMarkdown(s.notes, details: s.noteDetails ?? [], headingLevel: 3) +
                    (transcript ? "### \(L("文字记录"))\n\n" + TranscriptExport.transcriptMarkdown(s) : ""))
    }
}

actor ObsidianFiles {
    struct Link: Codable {
        var path: String
        var bookmark: Data
        var digest: String
        var transcript: Bool
    }
    struct Preview {
        let url: URL
        let creating: Bool
        let meeting: String
        let proposed: String
        let markdown: String
        let existing: String?
        let seenDigest: String?
        let conflict: Bool
        let missingMarker: Bool
    }

    private let index: URL
    init(index: URL) { self.index = index }

    func links() throws -> [String: Link] {
        guard FileManager.default.fileExists(atPath: index.path) else { return [:] }
        do { return try JSONDecoder().decode([String: Link].self, from: Data(contentsOf: index)) }
        catch { throw ObsidianProblem.index }
    }

    private func persist(_ links: [String: Link]) throws {
        try FileManager.default.createDirectory(at: index.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(links).write(to: index, options: .atomic)
    }

    func disconnect(_ id: String) throws {
        var current = try links()
        guard current.removeValue(forKey: id) != nil else { return }
        try persist(current)
    }

    private func resolve(_ link: Link) throws -> (url: URL, stale: Bool) {
        var stale = false
        let quiet: URL.BookmarkResolutionOptions = [.withoutUI, .withoutMounting]
        let url = (try? URL(resolvingBookmarkData: link.bookmark, options: quiet.union(.withSecurityScope),
                            relativeTo: nil, bookmarkDataIsStale: &stale)) ??
            (try? URL(resolvingBookmarkData: link.bookmark, options: quiet, relativeTo: nil, bookmarkDataIsStale: &stale))
        guard let url else { throw ObsidianProblem.missing }
        return (url, stale)
    }

    func location(_ link: Link) throws -> URL { try resolve(link).url }

    private func read(_ url: URL, create: Bool) throws -> String {
        guard url.isFileURL, url.pathExtension.lowercased() == "md" else { throw ObsidianProblem.format }
        if !FileManager.default.fileExists(atPath: url.path) {
            guard create else { throw ObsidianProblem.missing }
            return ""
        }
        let type = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard type.isRegularFile == true, type.isSymbolicLink != true else { throw ObsidianProblem.format }
        let bytes = try Data(contentsOf: url)
        let text = String(decoding: bytes, as: UTF8.self)
        guard text.utf8.elementsEqual(bytes) else { throw ObsidianProblem.format }
        return text
    }

    func preview(_ block: ObsidianBlock, at url: URL, create: Bool) throws -> Preview {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let new = create && !FileManager.default.fileExists(atPath: url.path)
        let file = try read(url, create: create)
        let existing = try block.range(in: file).map { String(file[$0]) }
        let link = try links()[block.id]
        let same = link.map { (try? location($0).standardizedFileURL) == url.standardizedFileURL || $0.path == url.path } ?? false
        let digest = existing.map(ObsidianBlock.hash)
        return Preview(url: url, creating: new, meeting: block.id, proposed: block.digest, markdown: block.markdown, existing: existing,
                       seenDigest: digest, conflict: digest != nil && digest != block.digest && (!same || digest != link?.digest),
                       missingMarker: same && existing == nil)
    }

    func connect(_ block: ObsidianBlock, preview: Preview, transcript: Bool) throws {
        guard preview.meeting == block.id, preview.proposed == block.digest else { throw ObsidianProblem.outdated }
        var current = try links()
        current[block.id] = try write(block, at: preview.url, previous: preview.seenDigest,
                                      transcript: transcript, preview: preview)
        try persist(current)
    }

    func sync(_ block: ObsidianBlock) throws {
        var current = try links()
        guard let link = current[block.id] else { return }
        let (url, stale) = try resolve(link)
        let next = try write(block, at: url, previous: link.digest, transcript: link.transcript, preview: nil)
        if stale || next.path != link.path || next.digest != link.digest {
            current[block.id] = next
            try persist(current)
        }
    }

    private func write(_ block: ObsidianBlock, at url: URL, previous: String?, transcript: Bool, preview: Preview?) throws -> Link {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var outer: NSError?
        var result: Result<Link, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &outer) { dest in
            result = Result {
                let exists = FileManager.default.fileExists(atPath: dest.path)
                if let preview, preview.creating == exists { throw ObsidianProblem.outdated }
                let file = try self.read(dest, create: preview?.creating == true)
                if let preview {
                    let found = try block.range(in: file).map { ObsidianBlock.hash(String(file[$0])) }
                    guard found == preview.seenDigest else { throw ObsidianProblem.changed }
                }
                let next = try block.merging(into: file, previous: previous)
                if next.utf8.elementsEqual(file.utf8) == false {
                    if exists, !(try self.read(dest, create: false)).utf8.elementsEqual(file.utf8) { throw ObsidianProblem.outdated }
                    try Data(next.utf8).write(to: dest, options: exists ? .atomic : .withoutOverwriting)
                }
                let bookmark = try (try? dest.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)) ??
                    dest.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
                return Link(path: dest.path, bookmark: bookmark, digest: block.digest, transcript: transcript)
            }
        }
        if let error = outer { throw error }
        guard let result else { throw ObsidianProblem.missing }
        return try result.get()
    }
}
