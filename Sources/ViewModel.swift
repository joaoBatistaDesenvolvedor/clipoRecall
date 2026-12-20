import Foundation
import AppKit

final class ClipboardViewModel: ObservableObject {
    @Published var items: [ClipboardItem] = []
    @Published var searchText: String = ""
    @Published var selectedId: Int?
    /// Só muda via teclado/reset — a lista rola apenas quando isso muda (hover não rola).
    @Published var scrollTarget: Int?

    var pinnedItems: [ClipboardItem] { filtered.filter(\.pinned) }
    var recentItems: [ClipboardItem] { filtered.filter { !$0.pinned } }
    var allVisible:  [ClipboardItem] { pinnedItems + recentItems }

    private var filtered: [ClipboardItem] {
        guard !searchText.isEmpty else { return items }
        // Imagens são base64 — não faz sentido (e é caro) buscar texto nelas.
        return items.filter { $0.contentType != "image" && $0.content.localizedCaseInsensitiveContains(searchText) }
    }

    // ── Load ──────────────────────────────────────────────────────────────────

    func load() {
        Task { @MainActor in
            let fetched = await HistoryStore.shared.fetchHistory(limit: 300)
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
            await MainActor.run { self.items.removeAll { !$0.pinned } }
        }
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
