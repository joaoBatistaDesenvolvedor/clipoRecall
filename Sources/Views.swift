import SwiftUI
import AppKit

// ── Root ──────────────────────────────────────────────────────────────────────

struct ClipboardHistoryView: View {
    @EnvironmentObject var vm: ClipboardViewModel
    @EnvironmentObject var license: LicenseManager
    @State private var showUpgrade = false

    var body: some View {
        HStack(spacing: 0) {
            FolderSidebar()
                .frame(width: FolderSidebar.width)
            Divider()
            VStack(spacing: 0) {
                header
                searchBar
                Divider().opacity(0.5)
                itemList
                Divider().opacity(0.5)
                footer
            }
            .frame(width: 440)
        }
        .frame(height: 560)
        .onAppear { vm.load() }
    }

    // ── Header ────────────────────────────────────────────────────────────────

    var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.on.clipboard.fill")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)

            Text("Área de Transferência")
                .font(.system(size: 14, weight: .semibold))

            Spacer()

            Button { closePanel() } label: {
                Image(systemName: "xmark.circle.fill")
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 17))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    // ── Search ────────────────────────────────────────────────────────────────

    var searchBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13))
                .foregroundStyle(.tertiary)

            TextField("Buscar…", text: $vm.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .onChange(of: vm.searchText) { _, _ in
                    vm.selectFirst()
                }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(.quinary))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    // ── Item List ─────────────────────────────────────────────────────────────

    @ViewBuilder
    var itemList: some View {
        if vm.items.isEmpty {
            emptyState(icon: "doc.on.clipboard", title: "Sem itens", subtitle: "Copie algo para começar")
        } else if vm.allVisible.isEmpty, vm.currentFolder != nil, vm.searchText.isEmpty {
            emptyState(icon: "folder", title: "Pasta vazia",
                       subtitle: "Use o botão 📁 de um item (ou clique direito) para movê-lo para cá")
        } else if vm.allVisible.isEmpty {
            emptyState(icon: "magnifyingglass", title: "Sem resultados", subtitle: "Tente outra busca")
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        if !vm.pinnedItems.isEmpty {
                            SectionLabel("Fixados")
                            ForEach(vm.pinnedItems) { ClipCard(item: $0).id($0.id) }
                        }
                        if !vm.recentItems.isEmpty {
                            SectionLabel("Recentes")
                                .padding(.top, vm.pinnedItems.isEmpty ? 0 : 6)
                            ForEach(vm.recentItems) { ClipCard(item: $0).id($0.id) }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                }
                .onChange(of: vm.scrollTarget) { _, id in
                    // Só navegação por teclado rola a lista; anchor nil = rola o mínimo.
                    guard let id else { return }
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
                }
            }
        }
    }

    // ── Footer ────────────────────────────────────────────────────────────────

    var footer: some View {
        HStack {
            let n = vm.currentFolder == nil ? vm.items.count : vm.allVisible.count
            Text("\(n) \(n == 1 ? "item" : "itens")")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            Button("Limpar Histórico", role: .destructive) {
                withAnimation { vm.clearHistory() }
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.red)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func closePanel() { AppDelegate.shared?.hidePanel() }

    private func emptyState(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 32)).foregroundStyle(.tertiary)
            Text(title).font(.headline).foregroundStyle(.secondary)
            Text(subtitle).font(.caption).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// ── Pro Upgrade View ──────────────────────────────────────────────────────────

struct ProUpgradeView: View {
    @EnvironmentObject var license: LicenseManager
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Image(systemName: "star.circle.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(.yellow)
                    .padding(.bottom, 4)
                Text("ClipRecall Pro")
                    .font(.title2.bold())
                Text("Apoie o app e desbloqueie benefícios")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 32)
            .padding(.bottom, 24)

            VStack(alignment: .leading, spacing: 14) {
                featureRow("Histórico ilimitado (300 itens)", icon: "clock.fill",      color: .blue)
                featureRow("Transformações de texto",         icon: "wand.and.stars",  color: .purple)
                featureRow("Sugira melhorias diretamente",    icon: "lightbulb.fill",  color: .orange)
            }
            .padding(.horizontal, 36)
            .padding(.bottom, 28)

            Button {
                Task { await license.purchase() }
            } label: {
                Group {
                    if license.isLoading {
                        HStack(spacing: 8) {
                            ProgressView().scaleEffect(0.8)
                            Text("Processando…")
                        }
                    } else {
                        Text("Comprar — R$ 4,99")
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .disabled(license.isLoading)
            .padding(.horizontal, 32)

            HStack(spacing: 20) {
                Button("Restaurar compra") {
                    Task { await license.restoreEntitlements() }
                }
                Button("Fechar") { dismiss() }
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .frame(width: 300)
        .onChange(of: license.isPro) { _, isPro in
            if isPro { dismiss() }
        }
    }

    private func featureRow(_ text: String, icon: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .foregroundStyle(color)
                .frame(width: 24)
            Text(text)
                .font(.system(size: 13))
        }
    }
}

// ── Folder Sidebar ────────────────────────────────────────────────────────────

struct FolderSidebar: View {
    static let width: CGFloat = 180

    @EnvironmentObject var vm: ClipboardViewModel
    @State private var query = ""
    @State private var newName = ""
    @State private var renamingId: Int?
    @State private var renameText = ""
    @FocusState private var searchFocused: Bool

    private var visibleFolders: [Folder] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return vm.folders }
        return vm.folders.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Pastas")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.top, 16)
                .padding(.bottom, 8)

            searchField

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if query.isEmpty {
                            SidebarRow(title: "Tudo", icon: "tray.full",
                                       selected: vm.currentFolder == nil, count: vm.items.count) {
                                vm.selectFolder(nil)
                            }
                        }

                        ForEach(visibleFolders) { folder in
                            if renamingId == folder.id {
                                FolderNameField(text: $renameText, placeholder: "Nome") {
                                    vm.renameFolder(folder.id, to: renameText)
                                    renamingId = nil
                                } onCancel: { renamingId = nil }
                            } else {
                                SidebarRow(title: folder.name, icon: "folder",
                                           selected: vm.currentFolder == folder.id,
                                           count: vm.count(inFolder: folder.id)) {
                                    vm.selectFolder(folder.id)
                                }
                                .id(folder.id)
                                .contextMenu {
                                    Button("Renomear") {
                                        renameText = folder.name
                                        renamingId = folder.id
                                    }
                                    Button("Excluir pasta", role: .destructive) { vm.deleteFolder(folder.id) }
                                }
                            }
                        }

                        if !query.isEmpty && visibleFolders.isEmpty {
                            Text("Nenhuma pasta")
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                        }

                        if vm.isCreatingFolder {
                            FolderNameField(text: $newName, placeholder: "Nova pasta") {
                                vm.createFolder(named: newName)
                                newName = ""
                            } onCancel: {
                                vm.cancelNewFolder()
                                newName = ""
                            }
                            .id("new")
                            .onAppear {
                                query = ""
                                withAnimation { proxy.scrollTo("new", anchor: .bottom) }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                }
                .onChange(of: vm.currentFolder) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id) } }
                }
            }

            Divider().opacity(0.5)

            NewFolderButton { vm.startNewFolder() }
                .disabled(vm.isCreatingFolder)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
        }
        .background(Color.primary.opacity(0.035))
    }

    private var searchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            TextField("Buscar pastas", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($searchFocused)
                .onSubmit {
                    // ⏎ abre a primeira pasta encontrada
                    if let first = visibleFolders.first { vm.selectFolder(first.id) }
                    searchFocused = false
                }
                .onExitCommand { query = ""; searchFocused = false }
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(.quinary))
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
        // Enquanto digita aqui, ⏎/Esc/setas são do campo (não colam item nem fecham o painel)
        .onChange(of: searchFocused) { _, f in vm.isEditingFolderName = f }
    }
}

