import Foundation

enum NoteRevisionProblem: LocalizedError {
    case changed, unchanged, invalidReply, missingService

    var errorDescription: String? {
        switch self {
        case .changed: return L("逐字稿、发言人或纪要已更改，请关闭后重新预览。")
        case .unchanged: return L("没有可应用的修改，请调整指令。")
        case .invalidReply: return L("服务没有返回可用的纪要，请重试。")
        case .missingService: return L("请先在设置中配置纪要服务。")
        }
    }
}

struct NoteEdit: Equatable {
    enum Target: Equatable {
        case summary
        case item(Int)
    }
    let session: String
    let target: Target
}

struct NotesEditHooks {
    let current: NoteEdit.Target?
    let open: (NoteEdit.Target?) -> Void
    let save: (NoteEdit.Target, String, String??) -> Void
}

extension MeetingNotes {
    func mappingText(_ transform: (String) -> String) -> MeetingNotes {
        func item(_ value: NoteItem) -> NoteItem {
            var value = value
            value.text = transform(value.text)
            value.owner = value.owner.map(transform)
            return value
        }
        var copy = self
        copy.title = title.map(transform)
        copy.summary = transform(summary)
        copy.topics = topics.map { topic in
            var topic = topic
            topic.title = transform(topic.title)
            topic.summary = transform(topic.summary)
            topic.points = topic.points.map(transform)
            if var fishbone = topic.fishbone {
                fishbone.question = transform(fishbone.question)
                fishbone.branches = fishbone.branches.map { branch in
                    var branch = branch
                    branch.label = transform(branch.label)
                    branch.detail = transform(branch.detail)
                    return branch
                }
                topic.fishbone = fishbone
            }
            return topic
        }
        copy.conclusions = conclusions.map(item)
        copy.todos = todos.map(item)
        copy.terms = terms.map { term in
            var term = term
            term.name = transform(term.name)
            term.note = transform(term.note)
            return term
        }
        return copy
    }

    func editing(_ target: NoteEdit.Target, text: String, owner: String?? = nil) -> MeetingNotes {
        var n = self
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        func apply(_ item: inout NoteItem) {
            item.text = text
            if let owner { item.owner = owner.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
        }
        switch target {
        case .summary:
            n.summary = text
        case .item(let i):
            let c = n.conclusions.count
            if i >= 0, i < c {
                if text.isEmpty { n.conclusions.remove(at: i) } else { apply(&n.conclusions[i]) }
            } else if i >= c, i - c < n.todos.count {
                if text.isEmpty { n.todos.remove(at: i - c) } else { apply(&n.todos[i - c]) }
            }
        }
        return n
    }
}

extension Session {
    func replacingNoteName(_ old: String, with new: String) -> Session? {
        let old = old.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !old.isEmpty, !new.isEmpty, old != new, let notes else { return nil }
        let word = #"[\p{Latin}\p{Greek}\p{Cyrillic}\p{M}\p{N}_]"#
        let first = String(old.prefix(1)).range(of: word, options: .regularExpression) != nil
        let last = String(old.suffix(1)).range(of: word, options: .regularExpression) != nil
        let literal: String
        if let number = SpeakerLabels.placeholderNumber(old) {
            literal = SpeakerLabels.placeholderPrefix + String(number)
        } else {
            literal = NSRegularExpression.escapedPattern(for: old)
        }
        let pattern = (first ? "(?<!\(word))" : "") + literal + (last ? "(?!\(word))" : "")
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let template = NSRegularExpression.escapedTemplate(for: new)
        let revised = notes.mappingText { text in
            regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
        }
        guard revised != notes else { return nil }
        var copy = self
        copy.notes = revised
        copy.noteDetails = noteDetails?.map { batch in
            guard notes.contains(batch.anchor),
                  let position = revised.detailPositions.first(where: { revised.entry($0)?.0 == batch.anchor.id }),
                  let (_, text, owner, time) = revised.entry(position) else { return batch }
            var batch = batch
            batch.anchor = NoteAnchor(id: batch.anchor.id, text: text, owner: owner, time: time)
            return batch
        }
        return copy
    }
}

#if !CICADA_IOS
extension AppModel {
    func canEditNotes(_ s: Session) -> Bool {
        s.id != store.liveID && importer.status(of: s) == nil && !(s.notes?.isEmpty ?? true)
    }

    func editHooks(_ s: Session) -> NotesEditHooks? {
        guard canEditNotes(s) else { return nil }
        return NotesEditHooks(
            current: noteEdit?.session == s.id ? noteEdit?.target : nil,
            open: { [weak self] t in self?.noteEdit = t.map { NoteEdit(session: s.id, target: $0) } },
            save: { [weak self] t, text, owner in self?.saveNote(s.id, t, text: text, owner: owner) })
    }

    func saveNote(_ id: String, _ target: NoteEdit.Target, text: String, owner: String?? = nil) {
        guard let notes = store.session(id)?.notes else { return }
        saveEditedNotes(notes.editing(target, text: text, owner: owner), session: id)
        noteEdit = nil
        debugLog("notes edit: saved \(target) in \(id)")
    }
}
#endif
