import SwiftUI
import AppKit

// ══════════════════════════════════════════════════════════════════════════════
// Snip editor: a captura reaparece exatamente onde foi selecionada, com borda
// tracejada e uma barra de ferramentas flutuante logo abaixo (estilo Snipping Tool).
// Dois NSPanels opacos (imagem + barra como child window) — sem janelas transparentes.
// ══════════════════════════════════════════════════════════════════════════════

// ── Tool ──────────────────────────────────────────────────────────────────────

enum DrawingTool: CaseIterable, Identifiable {
    case pen, highlighter, arrow, rectangle, text, eraser

    var id: Self { self }

    var icon: String {
        switch self {
        case .pen:         return "pencil.tip"
        case .highlighter: return "highlighter"
        case .arrow:       return "arrow.up.right"
        case .rectangle:   return "rectangle"
        case .text:        return "textformat"
        case .eraser:      return "eraser"
        }
    }

    var label: String {
        switch self {
        case .pen:         return "Caneta (P)"
        case .highlighter: return "Marca-texto (M)"
        case .arrow:       return "Seta (A)"
        case .rectangle:   return "Retângulo (R)"
        case .text:        return "Texto (T)"
        case .eraser:      return "Borracha (E)"
        }
    }

    var shortcut: String {
        switch self {
        case .pen: return "p"; case .highlighter: return "m"; case .arrow: return "a"
        case .rectangle: return "r"; case .text: return "t"; case .eraser: return "e"
        }
    }
}

// ── Annotation ────────────────────────────────────────────────────────────────

private let textFont = NSFont.boldSystemFont(ofSize: 18)

struct Annotation: Identifiable {
    let id = UUID()
    var tool:      DrawingTool
    var start:     CGPoint   = .zero
    var end:       CGPoint   = .zero
    var points:    [CGPoint] = []
    var text:      String    = ""
    var color:     Color     = .red
    var lineWidth: CGFloat   = 3

    var drawColor: Color { tool == .highlighter ? color.opacity(0.4) : color }

    /// Caminho do traço (coordenadas do canvas, Y para baixo). nil para texto.
    var strokePath: CGPath? {
        let p = CGMutablePath()
        switch tool {
        case .pen, .highlighter:
            guard points.count > 1 else { return nil }
            p.addLines(between: points)
        case .arrow:
            p.move(to: start); p.addLine(to: end)
            let angle   = atan2(end.y - start.y, end.x - start.x)
            let headLen = max(14, lineWidth * 4)
            let spread: CGFloat = .pi / 6
            p.move(to: end)
            p.addLine(to: CGPoint(x: end.x - headLen * cos(angle - spread),
                                  y: end.y - headLen * sin(angle - spread)))
            p.move(to: end)
            p.addLine(to: CGPoint(x: end.x - headLen * cos(angle + spread),
                                  y: end.y - headLen * sin(angle + spread)))
        case .rectangle:
            p.addRect(CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                             width: abs(end.x - start.x), height: abs(end.y - start.y)))
        case .text, .eraser:
            return nil
        }
        return p
    }

    var textBounds: CGRect {
        let size = NSAttributedString(string: text, attributes: [.font: textFont]).size()
        return CGRect(x: start.x, y: start.y - size.height / 2, width: size.width, height: size.height)
    }

    func hit(_ point: CGPoint, tolerance: CGFloat = 6) -> Bool {
        if tool == .text { return textBounds.insetBy(dx: -tolerance, dy: -tolerance).contains(point) }
        guard let path = strokePath else { return false }
        return path.copy(strokingWithWidth: lineWidth + tolerance * 2,
                         lineCap: .round, lineJoin: .round, miterLimit: 10)
            .contains(point)
    }
}

// ── Model ─────────────────────────────────────────────────────────────────────

final class SnipModel: ObservableObject {
    let image: NSImage

