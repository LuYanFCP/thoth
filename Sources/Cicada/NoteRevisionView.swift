import AppKit
import SwiftUI

struct NoteRevisionRequest: Identifiable {
    enum Mode { case generate, name }
    let id = UUID()
    let source: Session
    let mode: Mode
    let oldName: String
    let newName: String
}

struct SpeakerTextMenu: NSViewRepresentable {
    let edit: () -> Void

    final class Anchor: NSView {
        var edit: (() -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self, name: NSMenu.didBeginTrackingNotification, object: nil)
            if window != nil {
                center.addObserver(self, selector: #selector(opening(_:)), name: NSMenu.didBeginTrackingNotification, object: nil)
            }
        }

        @objc private func opening(_ notice: Notification) {
            guard let menu = notice.object as? NSMenu, let event = NSApp.currentEvent, event.window === window,
                  event.type == .rightMouseDown || event.type == .rightMouseUp || event.modifierFlags.contains(.control),
                  visibleRect.contains(convert(event.locationInWindow, from: nil)),
                  menu.items.contains(where: { $0.action == #selector(NSText.copy(_:)) }),
                  !menu.items.contains(where: { $0.action == #selector(changeSpeaker) }) else { return }
            menu.insertItem(.separator(), at: 0)
            let item = menu.insertItem(withTitle: L("修改发言人…"), action: #selector(changeSpeaker), keyEquivalent: "", at: 0)
            item.target = self
        }

        @objc private func changeSpeaker() { edit?() }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) { view.edit = edit }
}

extension AppModel {
    func canReviseNotes(_ session: Session, mode: NoteRevisionRequest.Mode = .name) -> Bool {
        session.endedAt != nil && !session.lines.isEmpty && session.id != store.liveID && session.importing != true
            && importer.status(of: session) == nil && (mode == .generate || !(session.notes?.isEmpty ?? true))
    }

    func openNoteRevision(_ session: Session, mode: NoteRevisionRequest.Mode) {
        guard let current = store.session(session.id), canReviseNotes(current, mode: mode) else { return }
        let names = lastSpeakerCorrection.flatMap { $0.session == current.id ? $0 : nil }
        noteRevision = NoteRevisionRequest(source: current, mode: mode, oldName: names?.old ?? "", newName: names?.new ?? "")
    }

    func editLineSpeaker(_ session: Session, line: TranscriptLine) {
        guard session.endedAt != nil, session.importing != true, line.speaker == "them" else { return }
        let number = line.voice.flatMap { SpeakerLabels.voiceNumbers(session)[$0] }
        let named = SpeakerLabels.manualName(line, in: session) ?? number.flatMap { SpeakerLabels.names(session)[$0] }
            ?? line.voice.flatMap { session.voiceProfiles?[String($0)]?.name }
        let old = named ?? number.map { SpeakerLabels.label($0, [:]) } ?? ""
        let field = NSTextField(string: named ?? "")
        field.placeholderString = L("输入名字")
        let group = NSButton(checkboxWithTitle: L("同时修改本场同一声音的其他发言"), target: nil, action: nil)
        let grouped = line.voice != nil && session.lines.contains { $0.id != line.id && $0.voice == line.voice && $0.speaker == "them" }
        group.state = grouped ? .on : .off
        let fields = NSStackView(views: grouped ? [field, group] : [field])
        fields.orientation = .vertical
        fields.alignment = .leading
        fields.spacing = 9
        fields.frame = NSRect(x: 0, y: 0, width: 310, height: grouped ? 55 : 26)
        field.widthAnchor.constraint(equalTo: fields.widthAnchor).isActive = true
        let alert = NSAlert()
        alert.messageText = L("修改发言人")
        alert.informativeText = L("给这句发言填写正确的名字。")
        alert.accessoryView = fields
        alert.addButton(withTitle: L("保存"))
        alert.addButton(withTitle: L("取消"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let entireVoice = grouped && group.state == .on
        do {
            try speakerEdit(session.id) {
                try store.nameSpeaker(session.id, lineID: line.id, name: name, entireVoice: entireVoice)
            }
            if old != name, !old.isEmpty, entireVoice || !grouped { lastSpeakerCorrection = (session.id, old, name) }
            speakerUndo?.text = L("发言人已改为 \(name)")
        } catch { self.alert(L("修改发言人"), error.localizedDescription) }
    }
}

struct NoteRevisionSheet: View {
    @ObservedObject var model: AppModel
    let request: NoteRevisionRequest
    @Environment(\.dismiss) private var dismiss
    @State private var oldName: String
    @State private var newName: String
    @State private var instructions: String
    @State private var source: Session
    @State private var generated: Session?
    @State private var showOriginal = false
    @State private var error: String?
    @State private var outdated = false
    @State private var work: Task<Void, Never>?

    init(model: AppModel, request: NoteRevisionRequest) {
        self.model = model
        self.request = request
        _oldName = State(initialValue: request.oldName)
        _newName = State(initialValue: request.newName)
        _instructions = State(initialValue: request.source.notesPrompt ?? "")
        _source = State(initialValue: request.source)
    }

    private var trimmed: String { instructions.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var promptChanged: Bool { generated.map { ($0.notesPrompt ?? "") != trimmed } ?? false }

    var body: some View {
        let rename = request.mode == .name
        let candidate = rename ? source.replacingNoteName(oldName, with: newName) : generated
        VStack(alignment: .leading, spacing: 14) {
            Text(rename ? L("替换纪要中的人名") : source.notes?.isEmpty == false ? L("重新生成纪要") : L("生成纪要")).font(.title2.bold())
            if rename {
                HStack {
                    TextField(L("纪要里的旧名字"), text: $oldName)
                    Image(systemName: "arrow.right").foregroundStyle(Palette.secondary)
                    TextField(L("正确名字"), text: $newName)
                }.textFieldStyle(.roundedBorder)
            } else { promptEditor }
            if let error {
                Text(verbatim: error).foregroundStyle(Palette.secondary).textSelection(.enabled)
            } else if !rename, promptChanged, work == nil {
                Text("提示词已修改，生成新预览后即可采用。").font(.callout).foregroundStyle(Palette.secondary)
            } else if rename, candidate == nil, !oldName.isEmpty, !newName.isEmpty {
                Text("没有找到可替换的人名。").foregroundStyle(Palette.secondary)
            }
            if candidate != nil {
                if source.notes?.isEmpty == false {
                    Picker(L("纪要预览"), selection: $showOriginal) {
                        Text("新版预览").tag(false)
                        Text("当前纪要").tag(true)
                    }.pickerStyle(.segmented).frame(maxWidth: 275)
                } else { Text("新版预览").font(.headline) }
            } else if !rename, source.notes?.isEmpty == false {
                Text("当前纪要").font(.headline)
            }
            Divider()
            let shown = (showOriginal ? nil : candidate) ?? source
            ScrollView {
                if let notes = shown.notes {
                    VStack(alignment: .leading, spacing: 12) {
                        if let title = notes.title, !title.isEmpty { Text(verbatim: title).font(.headline) }
                        NotesContentView(notes: rename ? notes : SpeakerLabels.named(notes, SpeakerLabels.names(shown)), document: true)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
                }
            }
            Divider()
            HStack {
                Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(source.notes?.isEmpty == false ? L("采用并替换纪要") : L("保存")) {
                    guard let candidate else { return }
                    do {
                        guard !model.notes.settling(source.id) else { throw NoteRevisionProblem.changed }
                        try model.store.applyNotesRevision(candidate, basedOn: source)
                        if let saved = model.store.session(source.id)?.notes { model.notes.applyEdited(saved, id: source.id) }
                        dismiss()
                    } catch NoteRevisionProblem.changed {
                        outdated = true
                        error = rename ? NoteRevisionProblem.changed.localizedDescription : L("会议内容已更改，请重新生成预览。")
                    } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(rename ? .defaultAction : nil).disabled(candidate == nil || outdated || promptChanged || work != nil)
            }
        }
        .padding(22).frame(width: 560, height: rename ? 500 : 550)
        .onChange(of: trimmed) { _, _ in
            work?.cancel()
            work = nil
            error = nil
        }
        .onDisappear { work?.cancel() }
    }

    private var promptEditor: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("整份纪要的写作要求").font(.headline)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $instructions)
                    .font(.body).scrollContentBackground(.hidden).padding(3)
                    .accessibilityLabel(L("整份纪要的写作要求"))
                if instructions.isEmpty {
                    Text("例如：详细写出技术决策、备选方案和取舍依据。留空使用默认写法。")
                        .font(.body).foregroundStyle(Palette.tertiary).padding(.horizontal, 8).padding(.top, 4).allowsHitTesting(false)
                }
            }
            .frame(height: 64).background(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.line))
            HStack(spacing: 8) {
                Button(generated == nil || promptChanged ? L("生成预览") : L("再生成一次")) { generate() }
                    .keyboardShortcut(.return, modifiers: .command).disabled(work != nil)
                if work != nil {
                    ProgressView().controlSize(.small)
                    Text("正在按最新逐字稿生成纪要…").font(.callout).foregroundStyle(Palette.secondary)
                }
            }
        }
    }

    private func generate() {
        guard let current = model.store.session(request.source.id), model.canReviseNotes(current, mode: .generate) else {
            error = NoteRevisionProblem.changed.localizedDescription
            return
        }
        let prompt = trimmed
        error = nil
        work = Task { @MainActor in
            do {
                var draft = current
                draft.notes = try await model.notes.regeneratedNotes(for: current, instructions: prompt)
                try Task.checkCancellation()
                draft.notesPrompt = prompt.isEmpty ? nil : prompt
                source = current
                generated = draft
                showOriginal = false
                outdated = false
            } catch {
                guard !Task.isCancelled else { return }
                self.error = (error as? AIClient.Failure).map { issue in
                    switch issue {
                    case .network, .timeout: L("连不上这个地址，请检查地址或网络")
                    case .invalidKey, .noKey: L("请先在设置中配置纪要服务。")
                    case .rateLimited: L("请求太频繁，请稍后再试。")
                    default: L("服务没有返回可用的纪要，请重试。")
                    }
                } ?? error.localizedDescription
            }
            work = nil
        }
    }
}
