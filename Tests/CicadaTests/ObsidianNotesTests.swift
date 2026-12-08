import Foundation
import Testing
@testable import Cicada

struct ObsidianNotesTests {
    @Test func preservesPersonalTextAndOtherMeetings() throws {
        let intro = "\u{feff}# Release\r\n\r\nMy notes 📝\r\n"
        let a = ObsidianBlock(id: "a", markdown: "First")
        let b = ObsidianBlock(id: "b", markdown: "Second")
        let first = try a.merging(into: intro, previous: nil)
        let second = try b.merging(into: first + "\nPersonal footer\n", previous: nil)
        #expect(try a.merging(into: second, previous: a.digest) == second)
        let edited = ObsidianBlock(id: "a", markdown: "Revised")
        #expect(try edited.merging(into: second, previous: a.digest) == second.replacingOccurrences(of: "First", with: "Revised"))
        let external = second.replacingOccurrences(of: "First", with: "Hand edit")
        #expect(throws: ObsidianProblem.self) { try edited.merging(into: external, previous: a.digest) }
        #expect(throws: ObsidianProblem.self) { try edited.merging(into: intro, previous: a.digest) }
        #expect(throws: ObsidianProblem.self) { try edited.merging(into: first + first, previous: a.digest) }
    }

    @Test func newFileAndMovedNoteKeepTheirIdentity() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let disk = ObsidianFiles(index: root.appendingPathComponent("links.json"))
        let file = root.appendingPathComponent("First.md"), moved = root.appendingPathComponent("Moved.md")
        let a = ObsidianBlock(id: "A", markdown: "One")
        let preview = try await disk.preview(a, at: file, create: true)
        try Data("Keep\n".utf8).write(to: file)
        await #expect(throws: ObsidianProblem.self) { try await disk.connect(a, preview: preview, transcript: false) }
        let again = try await disk.preview(a, at: file, create: false)
        try Data("External edits\n".utf8).write(to: file)
        try await disk.connect(a, preview: again, transcript: false)
        try FileManager.default.moveItem(at: file, to: moved)
        try await disk.sync(ObsidianBlock(id: "A", markdown: "Two"))
        let value = try String(contentsOf: moved, encoding: .utf8)
        #expect(value.hasPrefix("External edits\n") && value.contains("Two"))
        #expect(!FileManager.default.fileExists(atPath: file.path))
        let b = ObsidianBlock(id: "B", markdown: "New note")
        let fresh = try await disk.preview(b, at: file, create: true)
        try await disk.connect(b, preview: fresh, transcript: true)
        #expect(try String(contentsOf: file, encoding: .utf8).contains("New note"))
    }

    @Test func onDiskReconnectAndConflicts() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("Journal.md"), index = root.appendingPathComponent("Links.json")
        let handwritten = "\u{feff}Handwritten\r\n"
        try Data(handwritten.utf8).write(to: file)
        let disk = ObsidianFiles(index: index)
        let block = ObsidianBlock(id: "meeting", markdown: "Original")
        let preview = try await disk.preview(block, at: file, create: false)
        try await disk.connect(block, preview: preview, transcript: false)
        let restart = ObsidianFiles(index: index)
        let next = ObsidianBlock(id: "meeting", markdown: "Updated")
        try await restart.sync(next)
        let stored = try String(contentsOf: file, encoding: .utf8)
        #expect(try Data(contentsOf: file).starts(with: Data(handwritten.utf8)) && stored.contains("Updated"))
        let changed = stored.replacingOccurrences(of: "Updated", with: "Mine")
        try Data(changed.utf8).write(to: file)
        await #expect(throws: ObsidianProblem.self) { try await restart.sync(next) }
        let conflict = try await restart.preview(next, at: file, create: false)
        #expect(conflict.existing?.contains("Mine") == true)
        try Data(changed.replacingOccurrences(of: "Mine", with: "Newer").utf8).write(to: file)
        await #expect(throws: ObsidianProblem.self) { try await restart.connect(next, preview: conflict, transcript: false) }
        try await restart.disconnect("meeting")
        #expect(try String(contentsOf: file, encoding: .utf8).contains("Newer"))
    }
}