    @Published var annotations: [Annotation] = []
    @Published var current: Annotation?
    @Published var tool: DrawingTool = .pen
    @Published var penColor: Color = .red
    @Published var highlightColor: Color = .yellow
    @Published var thick = false
    @Published var pendingTextPos: CGPoint?
    @Published var pendingText = ""
    @Published private var undoStack: [[Annotation]] = []
    @Published private var redoStack: [[Annotation]] = []

    var canvasSize: CGSize = .zero
    var onClose: () -> Void = {}

    init(image: NSImage) { self.image = image }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var isEditingText: Bool { pendingTextPos != nil }

    var activeColor: Color {
        get { tool == .highlighter ? highlightColor : penColor }
        set { if tool == .highlighter { highlightColor = newValue } else { penColor = newValue } }
    }

    var lineWidth: CGFloat {
        tool == .highlighter ? (thick ? 26 : 16) : (thick ? 6 : 3)
    }

    func select(_ t: DrawingTool) {
        flushText()
        tool = t
    }

    // ── History ───────────────────────────────────────────────────────────────

    private func mutate(_ change: () -> Void) {
        undoStack.append(annotations)
        redoStack.removeAll()
        change()
    }

    func undo() {
        flushText()
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = prev
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
    }

    func clearAll() {
        flushText()
        guard !annotations.isEmpty else { return }
        mutate { annotations.removeAll() }
    }

    // ── Gestures ──────────────────────────────────────────────────────────────

    func dragChanged(start: CGPoint, location: CGPoint) {
        switch tool {
        case .text:
            break
        case .eraser:
            erase(at: location)
        case .pen, .highlighter:
            if current == nil {
                current = Annotation(tool: tool, start: start, end: location, points: [start, location],
                                     color: activeColor, lineWidth: lineWidth)
            } else {
                current?.points.append(location)
                current?.end = location
            }
        case .arrow, .rectangle:
            current = Annotation(tool: tool, start: start, end: location,
                                 color: activeColor, lineWidth: lineWidth)
        }
    }

    func dragEnded(start: CGPoint, location: CGPoint) {
        if tool == .text {
            flushText()
            pendingTextPos = location
            pendingText = ""
            return
        }
        defer { current = nil }
        guard let ann = current else { return }
        if ann.tool == .arrow || ann.tool == .rectangle,
           hypot(ann.end.x - ann.start.x, ann.end.y - ann.start.y) < 3 { return }
        mutate { annotations.append(ann) }
    }

    private func erase(at point: CGPoint) {
        guard let idx = annotations.lastIndex(where: { $0.hit(point) }) else { return }
        mutate { _ = annotations.remove(at: idx) }
    }

    func commitText() {
        defer { pendingTextPos = nil; pendingText = "" }
        guard let pos = pendingTextPos,
              !pendingText.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        var ann = Annotation(tool: .text, start: pos, end: pos, color: penColor)
        ann.text = pendingText
        mutate { annotations.append(ann) }
    }

    func cancelText() { pendingTextPos = nil; pendingText = "" }

    func flushText() { if isEditingText { commitText() } }

    // ── Output ────────────────────────────────────────────────────────────────

    func copyAndClose() {
        flushText()
        guard let rendered = render() else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([rendered])
        pb.markAsClipRecall()   // não reabrir o editor nem duplicar no histórico
        if let b64 = compressToBase64(rendered) {
            Task { await HistoryStore.shared.addItem(content: b64, contentType: "image") }
        }
        onClose()
    }

    /// Salva PNG na pasta de screenshots do macOS (padrão: Mesa) e fecha.
    func saveAndClose() {
        flushText()
        guard let rendered = render(),
              let tiff = rendered.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { return }
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd 'às' HH.mm.ss"
        let url = screenshotFolder().appendingPathComponent("ClipRecall \(fmt.string(from: Date())).png")
        do {
            try png.write(to: url)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            NSLog("ClipRecall: falha ao salvar screenshot: %@", error.localizedDescription)
            return
        }
        onClose()
    }