private struct NewFolderButton: View {
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let hot = hovered && isEnabled
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: 12))
                    .frame(width: 16)
                Text("Nova pasta")
                    .font(.system(size: 12, weight: hot ? .medium : .regular))
                Spacer(minLength: 0)
            }
            .foregroundStyle(hot ? Color.accentColor : .secondary)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(hot ? Color.accentColor.opacity(0.12) : .clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(hot ? Color.accentColor.opacity(0.35) : .clear, lineWidth: 1)
            )
            .shadow(color: .black.opacity(hot ? 0.12 : 0), radius: 2, y: 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.12), value: hovered)
    }
}

private struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

private struct SidebarRow: View {
    let title: String
    let icon: String
    let selected: Bool
    var count: Int = 0
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: selected && icon == "folder" ? "folder.fill" : icon)
                    .font(.system(size: 12))
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(selected ? Color.accentColor.opacity(0.16)
                                   : Color.primary.opacity(hovered ? 0.07 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(title)
    }
}

/// Campo inline para criar/renomear pasta. ⏎ confirma, Esc cancela, perder o foco confirma.
private struct FolderNameField: View {
    @EnvironmentObject var vm: ClipboardViewModel
    @Binding var text: String
    let placeholder: String
    let onCommit: () -> Void
    let onCancel: () -> Void
    @FocusState private var focused: Bool
    @State private var done = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "folder")
                .font(.system(size: 12))
                .foregroundStyle(Color.accentColor)
                .frame(width: 16)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($focused)
                .onSubmit { finish(commit: true) }
                .onExitCommand { finish(commit: false) }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 1.5))
        .onAppear {
            vm.isEditingFolderName = true
            DispatchQueue.main.async { focused = true }
        }
        .onDisappear { vm.isEditingFolderName = false }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { finish(commit: true) }
        }
    }

    private func finish(commit: Bool) {
        guard !done else { return }
        done = true
        vm.isEditingFolderName = false
        commit ? onCommit() : onCancel()
    }
}

