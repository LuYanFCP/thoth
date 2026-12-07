import SwiftUI

private extension MeetingTagFilter {
    var title: String {
        switch self {
        case .all: return L("全部")
        case .untagged: return L("未标记")
        case .tag(let name): return name
        }
    }
}

struct MeetingTagBar: View {
    let catalog: MeetingTagCatalog
    @Binding var filter: MeetingTagFilter
    @State private var more = false

    var body: some View {
        HStack(spacing: 2) {
            ForEach(catalog.shortcuts(for: filter)) { option in
                let selected = filter == option
                Button {
                    filter = selected ? .all : option
                } label: {
                    HStack(spacing: 3) {
                        Text(verbatim: option.title).lineLimit(1)
                        if selected, option != .all {
                            Image(systemName: "xmark").font(.system(size: 8, weight: .semibold))
                        }
                    }
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Palette.ink : Palette.secondary)
                    .padding(.horizontal, 4).frame(height: 27)
                    .overlay(alignment: .bottom) {
                        if selected { Capsule().fill(Palette.accent).frame(height: 2) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(option.title)
                .accessibilityLabel(option.title).accessibilityAddTraits(selected ? .isSelected : [])
                .layoutPriority(option == .all ? 1 : 0)
            }
            Spacer(minLength: 0)
            Button { more.toggle() } label: {
                Image(systemName: "ellipsis").frame(width: 24, height: 27).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Palette.secondary)
            .help("更多标签").accessibilityLabel("更多标签")
            .popover(isPresented: $more, arrowEdge: .bottom) {
                MeetingTagMenu(catalog: catalog, active: filter) { choice in
                    if let choice { filter = choice }
                    more = false
                }
            }
        }
        .padding(.horizontal, 6)
        .overlay(alignment: .bottom) { Divider().zIndex(-1) }
    }
}

private struct MeetingTagMenu: View {
    let catalog: MeetingTagCatalog
    let active: MeetingTagFilter
    let choose: (MeetingTagFilter?) -> Void
    @State private var search = ""
    @FocusState private var focused: Bool

    var body: some View {
        let needle = MeetingTags.key(search)
        let options = catalog.options(for: active).filter { needle.isEmpty || MeetingTags.key($0.title).contains(needle) }
        VStack(alignment: .leading, spacing: 8) {
            TextField("查找标签", text: $search).textFieldStyle(.roundedBorder).focused($focused)
            if options.isEmpty {
                Text("没有匹配的标签").font(.callout).foregroundStyle(Palette.secondary).padding(.vertical, 6)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(options) { option in
                            Button { choose(option) } label: {
                                HStack(spacing: 6) {
                                    Text(verbatim: option.title).lineLimit(1)
                                    Spacer()
                                    Text(verbatim: String(catalog.count(for: option))).monospacedDigit()
                                        .foregroundStyle(Palette.secondary)
                                    Image(systemName: "checkmark").foregroundStyle(Palette.accentInk)
                                        .opacity(option == active ? 1 : 0).accessibilityHidden(true)
                                }
                                .padding(.horizontal, 4).frame(height: 28).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).help(option.title)
                            .accessibilityAddTraits(option == active ? .isSelected : [])
                        }
                    }
                }
                .frame(height: min(196, CGFloat(options.count) * 28))
            }
        }
        .padding(12).frame(width: 218)
        .onAppear { focused = true }.onExitCommand { choose(nil) }
    }
}

struct MeetingTagHeader: View {
    let tags: [String]
    let catalog: MeetingTagCatalog
    let activate: (String) -> Void
    let save: ([String]) -> Void
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            FlowLayout(spacing: 5) {
                ForEach(MeetingTags.unique(tags), id: \.self) { name in
                    Button { activate(name) } label: {
                        Text(verbatim: name).lineLimit(1).truncationMode(.tail)
                            .font(.system(size: 12)).foregroundStyle(Palette.ink)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(MainWindowView.hairline))
                    }
                    .buttonStyle(.plain).help(L("只看标有「\(name)」的会议"))
                }
                Button { editing.toggle() } label: {
                    Label("编辑标签", systemImage: "tag")
                        .font(.system(size: 12)).foregroundStyle(Palette.secondary).padding(.vertical, 3)
                }
                .buttonStyle(.plain)
            }
            if editing {
                MeetingTagEditor(tags: tags, catalog: catalog) { result in
                    editing = false
                    if let result { save(result) }
                }
            }
        }
    }
}

private struct MeetingTagEditor: View {
    let catalog: MeetingTagCatalog
    let finish: ([String]?) -> Void
    @State private var draft: [String]
    @State private var input = ""
    @FocusState private var focused: Bool

    init(tags: [String], catalog: MeetingTagCatalog, finish: @escaping ([String]?) -> Void) {
        self.catalog = catalog
        self.finish = finish
        _draft = State(initialValue: MeetingTags.unique(tags, existing: catalog.labels))
    }

    var body: some View {
        let key = MeetingTags.key(input)
        let labels = MeetingTags.unique(catalog.labels + draft)
        let choices = labels.filter { key.isEmpty || MeetingTags.key($0).contains(key) }
        let exact = choices.first { MeetingTags.key($0) == key }
        VStack(alignment: .leading, spacing: 8) {
            TextField("查找或创建标签", text: $input).textFieldStyle(.roundedBorder).focused($focused)
                .onSubmit { add(exact ?? input) }
            if !choices.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(choices, id: \.self) { label in
                            Toggle(isOn: Binding(get: { draft.contains(label) }, set: { selected in
                                if selected { draft.append(label) } else { draft.removeAll { $0 == label } }
                            })) {
                                Text(verbatim: label).lineLimit(1)
                            }
                            .toggleStyle(.checkbox).tint(Palette.accentInk).help(label)
                            .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
                        }
                    }
                }
                .frame(height: min(130, CGFloat(choices.count) * 26))
            }
            if !key.isEmpty, exact == nil {
                Button { add(input) } label: {
                    Label(L("创建「\(MeetingTags.name(input))」"), systemImage: "plus")
                        .lineLimit(1).truncationMode(.middle)
                }
                .buttonStyle(.plain).foregroundStyle(Palette.accentInk)
            }
            HStack {
                Text("已选 \(draft.count) 个").font(.caption).foregroundStyle(Palette.secondary)
                Spacer()
                Button("取消") { finish(nil) }.keyboardShortcut(.cancelAction)
                Button("完成") { finish(draft) }.buttonStyle(.borderedProminent).tint(Palette.accentInk)
            }
            .controlSize(.small)
        }
        .padding(12).frame(maxWidth: 320)
        .background(RoundedRectangle(cornerRadius: 8).fill(MainWindowView.listTint))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(MainWindowView.hairline) }
        .onAppear { focused = true }.onExitCommand { finish(nil) }
    }

    private func add(_ text: String) {
        draft = MeetingTags.unique(draft + [text], existing: catalog.labels)
        input = ""
        focused = true
    }
}
