import AppKit
import SwiftUI

@MainActor final class NoteCommands: ObservableObject {
    struct Command: Codable, Identifiable {
        let id: UUID
        var name: String
        var prompt: String
    }
    @Published private(set) var items: [Command]
    private let defaults: UserDefaults
    private let key = "noteDetailCommands"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        items = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Command].self, from: $0) } ?? []
    }

    @discardableResult func save(id: UUID?, name: String, prompt: String) throws -> Command {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines), prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !prompt.isEmpty else { throw NoteDetailProblem.emptyCommand }
        guard !items.contains(where: { $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
            throw NoteDetailProblem.duplicateName
        }
        let command = Command(id: id ?? UUID(), name: name, prompt: prompt)
        if let i = items.firstIndex(where: { $0.id == command.id }) { items[i] = command }
        else { items.append(command) }
        defaults.set(try JSONEncoder().encode(items), forKey: key)
        return command
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        defaults.set(try? JSONEncoder().encode(items), forKey: key)
    }
}

private enum DetailPreset: CaseIterable {
    case risk, owner, reason
    var label: String {
        switch self {
        case .risk: return L("条件与风险")
        case .owner: return L("负责人和时间")
        case .reason: return L("为什么")
        }
    }
    var prompt: String {
        switch self {
        case .risk: return L("补充这项决定的触发条件、风险和阈值，并引用原话。")
        case .owner: return L("谁来跟进，什么时候完成？请引用原话。")
        case .reason: return L("为什么作出这个决定？请引用当时给出的原因。")
        }
    }
}

private struct DetailRoute: Identifiable {
    enum Page { case refine(NoteAnchor, String, String), source([TranscriptLine]), commands }
    let id = UUID()
    let page: Page
}

private struct ItemContext {
    let session: Session
    let model: AppModel
    let present: (DetailRoute.Page) -> Void
    let failure: (String) -> Void
    let jump: (String) -> Void
}

private struct ItemContextKey: EnvironmentKey { static let defaultValue: ItemContext? = nil }
private extension EnvironmentValues {
    var itemContext: ItemContext? {
        get { self[ItemContextKey.self] }
        set { self[ItemContextKey.self] = newValue }
    }
}

struct NoteDetailWorkspace: ViewModifier {
    @ObservedObject var model: AppModel
    @ObservedObject var commands: NoteCommands
    let session: Session
    let jump: (String) -> Void
    @State private var route: DetailRoute?
    @State private var error: String?

    func body(content: Content) -> some View {
        let editable = session.endedAt != nil && model.canEditNotes(session)
        content.environment(\.itemContext, editable ? ItemContext(session: session, model: model,
                            present: { route = DetailRoute(page: $0) }, failure: { error = $0 }, jump: jump) : nil)
            .sheet(item: $route) { route in
                switch route.page {
                case let .refine(anchor, prompt, title):
                    NoteRefinementSheet(model: model, store: model.store, sessionID: session.id, anchor: anchor,
                                        title: title, question: prompt, jump: jump)
                case .commands: NoteCommandEditor(library: model.noteCommands)
                case .source(let lines): NoteSourceSheet(lines: lines, jump: jump)
                }
            }
            .alert(L("无法执行条目指令"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button(L("关闭")) { error = nil }
            } message: { Text(verbatim: error ?? "") }
            .onChange(of: session.id) { _, _ in route = nil; error = nil }
    }
}

extension View {
    func noteActions(_ position: NotePosition) -> some View { modifier(NoteActionModifier(position: position)) }
}

private struct NoteActionModifier: ViewModifier {
    let position: NotePosition
    @Environment(\.itemContext) private var context
    @State private var expanded = false
    @State private var keyboardMenu = false

