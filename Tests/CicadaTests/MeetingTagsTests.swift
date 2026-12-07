import Foundation
import Testing
@testable import Cicada

@MainActor @Suite struct MeetingTagsTests {
    @Test func tagsSurviveReloadAndRecordEdits() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("legacy")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("session.json")
        let legacy = #"{"id":"legacy","title":"Design","startedAt":"2025-01-01T10:00:00Z","lines":[],"hasAudio":false}"#
        try Data(legacy.utf8).write(to: file)
        let store = SessionStore(root: root)
        let other = store.beginImport(file: URL(fileURLWithPath: "/example.m4a"), recordedAt: Date(), duration: 60)
        #expect(store.session("legacy")?.tags == nil)
        store.setTags(["  Project   A ", "ｐＲＯＪＥＣＴ　Ａ", "待跟进", "  "], for: "legacy")
        store.setTags(["project a"], for: other.id)
        store.rename("legacy", to: "Renamed")
        store.setNotes("legacy", MeetingNotes(summary: "Updated"))
        let reopened = SessionStore(root: root)
        #expect(reopened.session("legacy")?.tags == ["Project A", "待跟进"])
        #expect(reopened.session(other.id)?.tags == ["Project A"])
        reopened.setTags([], for: "legacy")
        let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        #expect(object["tags"] == nil)
        #expect(SessionStore(root: root).session(other.id)?.tags == ["Project A"])
    }
}
