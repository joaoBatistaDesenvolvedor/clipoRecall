import AppKit
import Foundation

@MainActor
final class ScreenshotManager {
    static let shared = ScreenshotManager()
    private var isCapturing = false
    private init() {}

    func captureInteractive() {
        guard !isCapturing else { return }

        // Verifica permissão de gravação de tela antes de capturar.
        // CGRequestScreenCaptureAccess: mostra dialog na 1ª vez, abre Ajustes se já negado.
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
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
        task.arguments = ["-i", tmpPath]   // -i = interativo (arrastar ou clicar janela)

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
