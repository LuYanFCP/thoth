import Foundation
import Testing
@testable import Cicada

struct NoteDetailsTests {
    static func line(_ id: String, _ time: Double, _ text: String) -> TranscriptLine {
        TranscriptLine(id: id, t: time, speaker: "room", src: text, srcLang: "en", dstLang: "zh")
    }

    @Test func acceptsOnlyOfferedVerbatimEvidence() throws {
        let line = Self.line("payment", 407, "Roll back after ten minutes.")
        let evidence = NoteEvidence(line: line)
        let raw = #"{"details":[{"text":"Roll back after ten minutes.","source":1,"quote":"ten minutes"},{"text":"Invented","source":2,"quote":"ten minutes"},{"text":"Other","source":1,"quote":"two hours"},{"text":"Alice approved $9000 for Friday.","source":1,"quote":"ten minutes"}]}"#
        let points = try NoteRefinement.parse(raw, evidence: [evidence])
        #expect(points.count == 1)
        #expect(points.first?.lineID == line.id)
        #expect(points.first?.time == 407)
        let corrected = Self.line("payment", 407, "Do not roll back after ten minutes.")
        #expect(points.first?.matches(corrected) == false)
        #expect(try NoteRefinement.parse(#"{"details":[]}"#, evidence: [evidence]).isEmpty)
        #expect(throws: (any Error).self) { try NoteRefinement.parse("invalid", evidence: [evidence]) }
    }

    @Test func stableTargetSurvivesReorderButRejectsEditsAndRegeneration() throws {
        var s = try FolderExportTests.session()
        s.lines = [Self.line("ref", 10, "Keep the original.")]
        var notes = MeetingNotes(summary: "Overview", conclusions: [
            NoteItem(text: "A", support: 1, t: 1), NoteItem(text: "B", support: 1, t: 10)])
        let identified = notes.identify(.conclusion(1))
        let anchor = try #require(identified)
        notes.conclusions.swapAt(0, 1)
        s.notes = notes
        let point = NoteDetail(text: "Keep it", lineID: "ref", time: 10, quote: "original")
        #expect(s.accepts(anchor, details: [point]))
        s.noteDetails = [NoteDetailBatch(anchor: anchor, details: [point])]
        #expect(s.pendingNoteDetails.isEmpty)
        s.notes?.conclusions[0].text = "Changed"
        #expect(!s.accepts(anchor, details: [point]))
        #expect(s.pendingNoteDetails.count == 1)
        s.notes = MeetingNotes(summary: "New", conclusions: [NoteItem(text: "B", support: 1, t: 10)])
        #expect(!s.accepts(anchor, details: [point]))
        s.notes = notes
        s.lines[0].src = "Different evidence"
        #expect(s.pendingNoteDetails.count == 1)
    }

    @MainActor @Test func failedRecordSaveDoesNotPublishAnAcceptedDetail() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionStore(root: root)
        let s = store.begin()
        store.append(Self.line("ref", 10, "Original evidence"))
        store.setNotes(s.id, MeetingNotes(summary: "Decision"))
        store.end()
        let snapshot = try #require(store.session(s.id)?.notes)
        let anchor = try store.identifyNote(s.id, position: .summary, snapshot: snapshot)
        let record = store.folder(s.id).appendingPathComponent("session.json")
        try FileManager.default.removeItem(at: record)
        try FileManager.default.createDirectory(at: record, withIntermediateDirectories: false)
        var saves = 0
        store.onSave = { _ in saves += 1 }
        let point = NoteDetail(text: "Detail", lineID: "ref", time: 10, quote: "evidence")
        #expect(throws: (any Error).self) { try store.adoptDetails(s.id, anchor: anchor, details: [point]) }
        #expect(store.session(s.id)?.noteDetails == nil)
        #expect(saves == 0)
    }

    @Test func summaryWithoutKeywordMatchesUsesBoundedMeetingEvidence() throws {
        var s = try FolderExportTests.session()
        s.lines = (0..<100).map { Self.line("line\($0)", Double($0), "First-hand testimony \($0)") }
        var notes = MeetingNotes(summary: "审核事项")
        let selected = notes.identify(.summary)
        let anchor = try #require(selected)
        s.notes = notes
        let evidence = NoteRefinement.evidence(s, anchor: anchor, question: "决策依据")
        #expect(!evidence.isEmpty && evidence.count <= 18)
        #expect(evidence.first?.line.id == "line0")
        #expect(evidence.last?.line.id == "line99")
    }

    @MainActor @Test func commandsSurviveRestartAndCanBeEdited() throws {
        let suite = "Thoth.NoteCommands.Tests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = NoteCommands(defaults: defaults)
        let command = try library.save(id: nil, name: " Follow up ", prompt: " Who owns it? ")
        #expect(throws: NoteDetailProblem.self) { try library.save(id: nil, name: "follow up", prompt: "Other") }
        let reopened = NoteCommands(defaults: defaults)
        #expect(reopened.items.first?.prompt == "Who owns it?")
        _ = try reopened.save(id: command.id, name: "Owner", prompt: "Who?")
        #expect(NoteCommands(defaults: defaults).items.first?.name == "Owner")
        reopened.remove(command.id)
        #expect(NoteCommands(defaults: defaults).items.isEmpty)
    }
}