// ── Section Label ─────────────────────────────────────────────────────────────

struct SectionLabel: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.top, 4)
    }
}

// ── Clip Card ─────────────────────────────────────────────────────────────────

struct ClipCard: View {
    let item: ClipboardItem
    @EnvironmentObject var vm: ClipboardViewModel
    @EnvironmentObject var license: LicenseManager
    @State private var isHovered = false
    @State private var showTransforms = false

    private var isSelected: Bool { vm.selectedId == item.id }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            contentPreview
            Spacer(minLength: 0)
            if isHovered || isSelected {
                actions
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(cardBackground)
        .contentShape(Rectangle())
        .onTapGesture { AppDelegate.shared?.performPaste(item: item) }
        .contextMenu {
            folderMenuItems
            Divider()
            Button(item.pinned ? "Desafixar" : "Fixar") { vm.togglePin(item.id) }
            Button("Excluir", role: .destructive) { vm.delete(item.id) }
        }
        .onHover { hovered in
            // Hover só destaca — não altera a seleção nem rola a lista.
            isHovered = hovered
        }
    }

    // ── Content preview per type ──────────────────────────────────────────────

    @ViewBuilder
    private var contentPreview: some View {
        switch item.contentType {
        case "image":
            imagePreview
        case "file":
            filePreview
        default:
            textPreview
        }
    }

