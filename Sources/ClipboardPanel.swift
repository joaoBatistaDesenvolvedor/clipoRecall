import AppKit
import SwiftUI

final class ClipboardPanel: NSPanel {
    private let viewModel: ClipboardViewModel

    init(viewModel: ClipboardViewModel) {
        self.viewModel = viewModel
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 621, height: 560),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        configure()
    }

    private func configure() {
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        // Botões do macOS ficariam sobre a barra de pastas; o painel tem seu próprio ✕
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(b)?.isHidden = true
        }
        level = .floating
        collectionBehavior = [.canJoinAllSpaces]
        isOpaque = true
        backgroundColor = NSColor.windowBackgroundColor
        hasShadow = true

        let root = ClipboardHistoryView()
            .environmentObject(viewModel)
            .environmentObject(LicenseManager.shared)
        contentView = NSHostingView(rootView: root)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // ── Keyboard navigation (↑ ↓ Return Esc) ─────────────────────────────────
    // Intercepta antes do TextField de busca consumir as setas.

    override func sendEvent(_ event: NSEvent) {
        // Digitando nome de pasta: ⏎/Esc/setas são do campo de texto
        if event.type == .keyDown, viewModel.isEditingFolderName {
            super.sendEvent(event); return
        }
        // Tab / ⇧Tab: troca de pasta (Tudo → pastas → Tudo)
        if event.type == .keyDown, event.keyCode == 48,
           event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
            viewModel.cycleFolder(forward: !event.modifierFlags.contains(.shift)); return
        }
        if event.type == .keyDown,
           event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
            switch event.keyCode {
            case 125: // ↓
                viewModel.selectNext(); return
            case 126: // ↑
                viewModel.selectPrevious(); return
            case 36, 76: // Return / Enter
                if let item = viewModel.selectedItem() {
                    AppDelegate.shared?.performPaste(item: item)
                }
                return
            case 53: // Esc
                AppDelegate.shared?.hidePanel(); return
            default:
                break
            }
        }
        super.sendEvent(event)
    }

    func showCentered() {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let sf = screen.visibleFrame
        let w: CGFloat = 621, h: CGFloat = 560
        let x = sf.origin.x + (sf.width  - w) / 2
        let y = sf.origin.y + (sf.height - h) / 2 + 30
        setFrame(NSRect(x: x, y: y, width: w, height: h), display: true)
        makeKeyAndOrderFront(nil)
        NSApp.activate()
        viewModel.load()
        viewModel.currentFolder = nil
        viewModel.cancelNewFolder()
        viewModel.searchText = ""
    }
}
