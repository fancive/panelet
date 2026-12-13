import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @State private var changingShortcut = false
    @State private var renaming: CommandItem?
    @State private var deleting: CommandItem?
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "keyboard").font(.title).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text(localized("settings.open")).font(.headline)
                    Text(localized("settings.instructions"))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button(preferences.shortcut.label) { changingShortcut = true }
                    .controlSize(.large)
                    .help(localized("settings.change"))
                    .popover(isPresented: $changingShortcut) {
                        ShortcutEditor(preferences: preferences, draft: preferences.shortcut)
                    }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(localized("settings.presets")).font(.headline)
                    GroupBox {
                        let presets = preferences.commands.filter(\.isPreset)
                        VStack(spacing: 0) {
                            ForEach(presets) { item in
                                if item.id != presets.first?.id { Divider() }
                                presetRow(item).padding(.vertical, 5)
                            }
                        }
                        .padding(.horizontal, 6)
                    }
                    Text(localized("settings.save"))
                        .font(.callout).foregroundStyle(.secondary)
                    Text(localized("settings.actions")).font(.headline).padding(.top, 10)
                    GroupBox {
                        let columns = [GridItem(.flexible(), spacing: 30), GridItem(.flexible())]
                        LazyVGrid(columns: columns, spacing: 9) {
                            ForEach(preferences.commands.filter { !$0.isPreset }) { item in
                                HStack {
                                    Text(item.title)
                                    Spacer()
                                    keyMenu(item)
                                }
                            }
                        }
                        .padding(6)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(22)
        .frame(width: 600, height: 500)
        .sheet(item: $renaming) { item in
            RenameEditor(preferences: preferences, id: item.id, name: item.title)
        }
        .alert(localized("preset.confirm", deleting?.title ?? ""), isPresented: .init(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { item in
            Button(localized("button.cancel"), role: .cancel) {}
            Button(localized("button.delete"), role: .destructive) { perform { try preferences.delete(item.id) } }
        } message: { _ in
            Text(localized("preset.removal"))
        }
        .alert(localized("settings.failed"), isPresented: .init(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button(localized("button.ok"), role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    @ViewBuilder private func presetRow(_ item: CommandItem) -> some View {
        if case .preset(let rect) = item.action {
            HStack(spacing: 12) {
                PresetPreview(rect: rect)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(item.title).lineLimit(1)
                        if !item.canDelete { Text(localized("preset.builtIn")).font(.caption).foregroundStyle(.secondary) }
                    }
                    Text(presetSize(rect))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(localized("button.rename"), systemImage: "pencil") { renaming = item }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).help(localized("button.rename"))
                Button(localized("button.delete"), systemImage: "trash", role: .destructive) { deleting = item }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).disabled(!item.canDelete)
                    .help(item.canDelete ? localized("preset.delete") : localized("preset.permanent"))
                keyMenu(item)
            }
        }
    }

    private func keyMenu(_ item: CommandItem) -> some View {
        Menu {
            KeyMenuContent(selection: item.keyCode) { code in
                perform { try preferences.bind(code, to: item.id) }
            }
        } label: {
            Text(item.keyLabel).monospaced()
        }
        .frame(width: 94)
        .accessibilityLabel(localized("key.label", item.title, item.keyLabel))
    }

    private func perform(_ change: () throws -> Void) {
        do { try change() } catch { errorMessage = error.localizedDescription }
    }
}

private struct KeyMenuContent: View {
    let selection: UInt16
    let choose: (UInt16) -> Void

    var body: some View {
        keys(Keycaps.groups[0])
        Divider()
        Menu(localized("key.numbers")) { keys(Keycaps.groups[1]) }
        Menu(localized("key.letters")) { keys(Keycaps.groups[2]) }
        Menu(localized("key.symbols")) { keys(Keycaps.groups[3]) }
    }

    private func keys(_ group: [UInt16]) -> some View {
        ForEach(group, id: \.self) { code in
            Button { choose(code) } label: {
                let name = Keycaps.labels[code] ?? "?"
                if code == selection { Label(name, systemImage: "checkmark") } else { Text(name) }
            }
        }
    }
}

private struct ShortcutEditor: View {
    let preferences: Preferences
    @State var draft: Shortcut
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(localized("settings.shortcut")).font(.headline)
            HStack {
                ForEach(Keycaps.modifiers, id: \.1) { flag, symbol in
                    Toggle(symbol, isOn: .init(get: { draft.modifiers.contains(flag) }, set: { active in
                        if active { draft.modifiers.insert(flag) } else { draft.modifiers.remove(flag) }
                    }))
                    .toggleStyle(.button)
                }
                Menu(Keycaps.labels[draft.keyCode] ?? "?") {
                    KeyMenuContent(selection: draft.keyCode) { draft.keyCode = $0 }
                }
                .frame(width: 94)
            }
            if let problem { Text(problem).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button(localized("button.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(localized("button.apply")) {
                    do {
                        try preferences.setShortcut(draft)
                        dismiss()
                    } catch { problem = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 300).padding(18)
    }
}

private struct RenameEditor: View {
    let preferences: Preferences
    let id: String
    @State var name: String
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(localized("preset.rename")).font(.headline)
            TextField(localized("preset.name"), text: $name)
            if let problem { Text(problem).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button(localized("button.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(localized("button.save")) {
                    do {
                        try preferences.rename(id, to: name)
                        dismiss()
                    } catch { problem = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 320).padding(20)
    }
}

private struct PresetPreview: View {
    let rect: CGRect
    var body: some View {
        Canvas { context, size in
            let frame = rect.applying(.init(scaleX: size.width, y: size.height))
            context.fill(Path(roundedRect: frame, cornerRadius: 2), with: .color(.accentColor))
        }
        .frame(width: 54, height: 34)
        .background(.quaternary)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityHidden(true)
    }
}
