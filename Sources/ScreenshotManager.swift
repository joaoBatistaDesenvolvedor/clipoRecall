import AppKit
import Foundation
import CoreGraphics

@MainActor
final class ScreenshotManager {
    static let shared = ScreenshotManager()
    private var isCapturing = false
    private init() {}

    func captureInteractive() {
        guard !isCapturing else { return }

        // Pede permissão agora se ainda não foi concedida
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
            // Abre Settings diretamente na aba certa para o usuário ativar
            NSWorkspace.shared.open(
                URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
            )
            return
        }

        isCapturing = true
        AppDelegate.shared?.hidePanel()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            self.runScreencapture()
        }
    }

    private func runScreencapture() {
        let tmpPath = "/tmp/cliprecall_shot_\(UUID().uuidString).png"
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-i", tmpPath]

        task.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                defer { self?.isCapturing = false }
                let fm = FileManager.default
                guard fm.fileExists(atPath: tmpPath),
                      let image = NSImage(contentsOfFile: tmpPath) else { return }
                try? fm.removeItem(atPath: tmpPath)
                AnnotationWindowController.show(image: image)
            }
        }

        try? task.run()
    }
}
