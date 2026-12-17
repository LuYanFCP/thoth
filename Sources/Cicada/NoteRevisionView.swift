import AppKit
import SwiftUI

struct NoteRevisionRequest: Identifiable {
    enum Mode { case generate, name, rewrite }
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
    func canReviseNotes(_ session: Session) -> Bool {
        session.endedAt != nil && !session.lines.isEmpty && canEditNotes(session)
    }

    func openNoteRevision(_ session: Session, mode: NoteRevisionRequest.Mode) {
        guard let current = store.session(session.id), canReviseNotes(current) else { return }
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
    @State private var generated: Session?
    @State private var showOriginal = false
    @State private var error: String?
    @State private var outdated = false
    @State private var instruction = ""
    @State private var busy = false
    @State private var attempt = 0

    init(model: AppModel, request: NoteRevisionRequest) {
        self.model = model
        self.request = request
        _oldName = State(initialValue: request.oldName)
        _newName = State(initialValue: request.newName)
    }

    var body: some View {
        let rename = request.mode == .name
        let rewrite = request.mode == .rewrite
        let candidate = rename ? request.source.replacingNoteName(oldName, with: newName) : generated
        VStack(alignment: .leading, spacing: 14) {
            Text(rewrite ? L("用 AI 修改纪要") : rename ? L("替换纪要中的人名") : L("重新生成纪要")).font(.title2.bold())
            if rewrite {
                HStack {
                    TextField(L("例如，把总结精简成三句话"), text: $instruction, axis: .vertical)
                        .lineLimit(1...4).textFieldStyle(.roundedBorder).disabled(busy || outdated)
                        .onChange(of: instruction) {
                            generated = nil
                            showOriginal = false
                            error = nil
                        }
                    if busy { ProgressView().controlSize(.small) }
                    Button(L("生成修改预览")) {
                        busy = true
                        generated = nil
                        showOriginal = false
                        error = nil
                        attempt += 1
                    }.disabled(busy || outdated || instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } else if rename {
                HStack {
                    TextField(L("纪要里的旧名字"), text: $oldName)
                    Image(systemName: "arrow.right").foregroundStyle(Palette.secondary)
                    TextField(L("正确名字"), text: $newName)
                }.textFieldStyle(.roundedBorder)
            }
            if let error {
                Text(verbatim: error).foregroundStyle(Palette.secondary).textSelection(.enabled)
            } else if request.mode == .generate, candidate == nil {
                HStack { ProgressView().controlSize(.small); Text("正在按最新逐字稿生成纪要…") }
            } else if rename, candidate == nil, !oldName.isEmpty, !newName.isEmpty {
                Text("没有找到可替换的人名。").foregroundStyle(Palette.secondary)
            }
            if candidate != nil {
                Picker(L("纪要预览"), selection: $showOriginal) {
                    Text("新版预览").tag(false)
                    Text("当前纪要").tag(true)
                }.pickerStyle(.segmented).frame(maxWidth: 275)
            }
            Divider()
            let shown = (showOriginal ? nil : candidate) ?? request.source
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
                if request.mode == .generate, error != nil, generated == nil { Button(L("重试")) { attempt += 1 } }
                Spacer()
                Button(L("采用并替换纪要")) {
                    guard let candidate else { return }
                    do {
                        guard !model.notes.settling(request.source.id) else { throw NoteRevisionProblem.changed }
                        try model.store.applyNotesRevision(candidate, basedOn: request.source)
                        if let saved = model.store.session(request.source.id)?.notes { model.notes.applyEdited(saved, id: request.source.id) }
                        dismiss()
                    } catch NoteRevisionProblem.changed {
                        outdated = true
                        error = NoteRevisionProblem.changed.localizedDescription
                    } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).disabled(candidate == nil || outdated)
            }
        }
        .padding(22).frame(width: 560, height: 500)
        .task(id: attempt) {
            guard request.mode == .generate || (rewrite && attempt > 0) else { return }
            defer { busy = false }
            error = nil
            generated = nil
            do {
                var s = request.source
                if rewrite {
                    s.notes = try await model.notes.revisedNotes(for: s, instruction: instruction)
                } else {
                    s.notes = try await model.notes.regeneratedNotes(for: s)
                }
                try Task.checkCancellation()
                generated = s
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
        }
    }
}
