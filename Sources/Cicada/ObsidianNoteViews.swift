import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class ObsidianNotes: ObservableObject {
    let disk: ObsidianFiles
    private let store: SessionStore
    @Published private(set) var links: [String: ObsidianFiles.Link] = [:]
    @Published private(set) var problems: [String: String] = [:]
    private var queue = Task<Void, Never> {}
    private var waiting = Set<String>()

    init(store: SessionStore) {
        self.store = store
        disk = ObsidianFiles(index: store.root.deletingLastPathComponent().appendingPathComponent("ObsidianNotes.json"))
        queue = Task { [weak self] in
            guard let self else { return }
            do {
                links = try await disk.links()
                for id in links.keys { saved(id) }
            } catch { problems[""] = error.localizedDescription }
        }
    }

    private func serialized<T>(_ work: @escaping @MainActor () async throws -> T) async throws -> T {
        let previous = queue
        let next = Task { await previous.value; return try await work() }
        queue = Task { _ = await next.result }
        return try await next.value
    }

    private func block(_ id: String, transcript: Bool) throws -> ObsidianBlock {
        guard let s = store.session(id), s.endedAt != nil, s.importing != true else { throw ObsidianProblem.outdated }
        guard s.pendingNoteDetails.isEmpty else { throw ObsidianProblem.pending }
        return .meeting(s, transcript: transcript)
    }

    func saved(_ id: String) {
        guard links[id] != nil, waiting.insert(id).inserted else { return }
        Task {
            do {
                try await serialized { [self] in
                    waiting.remove(id)
                    guard let link = links[id] else { return }
                    try await disk.sync(block(id, transcript: link.transcript))
                    links = try await disk.links()
                    problems[id] = nil
                }
            } catch { problems[id] = error.localizedDescription }
        }
    }

    func preview(_ id: String, url: URL, create: Bool, transcript: Bool) async throws -> ObsidianFiles.Preview {
        try await disk.preview(block(id, transcript: transcript), at: url, create: create)
    }

    func connect(_ id: String, preview: ObsidianFiles.Preview, transcript: Bool) async throws {
        try await serialized { [self] in
            try await disk.connect(block(id, transcript: transcript), preview: preview, transcript: transcript)
            links = try await disk.links()
            problems[id] = nil
            saved(id)
        }
    }

    func disconnect(_ id: String) async throws {
        try await serialized { [self] in
            try await disk.disconnect(id)
            links = try await disk.links()
            problems[id] = nil
        }
    }

    func open(_ id: String) async throws {
        guard let link = links[id] else { throw ObsidianProblem.missing }
        let url = try await disk.location(link)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard FileManager.default.fileExists(atPath: url.path) else { throw ObsidianProblem.missing }
        let workspace = NSWorkspace.shared
        if let app = workspace.urlForApplication(withBundleIdentifier: "md.obsidian") {
            _ = try await workspace.open([url], withApplicationAt: app, configuration: .init())
        } else if !workspace.open(url) {
            workspace.activateFileViewerSelecting([url])
        }
    }
}

struct ObsidianNoteButton: View {
    @ObservedObject var notes: ObsidianNotes
    let session: Session
    @State private var shown = false

    var body: some View {
        HStack(spacing: 7) {
            Button { shown = true } label: {
                Label(notes.links[session.id].map { URL(fileURLWithPath: $0.path).lastPathComponent } ?? L("同步到 Obsidian…"),
                      systemImage: notes.links[session.id] == nil ? "doc.badge.plus" : "link")
            }
            .help(L("同步到 Obsidian…"))
            if notes.problems[session.id] != nil { Text("同步已暂停").foregroundStyle(Palette.secondary) }
        }
        .controlSize(.small)
        .sheet(isPresented: $shown) { ObsidianNoteSheet(notes: notes, session: session) }
    }
}

