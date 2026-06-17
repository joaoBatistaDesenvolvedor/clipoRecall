import AppKit
import Foundation
import CoreGraphics

@MainActor
final class ScreenshotManager {
    static let shared = ScreenshotManager()
    private var isCapturing = false
    private var baselineChangeCount = 0
    private var pollTimer: Timer?
    private init() {}

    func captureInteractive() {
        guard !isCapturing else { return }
        isCapturing = true
        AppDelegate.shared?.hidePanel()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            self.triggerSystemScreenshot()
        }
    }

    // Simula ⌃⌘⇧4 — atalho nativo do macOS: seleção interativa → copia para clipboard
    // Não usa subprocess screencapture, então não precisa de TCC ScreenCapture no ClipRecall
    private func triggerSystemScreenshot() {
        baselineChangeCount = NSPasteboard.general.changeCount

        let src = CGEventSource(stateID: .hidSystemState)
        let key4 = CGKeyCode(0x15)  // kVK_ANSI_4
        let flags: CGEventFlags = [.maskControl, .maskCommand, .maskShift]

        let dn = CGEvent(keyboardEventSource: src, virtualKey: key4, keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: key4, keyDown: false)
        dn?.flags = flags
        up?.flags = flags
        dn?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)

        startPolling()
    }

    private func startPolling() {
        var ticks = 0
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] timer in
            DispatchQueue.main.async {
                guard let self else { timer.invalidate(); return }
                ticks += 1

                let pb = NSPasteboard.general
                if pb.changeCount != self.baselineChangeCount,
                   let image = NSImage(pasteboard: pb) {
                    timer.invalidate()
                    self.pollTimer = nil
                    self.isCapturing = false
                    AnnotationWindowController.show(image: image)
                    return
                }

                if ticks > 240 {
                    timer.invalidate()
                    self.pollTimer = nil
                    self.isCapturing = false
                }
            }
        }
    }
}