    private func screenshotFolder() -> URL {
        if let custom = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") {
            let url = URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }

    /// Screenshot + anotações em resolução nativa (pixels), via CoreGraphics.
    func render() -> NSImage? {
        guard canvasSize.width > 0, canvasSize.height > 0,
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let pixW = cg.width, pixH = cg.height

        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: pixW, height: pixH,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }

        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: pixW, height: pixH))

        // Espaço do canvas: origem no topo-esquerdo, Y para baixo
        ctx.translateBy(x: 0, y: CGFloat(pixH))
        ctx.scaleBy(x: CGFloat(pixW) / canvasSize.width, y: -CGFloat(pixH) / canvasSize.height)

        for ann in annotations { drawCG(ann, ctx: ctx) }

        guard let out = ctx.makeImage() else { return nil }
        return NSImage(cgImage: out, size: canvasSize)
    }

    private func drawCG(_ ann: Annotation, ctx: CGContext) {
        if ann.tool == .text {
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: ann.text,
                attributes: [.font: textFont, .foregroundColor: NSColor(ann.color)]))
            var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
            CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
            ctx.saveGState()
            // Centro vertical em start.y (igual ao anchor .leading do Canvas SwiftUI)
            ctx.translateBy(x: ann.start.x, y: ann.start.y + (ascent - descent) / 2)
            ctx.scaleBy(x: 1, y: -1)
            ctx.setShadow(offset: CGSize(width: 1, height: -1), blur: 2,
                          color: CGColor(gray: 0, alpha: 0.5))
            ctx.textPosition = .zero
            CTLineDraw(line, ctx)
            ctx.restoreGState()
            return
        }
        guard let path = ann.strokePath else { return }
        ctx.saveGState()
        ctx.setStrokeColor(NSColor(ann.drawColor).cgColor)
        ctx.setLineWidth(ann.lineWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func compressToBase64(_ img: NSImage) -> String? {
        let maxDim: CGFloat = 1200
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let scale = min(maxDim / w, maxDim / h, 1.0)
        let size = NSSize(width: max(floor(w * scale), 1), height: max(floor(h * scale), 1))
        let thumb = NSImage(size: size, flipped: false) { rect in
            img.draw(in: rect, from: .zero, operation: .copy, fraction: 1)
            return true
        }
        guard let tiff = thumb.tiffRepresentation,
              let jpeg = NSBitmapImageRep(data: tiff)?
                .representation(using: .jpeg, properties: [.compressionFactor: 0.85])
        else { return nil }
        return jpeg.base64EncodedString()
    }
}

// ── Canvas View (janela da imagem) ────────────────────────────────────────────

struct SnipCanvasView: View {
    @ObservedObject var model: SnipModel
    @FocusState private var textFocused: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Image(nsImage: model.image)
                    .resizable()
                    .frame(width: geo.size.width, height: geo.size.height)

                Canvas { ctx, _ in
                    for ann in model.annotations { draw(ann, in: ctx) }
                    if let cur = model.current { draw(cur, in: ctx) }
                }

                if let pos = model.pendingTextPos {
                    TextField("Texto…", text: $model.pendingText)
                        .textFieldStyle(.plain)
                        .font(Font(textFont))
                        .foregroundStyle(model.penColor)
                        .shadow(color: .black.opacity(0.5), radius: 2)
                        .fixedSize()
                        .focused($textFocused)
                        .offset(x: pos.x, y: pos.y - 11)
                        .onSubmit { model.commitText() }
                        .onAppear { textFocused = true }
                }

