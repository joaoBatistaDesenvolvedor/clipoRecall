import Foundation
import AppKit

final class ClipboardViewModel: ObservableObject {
    @Published var items: [ClipboardItem] = []
    @Published var searchText: String = ""
    @Published var selectedId: Int?
    /// Só muda via teclado/reset — a lista rola apenas quando isso muda (hover não rola).
    @Published var scrollTarget: Int?

    // ── Pastas ────────────────────────────────────────────────────────────────
    @Published var folders: [Folder] = []
    /// nil = "Tudo"
    @Published var currentFolder: Int?
    /// Campo "Nova pasta" aberto na barra de pastas
    @Published var isCreatingFolder = false
    /// Item a mover para a pasta que está sendo criada (via menu "Nova pasta…" do item)
    var pendingMoveItemId: Int?
    /// Algum campo de nome de pasta com foco — o painel não intercepta ⏎/Esc/setas
    @Published var isEditingFolderName = false

    var pinnedItems: [ClipboardItem] { filtered.filter(\.pinned) }
    var recentItems: [ClipboardItem] { filtered.filter { !$0.pinned } }
    var allVisible:  [ClipboardItem] { pinnedItems + recentItems }

    private var filtered: [ClipboardItem] {
        var base = items
        if let folder = currentFolder { base = base.filter { $0.folderId == folder } }
        guard !searchText.isEmpty else { return base }
        // Imagens são base64 — não faz sentido (e é caro) buscar texto nelas.
        return base.filter { $0.contentType != "image" && $0.content.localizedCaseInsensitiveContains(searchText) }
    }

    func count(inFolder id: Int) -> Int { items.reduce(0) { $0 + ($1.folderId == id ? 1 : 0) } }

    func folderName(_ id: Int?) -> String? {
        guard let id else { return nil }
        return folders.first { $0.id == id }?.name
    }

    // ── Load ──────────────────────────────────────────────────────────────────

    func load() {
        Task { @MainActor in
            let fetched = await HistoryStore.shared.fetchHistory(limit: 300)
            self.folders = await HistoryStore.shared.fetchFolders()
            if let f = self.currentFolder, !self.folders.contains(where: { $0.id == f }) {
                self.currentFolder = nil
            }
            self.items = fetched
            ThumbnailCache.prewarm(fetched)
            if self.selectedId == nil || !self.items.contains(where: { $0.id == self.selectedId }) {
                self.selectFirst()
            }
        }
    }

    // ── Actions ───────────────────────────────────────────────────────────────

    func delete(_ id: Int) {
        Task {
            await HistoryStore.shared.deleteItem(id: id)
            await MainActor.run { self.items.removeAll { $0.id == id } }
        }
    }

    func togglePin(_ id: Int) {
        Task {
            guard let updated = await HistoryStore.shared.togglePin(id: id) else { return }
            await MainActor.run {
                if let idx = self.items.firstIndex(where: { $0.id == id }) {
                    self.items[idx] = updated
                }
                self.items = self.items.filter(\.pinned) + self.items.filter { !$0.pinned }
            }
        }
    }

    func clearHistory() {
        Task {
            await HistoryStore.shared.clearHistory()
            await MainActor.run { self.items.removeAll { !$0.pinned && $0.folderId == nil } }
        }
    }

    // ── Folder actions ────────────────────────────────────────────────────────

    func selectFolder(_ id: Int?) {
        currentFolder = id
        selectFirst()
    }

    /// Tab / ⇧Tab no painel: Tudo → pasta 1 → pasta 2 → … → Tudo
    func cycleFolder(forward: Bool) {
        let order: [Int?] = [nil] + folders.map { Optional($0.id) }
        let idx = order.firstIndex(where: { $0 == currentFolder }) ?? 0
        let next = (idx + (forward ? 1 : -1) + order.count) % order.count
        selectFolder(order[next])
    }

    func startNewFolder(moving itemId: Int? = nil) {
        pendingMoveItemId = itemId
        isCreatingFolder = true
    }

    func createFolder(named raw: String) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let moving = pendingMoveItemId
        pendingMoveItemId = nil
        isCreatingFolder = false
        guard !name.isEmpty else { return }
        Task { @MainActor in
            guard let folder = await HistoryStore.shared.createFolder(name: name) else { return }
            self.folders.append(folder)
            if let moving { self.move(moving, to: folder.id) }
        }
    }

    func cancelNewFolder() {
        pendingMoveItemId = nil
        isCreatingFolder = false
    }

    func renameFolder(_ id: Int, to raw: String) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let idx = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[idx].name = name
        Task { await HistoryStore.shared.renameFolder(id: id, name: name) }
    }

    func deleteFolder(_ id: Int) {
        folders.removeAll { $0.id == id }
        for i in items.indices where items[i].folderId == id { items[i].folderId = nil }
        if currentFolder == id { selectFolder(nil) }
        Task { await HistoryStore.shared.deleteFolder(id: id) }
    }

    func move(_ itemId: Int, to folderId: Int?) {
        guard let idx = items.firstIndex(where: { $0.id == itemId }) else { return }
        items[idx].folderId = folderId
        // Saiu da pasta que está aberta → some da lista; mantém uma seleção válida
        if !allVisible.contains(where: { $0.id == selectedId }) { selectFirst() }
        Task { await HistoryStore.shared.moveItem(id: itemId, toFolder: folderId) }
    }

    // ── Keyboard navigation ───────────────────────────────────────────────────

    func selectFirst() {
        selectedId = allVisible.first?.id
        scrollTarget = selectedId
    }

    func selectNext() {
        let all = allVisible
        guard !all.isEmpty else { return }
        if let id = selectedId, let idx = all.firstIndex(where: { $0.id == id }) {
            selectedId = all[min(idx + 1, all.count - 1)].id
        } else {
            selectedId = all.first?.id
        }
        scrollTarget = selectedId
    }

    func selectPrevious() {
        let all = allVisible
        guard !all.isEmpty else { return }
        if let id = selectedId, let idx = all.firstIndex(where: { $0.id == id }) {
            selectedId = all[max(idx - 1, 0)].id
        } else {
            selectedId = all.first?.id
        }
        scrollTarget = selectedId
    }

    func selectedItem() -> ClipboardItem? {
        guard let id = selectedId else { return nil }
        return items.first { $0.id == id }
    }
}