    private var textPreview: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(previewText(item.content))
                .lineLimit(2)
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            metaRow
        }
    }

    private var imagePreview: some View {
        VStack(alignment: .leading, spacing: 6) {
            ThumbnailView(item: item)
            metaRow
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var filePreview: some View {
        let paths = item.content.split(separator: "\n").map(String.init)
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(paths.prefix(3), id: \.self) { path in
                HStack(spacing: 6) {
                    Image(systemName: iconForFile(path))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                    Text(URL(fileURLWithPath: path).lastPathComponent)
                        .font(.system(size: 13))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
            }
            if paths.count > 3 {
                Text("+ \(paths.count - 3) arquivo(s)")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            metaRow
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // ── Actions ───────────────────────────────────────────────────────────────

    private var actions: some View {
        HStack(spacing: 6) {
            iconButton(systemName: item.pinned ? "pin.fill" : "pin",
                       tint: item.pinned ? .yellow : .secondary) { vm.togglePin(item.id) }

            if item.contentType != "image" {
                iconButton(systemName: "wand.and.stars", tint: .purple) { showTransforms.toggle() }
                    .popover(isPresented: $showTransforms, arrowEdge: .bottom) {
                        TransformPopover(text: item.content, isPresented: $showTransforms)
                    }
            }

            Menu { folderMenuItems } label: {
                Image(systemName: item.folderId != nil ? "folder.fill" : "folder")
                    .font(.system(size: 11))
                    .foregroundStyle(item.folderId != nil ? Color.accentColor : .secondary)
                    .frame(width: 22, height: 22)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Mover para pasta")

            iconButton(systemName: "square.and.arrow.up", tint: .secondary) { shareItem() }
            iconButton(systemName: "trash", tint: .secondary) { vm.delete(item.id) }
        }
    }

    // ── Pasta ─────────────────────────────────────────────────────────────────

    @ViewBuilder
    private var folderMenuItems: some View {
        Menu("Mover para pasta") {
            ForEach(vm.folders) { folder in
                Button {
                    vm.move(item.id, to: folder.id)
                } label: {
                    if item.folderId == folder.id {
                        Label(folder.name, systemImage: "checkmark")
                    } else {
                        Text(folder.name)
                    }
                }
            }
            if !vm.folders.isEmpty { Divider() }
            Button("Nova pasta…") { vm.startNewFolder(moving: item.id) }
        }
        if item.folderId != nil {
            Button("Remover da pasta") { vm.move(item.id, to: nil) }
        }
    }

    /// "2h · 📁 Trabalho" — a pasta só aparece na visão "Tudo"
    private var metaRow: some View {
        HStack(spacing: 4) {
            Text(relativeTime(item.createdAt))
            if vm.currentFolder == nil, let name = vm.folderName(item.folderId) {
                Text("·")
                Image(systemName: "folder.fill").font(.system(size: 9))
                Text(name).lineLimit(1)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.tertiary)
    }

    private func shareItem() {
        var sharingItems: [Any] = []
        switch item.contentType {
        case "image":
            if let img = ThumbnailCache.fullImage(for: item) {
                sharingItems = [img]
            }
        case "file":
            sharingItems = item.content.split(separator: "\n")
                .map { URL(fileURLWithPath: String($0)) as Any }
        default:
            sharingItems = [item.content]
        }
        guard !sharingItems.isEmpty,
              let window = NSApp.keyWindow,
              let view = window.contentView else { return }
        let picker = NSSharingServicePicker(items: sharingItems)
        let mouseLocation = NSEvent.mouseLocation
        let windowPoint = window.convertPoint(fromScreen: mouseLocation)
        let viewPoint = view.convert(windowPoint, from: nil)
        picker.show(relativeTo: NSRect(origin: viewPoint, size: CGSize(width: 1, height: 1)),
                    of: view, preferredEdge: .minY)
    }

    // ── Background ────────────────────────────────────────────────────────────

    @ViewBuilder
    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(isSelected ? Color.accentColor.opacity(0.13)
                             : isHovered ? Color.primary.opacity(0.05) : Color.clear)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.3) : Color.clear,
                                  lineWidth: 1)
            )
    }

    // ── Helpers ───────────────────────────────────────────────────────────────

    private func iconButton(systemName: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11))
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.plain)
    }

    private func iconForFile(_ path: String) -> String {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        switch ext {
        case "png", "jpg", "jpeg", "gif", "webp", "heic": return "photo"
        case "pdf":                                         return "doc.richtext"
        case "mp4", "mov", "avi", "mkv":                   return "film"
        case "mp3", "m4a", "wav", "flac":                  return "music.note"
        case "zip", "rar", "7z", "tar", "gz":              return "archivebox"
        case "swift", "py", "js", "ts", "json", "html":   return "chevron.left.forwardslash.chevron.right"
        default:                                            return "doc"
        }
    }
}

// ── Transform Popover ─────────────────────────────────────────────────────────

struct TransformPopover: View {
    let text: String
    @Binding var isPresented: Bool
    @State private var feedback: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Transformar texto")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 6)

            Divider()

            ForEach(TextTransform.allCases, id: \.self) { transform in
                Button { applyTransform(transform) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: transform.icon)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .frame(width: 16)
                        Text(transform.label)
                            .font(.system(size: 13))
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if let feedback {
                Divider()
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(feedback).foregroundStyle(.green)
                }
                .font(.system(size: 12))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            } else {
                Color.clear.frame(height: 6)
            }
        }
        .frame(width: 220)
    }

    private func applyTransform(_ transform: TextTransform) {
        guard let result = transform.apply(to: text) else {
            feedback = "Não aplicável"
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result, forType: .string)
        feedback = "Copiado!"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            isPresented = false
            feedback = nil
        }
    }
}

// ── Text Transform ────────────────────────────────────────────────────────────

enum TextTransform: CaseIterable {
    case upper, lower, capitalize, trim, noNewlines, formatJSON, urlEncode, urlDecode, base64Encode, base64Decode

    var label: String {
        switch self {
        case .upper:        return "MAIÚSCULO"
        case .lower:        return "minúsculo"
        case .capitalize:   return "Capitalizar Palavras"
        case .trim:         return "Remover espaços extras"
        case .noNewlines:   return "Remover quebras de linha"
        case .formatJSON:   return "Formatar JSON"
        case .urlEncode:    return "URL Encode"
        case .urlDecode:    return "URL Decode"
        case .base64Encode: return "Base64 Encode"
        case .base64Decode: return "Base64 Decode"
        }
    }