                selectionBorder
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in model.dragChanged(start: v.startLocation, location: v.location) }
                    .onEnded   { v in model.dragEnded(start: v.startLocation, location: v.location) }
            )
            .onHover { inside in
                if inside { cursor(for: model.tool).set() } else { NSCursor.arrow.set() }
            }
            .onChange(of: model.tool) { _, t in cursor(for: t).set() }
            .onAppear { model.canvasSize = geo.size }
            .onChange(of: geo.size) { _, s in model.canvasSize = s }
        }
    }

    /// Borda tracejada branca sobre contorno escuro (visível em qualquer fundo) + cantos.
    private var selectionBorder: some View {
        ZStack {
            Rectangle().strokeBorder(Color.black.opacity(0.6), lineWidth: 1.5)
            Rectangle().strokeBorder(Color.white, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            GeometryReader { g in
                let s = g.size, l: CGFloat = 14
                Path { p in
                    for (x, y, dx, dy) in [(0.0, 0.0, 1.0, 1.0), (s.width, 0, -1, 1),
                                           (0, s.height, 1, -1), (s.width, s.height, -1, -1)] {
                        p.move(to: CGPoint(x: x + dx * l, y: y))
                        p.addLine(to: CGPoint(x: x, y: y))
                        p.addLine(to: CGPoint(x: x, y: y + dy * l))
                    }
                }
                .stroke(Color.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .shadow(color: .black.opacity(0.5), radius: 1)
            }
        }
        .allowsHitTesting(false)
    }

    private func cursor(for tool: DrawingTool) -> NSCursor {
        switch tool {
        case .text:   return .iBeam
        case .eraser: return .pointingHand
        default:      return .crosshair
        }
    }

    private func draw(_ ann: Annotation, in ctx: GraphicsContext) {
        if ann.tool == .text {
            ctx.drawLayer { layer in
                layer.addFilter(.shadow(color: .black.opacity(0.6), radius: 2, x: 1, y: 1))
                let t = layer.resolve(Text(ann.text).font(Font(textFont)).foregroundStyle(ann.color))
                layer.draw(t, at: ann.start, anchor: .leading)
            }
            return
        }
        guard let path = ann.strokePath else { return }
        ctx.stroke(Path(path), with: .color(ann.drawColor),
                   style: StrokeStyle(lineWidth: ann.lineWidth, lineCap: .round, lineJoin: .round))
    }
}

// ── Toolbar View (janela flutuante) ───────────────────────────────────────────

struct SnipToolbarView: View {
    @ObservedObject var model: SnipModel

    private let palette: [(Color, String)] = [
        (.red, "Vermelho"), (.yellow, "Amarelo"), (.green, "Verde"),
        (.blue, "Azul"), (.white, "Branco"), (.black, "Preto"),
    ]

    var body: some View {
        HStack(spacing: 4) {
            Button { model.copyAndClose() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "doc.on.doc")
                    Text("Copiar")
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .frame(height: 28)
            }
            .buttonStyle(ToolbarButtonStyle(kind: .prominent))
            .help("Copiar e fechar (⏎ ou ⌘C)")

            separator

            ForEach(DrawingTool.allCases) { tool in
                iconButton(tool.icon, help: tool.label, active: model.tool == tool) {
                    model.select(tool)
                }
            }

            separator

            ForEach(palette, id: \.1) { color, name in
                Button { model.activeColor = color } label: {
                    Circle()
                        .fill(color)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.3), lineWidth: 0.5))
                        .overlay(
                            Circle()
                                .strokeBorder(model.activeColor == color ? Color.accentColor : .clear,
                                              lineWidth: 2)
                                .padding(-3)
                        )
                        .frame(width: 22, height: 28)
                }
                .buttonStyle(ToolbarButtonStyle(kind: .swatch))
                .help(name)
            }

            iconButton("lineweight", help: model.thick ? "Traço fino" : "Traço grosso",
                       active: model.thick) { model.thick.toggle() }

            separator

            iconButton("arrow.uturn.backward", help: "Desfazer (⌘Z)") { model.undo() }
                .disabled(!model.canUndo)
            iconButton("arrow.uturn.forward", help: "Refazer (⇧⌘Z)") { model.redo() }
                .disabled(!model.canRedo)
            iconButton("trash", help: "Apagar todas as anotações") { model.clearAll() }
                .disabled(model.annotations.isEmpty)

            separator

            iconButton("square.and.arrow.down", help: "Salvar PNG (⌘S)") { model.saveAndClose() }
            iconButton("xmark", help: "Fechar (Esc)") { model.onClose() }
        }
        .padding(.horizontal, 8)
        .frame(height: 44)
        .fixedSize()
    }

    private var separator: some View {
        Rectangle().fill(Color.primary.opacity(0.15)).frame(width: 1, height: 20).padding(.horizontal, 4)
    }

    private func iconButton(_ name: String, help: String, active: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 13, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? Color.accentColor : .primary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(ToolbarButtonStyle(kind: active ? .active : .icon))
        .help(help)
    }
}