private struct ObsidianNoteSheet: View {
    @ObservedObject var notes: ObsidianNotes
    let session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var target: URL?
    @State private var create = false
    @State private var transcript = false
    @State private var preview: ObsidianFiles.Preview?
    @State private var busy = false
    @State private var error: String?
    @State private var vault: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("同步到 Obsidian").font(.title2.bold())
            Text(session.displayTitle).foregroundStyle(Palette.secondary)
            HStack {
                Menu(vault?.lastPathComponent ?? L("选择笔记库")) {
                    ForEach(FolderExportFormat.obsidianVaults, id: \.self) { url in
                        Button(url.lastPathComponent) { vault = url; choose(new: false) }
                    }
                    Button(L("浏览文件夹…")) {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        if panel.runModal() == .OK, let directory = panel.url { vault = directory; choose(new: false) }
                    }
                }
                Button(L("选择笔记…")) { choose(new: false) }
                Button(L("新建笔记…")) { choose(new: true) }
            }
            if let target {
                let prefix = vault.map { $0.path + "/" }
                let path = if let vault, let prefix, target.path.hasPrefix(prefix) {
                    vault.lastPathComponent + " / " + String(target.path.dropFirst(prefix.count))
                } else { FolderExporter.shortPath(target) }
                Text(verbatim: path).font(.callout).textSelection(.enabled).lineLimit(2).help(target.path)
            }
            Toggle("附上完整双语逐字稿", isOn: $transcript)
                .onChange(of: transcript) { _, _ in preview = nil }
            if let preview {
                if preview.conflict || preview.missingMarker {
                    Text(preview.conflict ? L("这段内容已在笔记中修改，请对照后确认。") : L("未找到原片段，确认后会在文末重新添加。"))
                        .foregroundStyle(Palette.accent)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if preview.conflict, let old = preview.existing {
                            Text("笔记中的内容").font(.headline)
                            Text(verbatim: old.components(separatedBy: "\n").dropFirst().dropLast().joined(separator: "\n"))
                            Divider()
                        }
                        Text("将写入的会议片段").font(.headline)
                        Text(verbatim: preview.markdown)
                    }.frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                }.frame(height: 190)
            } else { Text("其他会议和手写内容会保留。").font(.callout).foregroundStyle(Palette.secondary) }
            if let issue = error ?? notes.problems[session.id] ?? notes.problems[""] {
                Text(verbatim: issue).font(.callout).foregroundStyle(Palette.secondary)
            }
            HStack {
                if notes.links[session.id] != nil {
                    Button(L("打开关联笔记")) { run { try await notes.open(session.id) } }
                    Button(L("解除关联")) { run { try await notes.disconnect(session.id); dismiss() } }
                }
                Spacer()
                Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                if let preview {
                    Button(preview.conflict ? L("更新本场片段") : L("确认同步")) {
                        run { try await notes.connect(session.id, preview: preview, transcript: transcript); dismiss() }
                    }.keyboardShortcut(.defaultAction)
                } else {
                    Button(L("预览")) {
                        guard let target else { return }
                        run { preview = try await notes.preview(session.id, url: target, create: create, transcript: transcript) }
                    }.disabled(target == nil).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(22).frame(width: 510).disabled(busy)
        .task {
            if let link = notes.links[session.id] {
                target = (try? await notes.disk.location(link)) ?? URL(fileURLWithPath: link.path)
                transcript = link.transcript
            }
        }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        busy = true; error = nil
        Task { @MainActor in
            defer { busy = false }
            do { try await work() }
            catch { self.error = error.localizedDescription; preview = nil }
        }
    }

    private func choose(new: Bool) {
        let panel: NSSavePanel
        if new {
            let save = NSSavePanel()
            save.nameFieldStringValue = FolderExportFormat.safeName(session.displayTitle) + ".md"
            panel = save
        } else {
            let open = NSOpenPanel()
            open.canChooseDirectories = false
            open.allowsMultipleSelection = false
            panel = open
        }
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.directoryURL = vault ?? target?.deletingLastPathComponent() ?? FolderExportFormat.obsidianVaults.first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        target = url; create = new; preview = nil; error = nil
    }
}