    @ViewBuilder func body(content: Content) -> some View {
        if let c = context, let entry = c.session.notes?.entry(position) {
            let batches = (c.session.noteDetails ?? []).filter { $0.anchor.id == entry.0 && c.session.accepts($0.anchor, details: $0.details) }
            VStack(alignment: .leading, spacing: 5) {
                content.contentShape(Rectangle())
                    .contextMenu { actions(c, batches: batches) }
                    .focusable()
                    .onKeyPress(.return) { keyboardMenu = true; return .handled }
                    .onKeyPress(KeyEquivalent(Character(UnicodeScalar(NSF10FunctionKey)!)), phases: .down) { press in
                        guard press.modifiers.contains(.shift) else { return .ignored }
                        keyboardMenu = true; return .handled
                    }
                    .accessibilityAction(named: Text("条目指令")) { keyboardMenu = true }
                    .popover(isPresented: $keyboardMenu) {
                        VStack(alignment: .leading, spacing: 8) { actions(c, batches: batches) }
                            .buttonStyle(.plain).padding(12)
                    }
                if !batches.isEmpty {
                    DisclosureGroup(isExpanded: $expanded) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(batches) { batch in
                                ForEach(Array(batch.details.enumerated()), id: \.offset) { _, point in
                                    HStack(alignment: .firstTextBaseline) {
                                        Text(verbatim: point.text).textSelection(.enabled)
                                        TimeLink(text: TranscriptExport.clock(point.time), t: point.time, onJump: { _ in c.jump(point.lineID) })
                                    }
                                }
                            }
                        }.padding(.leading, 10)
                    } label: { Text("已采用的细节").font(.caption).foregroundStyle(Palette.accentInk) }
                }
            }
        } else { content }
    }

    private func refine(_ c: ItemContext, _ command: NoteCommands.Command? = nil) {
        keyboardMenu = false
        do {
            guard let notes = c.session.notes else { throw NoteDetailProblem.changed }
            let anchor = try c.model.store.identifyNote(c.session.id, position: position, snapshot: notes)
            c.present(.refine(anchor, command?.prompt ?? DetailPreset.risk.prompt, command?.name ?? L("细化这条纪要")))
        } catch { c.failure(error.localizedDescription) }
    }

    @ViewBuilder private func actions(_ c: ItemContext, batches: [NoteDetailBatch]) -> some View {
        Button(L("细化这条纪要…")) { refine(c) }
        Button(L("查看对应原话")) {
            keyboardMenu = false
            guard let (id, text, owner, time) = c.session.notes?.entry(position) else { return }
            let anchor = NoteAnchor(id: id ?? UUID(), text: text, owner: owner, time: time)
            let ids = Set(batches.flatMap(\.details).map(\.lineID)), session = c.session
            Task {
                let lines = await Task.detached(priority: .userInitiated) {
                    let cited = session.lines.filter { ids.contains($0.id) || $0.t == time }
                    return cited.isEmpty ? NoteRefinement.evidence(session, anchor: anchor, question: "").map(\.line) : cited
                }.value
                c.present(.source(lines))
            }
        }.disabled(c.session.lines.isEmpty)
        if let last = batches.last {
            Button(L("撤销本次采用")) {
                keyboardMenu = false
                do { try c.model.store.removeDetails(c.session.id, batch: last.id) } catch { c.failure(error.localizedDescription) }
            }
        }
        Divider()
        ForEach(c.model.noteCommands.items) { command in Button(command.name) { refine(c, command) } }
        Button(L("自定义指令…")) { keyboardMenu = false; c.present(.commands) }
    }
}

private struct NoteSourceSheet: View {
    let lines: [TranscriptLine]
    let jump: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("逐字稿原话").font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(lines) { line in
                        Button(TranscriptExport.clock(line.t)) { dismiss(); jump(line.id) }.buttonStyle(.link)
                        Text(verbatim: line.shown).textSelection(.enabled)
                        if let dst = line.dst, dst != line.shown { Text(verbatim: dst).foregroundStyle(Palette.secondary).textSelection(.enabled) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack { Spacer(); Button(L("关闭")) { dismiss() }.keyboardShortcut(.cancelAction) }
        }.padding(22).frame(width: 470, height: 300)
    }
}

private struct NoteRefinementSheet: View {
    let model: AppModel
    @ObservedObject var store: SessionStore
    let sessionID: String
    let anchor: NoteAnchor
    let title: String
    @State var question: String
    let jump: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [NoteDetail]?
    @State private var error: String?
    @State private var task: Task<Void, Never>?
    @State private var saving = false
    @State private var selectedLine: String?