// ── Button style com hover ────────────────────────────────────────────────────

struct ToolbarButtonStyle: ButtonStyle {
    enum Kind { case icon, active, prominent, swatch }
    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        HoverBody(configuration: configuration, kind: kind)
    }

    private struct HoverBody: View {
        let configuration: Configuration
        let kind: Kind
        @State private var hovered = false
        @Environment(\.isEnabled) private var isEnabled

        private var hot: Bool { hovered && isEnabled }

        var body: some View {
            configuration.label
                .background(RoundedRectangle(cornerRadius: 6).fill(fill))
                .brightness(kind == .prominent && hot ? 0.08 : 0)
                .scaleEffect(scale)
                .opacity(isEnabled ? 1 : 0.35)
                .onHover { hovered = $0 }
                .animation(.easeOut(duration: 0.12), value: hovered)
                .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
        }

        private var fill: Color {
            switch kind {
            case .prominent: return .accentColor
            case .active:    return Color.accentColor.opacity(hot ? 0.25 : 0.15)
            case .icon:      return hot ? Color.primary.opacity(configuration.isPressed ? 0.16 : 0.1) : .clear
            case .swatch:    return .clear
            }
        }

        private var scale: CGFloat {
            if configuration.isPressed { return 0.92 }
            return kind == .swatch && hot ? 1.18 : 1
        }
    }
}

// ── Windows ───────────────────────────────────────────────────────────────────

/// Botões respondem ao primeiro clique mesmo com a janela não-key.
private final class FirstMouseHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class SnipImagePanel: NSPanel {
    weak var model: SnipModel?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let model, handleKey(event, model) { return }
        super.sendEvent(event)
    }

    private func handleKey(_ e: NSEvent, _ m: SnipModel) -> Bool {
        if m.isEditingText {
            if e.keyCode == 53 { m.cancelText(); return true }   // Esc cancela só o texto
            return false                                         // resto vai pro TextField
        }
        let mods = e.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = e.charactersIgnoringModifiers?.lowercased() ?? ""
        switch (mods, e.keyCode, key) {
        case ([], 53, _):              m.onClose()
        case ([], 36, _), ([], 76, _): m.copyAndClose()
        case ([.command], _, "c"):     m.copyAndClose()
        case ([.command], _, "s"):     m.saveAndClose()
        case ([.command], _, "z"):     m.undo()
        case ([.command, .shift], _, "z"): m.redo()
        case ([], 51, _), ([], 117, _): m.clearAll()             // Delete
        case ([], _, _):
            guard let t = DrawingTool.allCases.first(where: { $0.shortcut == key }) else { return false }
            m.select(t)
        default:
            return false
        }
        return true
    }
}

final class SnipController {
    private static var current: SnipController?

    private let model: SnipModel
    private let imagePanel: SnipImagePanel
    private let toolbarPanel: NSPanel
    private let previousApp: NSRunningApplication?

    static func closeCurrent() { current?.close() }
    static var isOpen: Bool { current != nil }

