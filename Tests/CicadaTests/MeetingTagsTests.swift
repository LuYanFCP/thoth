import Foundation
import Testing
@testable import Cicada

@MainActor @Suite struct MeetingTagsTests {
    private func record(_ id: String, _ tags: [String]?) -> Session {
        Session(id: id, title: id, startedAt: Date(), lines: [], hasAudio: false, tags: tags)
    }

    @Test func shortcutsCountMeetingsAndKeepTheActiveChoiceVisible() {
        let tags = [["Alpha", "ALPHA", "Beta"], ["Beta", "Alpha"], ["Gamma"], [" "], nil]
        let catalog = MeetingTagCatalog(tags)
        #expect(catalog.count(for: .tag("alpha")) == 2)
        #expect(catalog.count(for: .untagged) == 2)
        #expect(catalog.shortcuts(for: .all) == [.all, .tag("Alpha"), .tag("Beta")])
        #expect(catalog.shortcuts(for: .tag("Gamma")) == [.all, .tag("Alpha"), .tag("Gamma")])
        #expect(catalog.shortcuts(for: .untagged) == [.all, .tag("Alpha"), .untagged])
        #expect(catalog.shortcuts(for: .tag("Removed")) == [.all, .tag("Alpha"), .tag("Removed")])
        #expect(catalog.count(for: .tag("Removed")) == 0)
        #expect(catalog.options(for: .tag("Removed")).contains(.tag("Removed")))
    }

    @Test func tagAndKeywordMustMatchTheSameMeeting() {
        var renamed = record("Launch checklist", ["Project A", "Follow up"])
        renamed.calendarTitle = "Release readiness"
        renamed.lines = [TranscriptLine(id: "a", t: 1, speaker: "them", src: "Address the delay", dst: "处理延期", srcLang: "en", dstLang: "zh")]
        let records = [record("Release readiness", nil), renamed, record("Other", ["Project B"])]
        let filter = MeetingTagFilter.tag("ＰＲＯＪＥＣＴ　Ａ")
        for query in ["launch", "readiness", "delay", "延期"] {
            #expect(filter.meetings(in: records, query: query).map(\.id) == [renamed.id])
        }
        #expect(MeetingTagFilter.untagged.meetings(in: records, query: "").map(\.id) == ["Release readiness"])
        #expect(MeetingTagFilter.tag("Project B").meetings(in: records, query: "delay").isEmpty)
        #expect(MeetingTagFilter.all.meetings(in: records, query: "").map(\.id) == records.map(\.id))
    }

    @Test func keyboardNavigationWrapsThroughOnlyTheVisibleTags() {
        let options: [MeetingTagFilter] = [.tag("A"), .tag("B"), .untagged]
        #expect(MeetingTagFilter.next(in: options, after: nil, step: 1) == .tag("A"))
        #expect(MeetingTagFilter.next(in: options, after: nil, step: -1) == .untagged)
        #expect(MeetingTagFilter.next(in: options, after: .untagged, step: 1) == .tag("A"))
        #expect(MeetingTagFilter.next(in: [.tag("B")], after: .tag("A"), step: 1) == .tag("B"))
        #expect(MeetingTagFilter.next(in: [], after: .tag("B"), step: 1) == nil)
    }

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
