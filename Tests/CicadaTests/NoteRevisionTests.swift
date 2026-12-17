import Foundation
import Testing
@testable import Cicada

@MainActor @Suite struct NoteRevisionTests {
    @Test func targetedChangesPreserveEvidenceAndOriginal() throws {
        let id = UUID()
        let original = MeetingNotes(summary: "Original", topics: [
            NoteTopic(start: 4, title: "Plan", summary: "", points: ["Next week"], pointTimes: [5])
        ], todos: [NoteItem(text: "Review", support: 2, t: 6, entryID: id)], covered: 12, final: true)
        let rewrite = NoteRewrite(original)
        #expect(rewrite.values["topic.0.point.0"] == "Next week")
        let draft = try rewrite.applying(#"{"changes":[{"field":"topic.0.point.0","text":"Friday"},{"field":"todo.0.owner","text":"Ann"}]}"#)
        var expected = original
        expected.topics[0].points[0] = "Friday"
        expected.todos[0].owner = "Ann"
        #expect(draft == expected)
        #expect(rewrite.original == original)
    }

    @Test func rejectInvalidOrUnchangedRewrites() {
        let rewrite = NoteRewrite(MeetingNotes(summary: "Original"))
        for raw in [
            "bad", #"{"changes":[]}"#, #"{"changes":[{"field":"summary","text":"Original"}]}"#,
            #"{"changes":[{"field":"summary","text":" "}]}"#,
            #"{"changes":[{"field":"summary","text":"A"},{"field":"summary","text":"B"}]}"#,
            #"{"changes":[{"field":"summary","text":"A"},{"field":"covered","text":"0"}]}"#
        ] {
            #expect(throws: NoteRevisionProblem.self) { try rewrite.applying(raw) }
        }
    }

    @Test func replacingSpeakerOneKeepsSpeakerTenIntact() {
        let original = MeetingNotes(summary: "说话人1约了说话人10。Speaker 1 called Speaker 10.")
        let named = SpeakerLabels.named(original, [1: "Ann"])
        #expect(named.summary == "Ann约了说话人10。Ann called Speaker 10.")
    }

    @Test func nameOnlyChangesNotesAndKeepsVerbatimEvidenceAndEntryIDs() throws {
        var s = try FolderExportTests.session()
        let ref = NoteDetailsTests.line("r", 4, "Ann approved this.")
        s.lines = [ref]
        var notes = MeetingNotes(title: "Ann's meeting", summary: "由Ann负责，Anna旁听。")
        notes.todos = [NoteItem(text: "Ann to deliver", owner: "Ann", support: 1, t: 4)]
        notes.terms = [NoteTerm(name: "Ann", note: "Ann is the lead", heard: ["Ann"])]
        let identified = notes.identify(.todo(0))
        let anchor = try #require(identified)
        let detail = NoteDetail(text: "Ann approved this.", lineID: "r", time: 4, quote: "Ann approved this.")
        s.noteDetails = [NoteDetailBatch(anchor: anchor, details: [detail])]
        s.notes = notes
        let draft = try #require(s.replacingNoteName("Ann", with: "Alex $1"))
        #expect(draft.notes?.summary == "由Alex $1负责，Anna旁听。")
        #expect(draft.notes?.title == "Alex $1's meeting")
        #expect(draft.notes?.todos.first?.owner == "Alex $1")
        #expect(draft.notes?.terms.first?.heard == ["Ann"])
        #expect(draft.notes?.terms.first?.note == "Alex $1 is the lead")
        #expect(draft.notes?.todos.first?.entryID == anchor.id)
        #expect(draft.pendingNoteDetails.isEmpty && draft.noteDetails?.first?.details == [detail])
        #expect(draft.lines == s.lines && s.notes == notes)
        #expect(s.replacingNoteName("Jo", with: "Alex") == nil)
        #expect(s.replacingNoteName("Ann", with: " Ann ") == nil)
    }

    @Test func namingThemCanCorrectJustOneLineOrTheIdentifiedVoice() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionStore(root: root)
        let id = store.begin().id
        for (index, voice) in [nil, nil, 3, 3, 3].enumerated() {
            var line = NoteDetailsTests.line("l\(index)", Double(index), "First-hand evidence")
            line.speaker = "them"
            line.voice = voice
            store.append(line)
        }
        store.end()
        try store.nameSpeaker(id, lineID: "l0", name: "南总", entireVoice: true)
        try store.nameSpeaker(id, lineID: "l2", name: "Mia", entireVoice: true)
        try store.nameSpeaker(id, lineID: "l3", name: "Anna", entireVoice: false)
        let s = try #require(SessionStore(root: root).session(id))
        #expect(s.lines.map { SpeakerLabels.manualName($0, in: s) } == ["南总", nil, "Mia", "Anna", "Mia"])
        #expect(s.lines.allSatisfy { $0.src == "First-hand evidence" })
    }

    @Test func savingARevisionChecksTheSourceAndKeepsUnrelatedMetadata() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionStore(root: root)
        let id = store.begin().id
        store.append(NoteDetailsTests.line("r", 1, "The release is ready"))
        store.setNotes(id, MeetingNotes(summary: "Ann approved"))
        store.end()
        let original = try #require(store.session(id))
        let draft = try #require(original.replacingNoteName("Ann", with: "Elena"))
        store.setVoiceName(id, voice: 7, "Someone else")
        #expect(throws: (any Error).self) { try store.applyNotesRevision(draft, basedOn: original) }
        #expect(store.session(id)?.notes?.summary == "Ann approved")
        let current = try #require(store.session(id))
        store.rename(id, to: "My meeting")
        try store.applyNotesRevision(draft, basedOn: current)
        let saved = try #require(SessionStore(root: root).session(id))
        #expect(saved.title == "My meeting" && saved.notes?.summary == "Elena approved")
        #expect(saved.voiceNames?["7"] == "Someone else")
        #expect(throws: (any Error).self) { try store.applyNotesRevision(draft, basedOn: current) }
    }
}