    /// - selection: retângulo (coords globais AppKit) que o usuário arrastou, se conhecido.
    static func show(image: NSImage, selection: NSRect?, previousApp: NSRunningApplication?) {
        current?.close()
        current = SnipController(image: image, selection: selection, previousApp: previousApp)
    }

    private init(image: NSImage, selection: NSRect?, previousApp: NSRunningApplication?) {
        self.model = SnipModel(image: image)
        self.previousApp = previousApp

        // ── Frame da imagem: exatamente onde foi capturada, ou centralizada ───
        let anchor = selection.map { NSPoint(x: $0.midX, y: $0.midY) } ?? NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(anchor) } ?? NSScreen.main ?? NSScreen.screens[0]
        let pixels: NSSize = {
            if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                return NSSize(width: cg.width, height: cg.height)
            }
            return image.size
        }()
        let pts = NSSize(width: pixels.width / screen.backingScaleFactor,
                         height: pixels.height / screen.backingScaleFactor)

        let imageFrame: NSRect
        if let sel = selection, abs(sel.width - pts.width) <= 8, abs(sel.height - pts.height) <= 8 {
            imageFrame = NSRect(origin: sel.origin, size: pts)
        } else {
            let vf = screen.visibleFrame
            let s = min(vf.width * 0.85 / pts.width, (vf.height - 70) * 0.85 / pts.height, 1)
            let size = NSSize(width: floor(pts.width * s), height: floor(pts.height * s))
            imageFrame = NSRect(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2 + 30,
                                width: size.width, height: size.height)
        }

        // ── Painel da imagem ──────────────────────────────────────────────────
        imagePanel = SnipImagePanel(contentRect: imageFrame, styleMask: [.borderless],
                                    backing: .buffered, defer: false)
        imagePanel.model = model
        Self.configure(imagePanel)
        imagePanel.contentView = NSHostingView(rootView: SnipCanvasView(model: model))
        imagePanel.setFrame(imageFrame, display: false)

        // ── Painel da barra ───────────────────────────────────────────────────
        let toolbarHost = FirstMouseHostingView(rootView: SnipToolbarView(model: model))
        let tbSize = toolbarHost.fittingSize
        toolbarPanel = NSPanel(contentRect: NSRect(origin: .zero, size: tbSize),
                               styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        Self.configure(toolbarPanel)
        toolbarPanel.becomesKeyOnlyIfNeeded = true
        toolbarPanel.contentView = toolbarHost
        toolbarPanel.setFrame(Self.toolbarFrame(size: tbSize, below: imageFrame, in: screen.visibleFrame),
                              display: false)

        model.onClose = { [weak self] in self?.close() }

        imagePanel.addChildWindow(toolbarPanel, ordered: .above)
        NSApp.activate()
        imagePanel.makeKeyAndOrderFront(nil)
        toolbarPanel.orderFront(nil)
    }

    private static func configure(_ panel: NSPanel) {
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces]
        panel.isOpaque = true
        panel.backgroundColor = .windowBackgroundColor
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
    }

    /// Abaixo da seleção; se não couber, acima; se nem assim, dentro da borda inferior.
    private static func toolbarFrame(size: NSSize, below img: NSRect, in vf: NSRect) -> NSRect {
        let gap: CGFloat = 10
        var x = img.midX - size.width / 2
        x = min(max(x, vf.minX + 8), vf.maxX - size.width - 8)
        var y = img.minY - gap - size.height
        if y < vf.minY {
            y = img.maxY + gap
            if y + size.height > vf.maxY { y = max(img.minY + gap, vf.minY + gap) }
        }
        return NSRect(origin: NSPoint(x: x, y: y), size: size)
    }

    private func close() {
        guard SnipController.current === self else { return }
        SnipController.current = nil
        NSCursor.arrow.set()
        imagePanel.removeChildWindow(toolbarPanel)
        toolbarPanel.orderOut(nil)
        imagePanel.orderOut(nil)
        if let app = previousApp, app != NSRunningApplication.current { app.activate() }
    }
}