    var icon: String {
        switch self {
        case .upper, .lower, .capitalize:   return "textformat"
        case .trim, .noNewlines:            return "text.alignleft"
        case .formatJSON:                   return "curlybraces"
        case .urlEncode, .urlDecode:        return "link"
        case .base64Encode, .base64Decode:  return "number"
        }
    }

    func apply(to text: String) -> String? {
        switch self {
        case .upper:
            return text.uppercased()
        case .lower:
            return text.lowercased()
        case .capitalize:
            return text.capitalized
        case .trim:
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: .whitespaces)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        case .noNewlines:
            return text.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        case .formatJSON:
            guard let data = text.data(using: .utf8),
                  let obj  = try? JSONSerialization.jsonObject(with: data),
                  let pretty = try? JSONSerialization.data(withJSONObject: obj,
                                                           options: [.prettyPrinted, .sortedKeys]),
                  let result = String(data: pretty, encoding: .utf8) else { return nil }
            return result
        case .urlEncode:
            return text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
        case .urlDecode:
            return text.removingPercentEncoding
        case .base64Encode:
            return text.data(using: .utf8)?.base64EncodedString()
        case .base64Decode:
            guard let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
                  let result = String(data: data, encoding: .utf8) else { return nil }
            return result
        }
    }
}

// ── Thumbnail ─────────────────────────────────────────────────────────────────
// Altura fixa (layout estável no LazyVStack) + decodificação fora da main thread.

struct ThumbnailView: View {
    let item: ClipboardItem
    @State private var image: NSImage?

    static let height: CGFloat = 110

    init(item: ClipboardItem) {
        self.item = item
        _image = State(initialValue: ThumbnailCache.cached(item.id))
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04))
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 18))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .task(id: item.id) {
            guard image == nil else { return }
            image = await ThumbnailCache.load(item)
        }
    }
}

enum ThumbnailCache {
    private static let cache: NSCache<NSNumber, NSImage> = {
        let c = NSCache<NSNumber, NSImage>()
        c.countLimit = 400
        return c
    }()

    static func cached(_ id: Int) -> NSImage? { cache.object(forKey: NSNumber(value: id)) }

    /// Decodifica em background, já reduzido ao tamanho exibido (retina).
    static func load(_ item: ClipboardItem) async -> NSImage? {
        if let hit = cached(item.id) { return hit }
        let id = item.id, content = item.content
        return await Task.detached(priority: .userInitiated) {
            decode(id: id, base64: content)
        }.value
    }

    /// Pré-aquece o cache após carregar o histórico, para o scroll já encontrar tudo pronto.
    static func prewarm(_ items: [ClipboardItem]) {
        let pending = items.filter { $0.contentType == "image" && cached($0.id) == nil }
            .map { ($0.id, $0.content) }
        guard !pending.isEmpty else { return }
        Task.detached(priority: .utility) {
            for (id, content) in pending { _ = decode(id: id, base64: content) }
        }
    }

    /// Imagem completa (para compartilhar), sem cache.
    static func fullImage(for item: ClipboardItem) -> NSImage? {
        guard let data = Data(base64Encoded: item.content) else { return nil }
        return NSImage(data: data)
    }

    private static func decode(id: Int, base64: String) -> NSImage? {
        if let hit = cached(id) { return hit }
        guard let data = Data(base64Encoded: base64),
              let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 800,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
        cache.setObject(img, forKey: NSNumber(value: id))
        return img
    }
}

// ── Preview text ──────────────────────────────────────────────────────────────
// Textos de até centenas de KB: só os primeiros caracteres vão pro layout.

private func previewText(_ s: String) -> String {
    s.count > 300 ? String(s.prefix(300)) : s
}

// ── Relative time ─────────────────────────────────────────────────────────────

private let isoFractional: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
}()
private let isoPlain: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f
}()

private func relativeTime(_ iso: String) -> String {
    guard let date = isoFractional.date(from: iso) ?? isoPlain.date(from: iso) else { return "" }
    let diff = Int(Date().timeIntervalSince(date))
    if diff < 60   { return "agora" }
    if diff < 3600 { return "\(diff / 60)m" }
    if diff < 86400 { return "\(diff / 3600)h" }
    return "\(diff / 86400)d"
}
