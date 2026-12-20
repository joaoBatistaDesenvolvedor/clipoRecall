import AppKit
import Foundation
import CoreGraphics
import os

/// Screenshot sem nenhuma permissão: o usuário usa o atalho NATIVO do macOS
/// "Copiar imagem da área selecionada" (configurado como ⌃⌘S). O ClipRecall só observa:
/// quando o `screencaptureui` abre, acompanha o arrasto do mouse e espera a imagem
/// chegar no clipboard — então abre o editor exatamente sobre a área capturada.
@MainActor
final class ScreenshotManager {
    static let shared = ScreenshotManager()
    private let log = Logger(subsystem: "com.local.cliprecall", category: "screenshot")

    private var pollTimer: Timer?
    private var baselineChangeCount = 0
    private var previousApp: NSRunningApplication?
    private var captureUIRunning = false
    private var stopAfter: Date?
    private var sessionStart = Date()
    private var tickCount = 0
    private var seenFiles = Set<String>()

    // Rastreamento do arrasto (posição global do mouse — não precisa de permissão)
    private var mouseWasDown = false
    private var dragStart: NSPoint?
    private var dragEnd: NSPoint?

    private init() {}

    // ── Observação do screencaptureui ─────────────────────────────────────────

    private var runningAppsObservation: NSKeyValueObservation?

    func startWatching() {
        // screencaptureui é processo de fundo: não gera didLaunchApplicationNotification,
        // mas aparece em runningApplications (observável via KVO).
        runningAppsObservation = NSWorkspace.shared.observe(\.runningApplications, options: [.initial]) { ws, _ in
            let running = ws.runningApplications.contains { $0.bundleIdentifier == "com.apple.screencaptureui" }
            DispatchQueue.main.async {
                let m = ScreenshotManager.shared
                if running && !m.captureUIRunning { m.captureUIDidLaunch() }
                else if !running && m.captureUIRunning { m.captureUIDidTerminate() }
            }
        }
    }

    private func captureUIDidLaunch() {
        log.notice("screencaptureui abriu")
        captureUIRunning = true
        stopAfter = nil
        let front = NSWorkspace.shared.frontmostApplication
        if front != NSRunningApplication.current { previousApp = front }
        SnipController.closeCurrent()
        AppDelegate.shared?.hidePanel()
        beginSession()
    }

    private func captureUIDidTerminate() {
        captureUIRunning = false
        // A imagem pode chegar no clipboard logo depois; o arquivo (⌘⇧4) só é gravado
        // quando a miniatura flutuante some — por isso a janela maior.
        stopAfter = Date().addingTimeInterval(8)
    }

    private func beginSession() {
        // screencaptureui pode sair e voltar (miniatura flutuante) no meio da mesma captura:
        // se a sessão ainda está ativa, mantém o arrasto já registrado.
        guard pollTimer == nil else { return }
        baselineChangeCount = NSPasteboard.general.changeCount
        mouseWasDown = NSEvent.pressedMouseButtons & 1 == 1
        dragStart = nil
        dragEnd = nil
        sessionStart = Date().addingTimeInterval(-1)
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { _ in
            MainActor.assumeIsolated { ScreenshotManager.shared.tick() }
        }
    }

    private func tick() {
        trackMouse()

        let pb = NSPasteboard.general
        if pb.changeCount != baselineChangeCount {
            baselineChangeCount = pb.changeCount
            // Ignora o que o próprio ClipRecall copiou (editor ⏎/Copiar, colar do histórico)
            if !pb.isFromClipRecall, let image = NSImage(pasteboard: pb) { present(image, source: "clipboard") }
        }

        // ⌘⇧4 salva em arquivo: procura captura nova na pasta de screenshots (4×/s)
        tickCount += 1
        if tickCount % 15 == 0, let url = newScreenshotFile(), let image = NSImage(contentsOf: url) {
            present(image, source: "arquivo")
        }

        if !captureUIRunning, let stop = stopAfter, Date() > stop { stopPolling() }
    }

    private func present(_ image: NSImage, source: String) {
        let selection = selectionRect()
        log.notice("Screenshot recebido (\(source, privacy: .public)); seleção conhecida=\(selection != nil, privacy: .public)")
        SnipController.show(image: image, selection: selection, previousApp: previousApp)
        dragStart = nil
        dragEnd = nil
    }

    private func newScreenshotFile() -> URL? {
        let keys: [URLResourceKey] = [.creationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: Self.screenshotFolder(), includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        else { return nil }
        let exts: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "pdf"]
        let fresh = files.filter { url in
            guard exts.contains(url.pathExtension.lowercased()), !seenFiles.contains(url.path),
                  let created = try? url.resourceValues(forKeys: Set(keys)).creationDate else { return false }
            return created >= sessionStart
        }
        guard let newest = fresh.max(by: {
            ((try? $0.resourceValues(forKeys: Set(keys)).creationDate) ?? .distantPast)
                < ((try? $1.resourceValues(forKeys: Set(keys)).creationDate) ?? .distantPast)
        }) else { return nil }
        fresh.forEach { seenFiles.insert($0.path) }
        return newest
    }

    static func screenshotFolder() -> URL {
        if let custom = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") {
            let url = URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }

    /// Captura em andamento (seleção nativa aberta ou editor na tela): a imagem crua
    /// não vai pro histórico — só a versão final, quando o usuário clica em Copiar.
    var isCapturing: Bool { pollTimer != nil || SnipController.isOpen }

    private func trackMouse() {
        let down = NSEvent.pressedMouseButtons & 1 == 1
        let loc = NSEvent.mouseLocation
        if down && !mouseWasDown { dragStart = loc }
        if down { dragEnd = loc }
        mouseWasDown = down
    }

    private func selectionRect() -> NSRect? {
        guard let a = dragStart, let b = dragEnd else { return nil }
        let r = NSRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        return r.width >= 4 && r.height >= 4 ? r : nil
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
        stopAfter = nil
    }

    // ── Pelo menu: abre a seleção nativa simulando ⌃⌘S (exige Acessibilidade) ──

    func captureInteractive() {
        guard EventPermission.ensure() else { return }
        AppDelegate.shared?.hidePanel()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            let src = CGEventSource(stateID: .hidSystemState)
            let dn = CGEvent(keyboardEventSource: src, virtualKey: 0x01, keyDown: true)  // kVK_ANSI_S
            let up = CGEvent(keyboardEventSource: src, virtualKey: 0x01, keyDown: false)
            dn?.flags = [.maskControl, .maskCommand]
            up?.flags = [.maskControl, .maskCommand]
            dn?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }
    }
}

// ── Marca no clipboard: "isto foi escrito pelo próprio ClipRecall" ──────────

extension NSPasteboard.PasteboardType {
    static let clipRecallOwn = NSPasteboard.PasteboardType("com.local.cliprecall.own")
}

extension NSPasteboard {
    var isFromClipRecall: Bool { types?.contains(.clipRecallOwn) ?? false }
    func markAsClipRecall() { setData(Data(), forType: .clipRecallOwn) }
}

// ── Permissão para simular teclas (Acessibilidade) ────────────────────────────

enum EventPermission {
    private static let log = Logger(subsystem: "com.local.cliprecall", category: "permission")

    /// true se já pode postar CGEvents; senão mostra o pedido do macOS (uma vez) e retorna false.
    @discardableResult
    static func ensure() -> Bool {
        if CGPreflightPostEventAccess() { return true }
        log.notice("Sem permissão de Acessibilidade — solicitando")
        CGRequestPostEventAccess()
        return false
    }
}