    private var session: Session? { store.session(sessionID) }
    private var current: Bool { session?.accepts(anchor, details: candidates ?? []) == true }
    private var blank: Bool { question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: title).font(.title2.bold())
            Text(verbatim: anchor.text).font(.body).textSelection(.enabled).padding(10)
                .frame(maxWidth: .infinity, alignment: .leading).background(Palette.raised, in: RoundedRectangle(cornerRadius: 8))
            Text("本次提示词").font(.headline)
            HStack {
                ForEach(DetailPreset.allCases, id: \.self) { preset in
                    Button(preset.label) { question = preset.prompt }.controlSize(.small)
                }
                Spacer()
                Button(L("存为常用指令…")) { saving = true }.buttonStyle(.link).disabled(blank)
            }
            TextEditor(text: $question).font(.body).border(Palette.line).frame(height: 72).accessibilityLabel(L("本次提示词"))
                .onChange(of: question) { _, _ in reset() }
            if !current { Text(NoteDetailProblem.changed.localizedDescription).foregroundStyle(Palette.secondary) }
            if let error { Text(verbatim: error).font(.callout).foregroundStyle(Palette.secondary) }
            if let candidates {
                if candidates.isEmpty { Text("没有可引用的依据，可以换个问题。").foregroundStyle(Palette.secondary) }
                else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(candidates.enumerated()), id: \.offset) { _, detail in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: detail.text).textSelection(.enabled)
                                    Button(TranscriptExport.clock(detail.time) + " · " + detail.quote) {
                                        selectedLine = selectedLine == detail.lineID ? nil : detail.lineID
                                    }.buttonStyle(.link)
                                    if selectedLine == detail.lineID, let line = session?.lines.first(where: { $0.id == detail.lineID }) {
                                        Text(verbatim: line.shown).textSelection(.enabled)
                                        if let dst = line.dst, dst != line.shown { Text(verbatim: dst).foregroundStyle(Palette.secondary) }
                                        Button(L("在逐字稿中查看")) { dismiss(); jump(line.id) }.buttonStyle(.link)
                                    }
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 190)
                }
            }
            HStack {
                if task != nil { ProgressView().controlSize(.small); Text("正在整理细节…").font(.callout) }
                Spacer()
                Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                if let candidates, !candidates.isEmpty {
                    Button(L("采用细节")) {
                        do { try store.adoptDetails(sessionID, anchor: anchor, details: candidates); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }.disabled(!current).keyboardShortcut(.defaultAction)
                } else {
                    Button(L("预览细节")) { generate() }
                        .disabled(task != nil || !current || blank).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(22).frame(width: 520)
        .sheet(isPresented: $saving) { NoteCommandEditor(library: model.noteCommands, initialPrompt: question) }
        .onDisappear { task?.cancel() }
    }

    private func reset() {
        task?.cancel(); task = nil; candidates = nil; error = nil; selectedLine = nil
    }

    private func generate() {
        guard let session else { return }
        reset()
        let prompt = question
        task = Task { @MainActor in
            do {
                let points = try await NoteRefinement.generate(session: session, anchor: anchor, question: prompt,
                                                              language: model.notes.language(sessionID), ai: model.textAI)
                try Task.checkCancellation()
                guard store.session(sessionID)?.accepts(anchor, details: points) == true else { throw NoteDetailProblem.changed }
                candidates = points
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            if !Task.isCancelled { task = nil }
        }
    }
}

struct PendingNoteDetails: View {
    let model: AppModel
    let session: Session
    @State private var error: String?
    var body: some View {
        let pending = session.pendingNoteDetails
        if !pending.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("待核对细节").font(.headline)
                Text("核对完成后会继续同步到关联笔记。").font(.callout).foregroundStyle(Palette.secondary)
                ForEach(pending) { batch in
                    Text(verbatim: batch.anchor.text).bold()
                    ForEach(Array(batch.details.enumerated()), id: \.offset) { _, point in
                        Text(verbatim: point.text + " · " + TranscriptExport.clock(point.time) + " “" + point.quote + "”")
                            .textSelection(.enabled)
                    }
                    HStack {
                        if let notes = session.notes {
                            Menu(L("关联到条目")) {
                                ForEach(notes.detailPositions, id: \.self) { p in
                                    if let entry = notes.entry(p) {
                                        Button(entry.1) {
                                            do {
                                                let anchor = try model.store.identifyNote(session.id, position: p, snapshot: notes)
                                                try model.store.adoptDetails(session.id, anchor: anchor, details: batch.details, replacing: batch.id)
                                            } catch { self.error = error.localizedDescription }
                                        }
                                    }
                                }
                            }.fixedSize()
                        }
                        Button(L("移除这些细节")) {
                            do { try model.store.removeDetails(session.id, batch: batch.id) } catch { self.error = error.localizedDescription }
                        }
                    }
                }
                if let error { Text(verbatim: error).font(.callout).foregroundStyle(Palette.secondary) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct NoteCommandEditor: View {
    @ObservedObject var library: NoteCommands
    var initialPrompt = ""
    @Environment(\.dismiss) private var dismiss
    @State private var selected: UUID?
    @State private var name = ""
    @State private var prompt = ""
    @State private var error: String?
    @State private var deleting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("自定义指令").font(.title2.bold())
            Text("保存后，可在任意会议的条目菜单中使用。").font(.callout).foregroundStyle(Palette.secondary)
            if initialPrompt.isEmpty && !library.items.isEmpty {
                Picker(L("选择指令"), selection: $selected) {
                    Text("新建指令").tag(Optional<UUID>.none)
                    ForEach(library.items) { Text($0.name).tag(Optional($0.id)) }
                }.onChange(of: selected) { _, id in
                    let item = library.items.first { $0.id == id }
                    name = item?.name ?? ""; prompt = item?.prompt ?? ""; error = nil
                }
            }
            TextField(L("菜单名称"), text: $name)
            Text("提示词").font(.headline)
            TextEditor(text: $prompt).font(.body).border(Palette.line).frame(height: 94).accessibilityLabel(L("提示词"))
            if let error { Text(verbatim: error).foregroundStyle(Palette.secondary) }
            HStack {
                if selected != nil { Button(L("删除指令"), role: .destructive) { deleting = true } }
                Spacer()
                Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("保存指令")) {
                    do { try library.save(id: selected, name: name, prompt: prompt); dismiss() }
                    catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(22).frame(width: 460).onAppear { prompt = initialPrompt }
        .confirmationDialog(L("删除这条指令？"), isPresented: $deleting) {
            Button(L("删除指令"), role: .destructive) { if let selected { library.remove(selected) }; dismiss() }
        }
    }
}
