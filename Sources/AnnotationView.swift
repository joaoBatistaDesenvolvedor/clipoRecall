import SwiftUI
import AppKit

// ── Tool ──────────────────────────────────────────────────────────────────────

enum DrawingTool: CaseIterable {
    case arrow, text, rectangle, pen

    var icon: String {
        switch self {
        case .arrow:     return "arrow.up.right"
        case .text:      return "textformat"
        case .rectangle: return "rectangle"
        case .pen:       return "pencil"
        }
    }
    var label: String {
        switch self {
        case .arrow:     return "Seta (A)"
        case .text:      return "Texto (T)"
        case .rectangle: return "Retângulo (R)"
        case .pen:       return "Caneta (P)"
        }
    }
}

// ── Model ─────────────────────────────────────────────────────────────────────

struct Annotation: Identifiable {
    let id    = UUID()
    var tool:      DrawingTool
    var start:     CGPoint    = .zero
    var end:       CGPoint    = .zero
    var points:    [CGPoint]  = []
    var text:      String     = ""
    var color:     Color      = .red
    var lineWidth: CGFloat    = 3
}

// ── Window Controller ─────────────────────────────────────────────────────────

final class AnnotationWindowController: NSWindowController {
    private static var current: AnnotationWindowController?

    static func show(image: NSImage) {
        current?.close()
        let vc = AnnotationWindowController(image: image)
        current = vc
        vc.showWindow(nil)
    }

    init(image: NSImage) {
        let screen   = NSScreen.main ?? NSScreen.screens[0]
        let maxW     = screen.visibleFrame.width  * 0.9
        let maxH     = screen.visibleFrame.height * 0.9
        let ratio    = image.size.width / image.size.height
        var w        = min(image.size.width / 2, maxW)
        var h        = w / ratio
        if h > maxH  { h = maxH; w = h * ratio }

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: w, height: h + 58),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title              = "Anotações — ClipRecall"
        win.isReleasedWhenClosed = false
        win.level              = .floating
        win.center()
        super.init(window: win)

        let root = AnnotationEditorView(image: image) { [weak self] in
            self?.close()
        }
        win.contentView = NSHostingView(rootView: root)
    }

    required init?(coder: NSCoder) { fatalError() }
}

// ── Editor View ───────────────────────────────────────────────────────────────

struct AnnotationEditorView: View {
    let image:  NSImage
    let onDone: () -> Void

    @State private var annotations:     [Annotation] = []
    @State private var current:         Annotation?  = nil
    @State private var activeTool:      DrawingTool  = .arrow
    @State private var activeColor:     Color        = .red
    @State private var lineWidth:       CGFloat      = 3
    @State private var canvasSize:      CGSize       = .zero
    @State private var pendingTextPos:  CGPoint?     = nil
    @State private var pendingText:     String       = ""
    @FocusState private var textFocused: Bool

    private let palette: [(Color, String)] = [
        (.red,    "Vermelho"),
        (.orange, "Laranja"),
        (.yellow, "Amarelo"),
        (.green,  "Verde"),
        (.blue,   "Azul"),
        (.white,  "Branco"),
        (.black,  "Preto"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            canvas
            Divider()
            toolbar
        }
    }

    // ── Canvas ────────────────────────────────────────────────────────────────

    private var canvas: some View {
        GeometryReader { geo in
            ZStack {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Canvas { ctx, _ in
                    for ann in annotations { draw(ann, in: ctx) }
                    if let cur = current    { draw(cur, in: ctx) }
                }

                if let pos = pendingTextPos {
                    TextField("Texto…", text: $pendingText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(activeColor)
                        .shadow(color: .black.opacity(0.5), radius: 2)
                        .fixedSize()
                        .focused($textFocused)
                        .position(pos)
                        .onSubmit { commitText(at: pos) }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { v in handleDrag(v) }
                    .onEnded   { v in handleDragEnd(v) }
            )
            .onTapGesture { loc in
                guard activeTool == .text else { return }
                flushText()
                pendingTextPos = loc
                pendingText    = ""
                textFocused    = true
            }
            .onChange(of: geo.size) { _, s in canvasSize = s }
            .onAppear { canvasSize = geo.size }
        }
    }

    // ── Toolbar ───────────────────────────────────────────────────────────────

    private var toolbar: some View {
        HStack(spacing: 10) {
            // Tools
            ForEach(DrawingTool.allCases, id: \.icon) { tool in
                Button {
                    flushText()
                    activeTool = tool
                } label: {
                    Image(systemName: tool.icon)
                        .font(.system(size: 14, weight: activeTool == tool ? .bold : .regular))
                        .foregroundStyle(activeTool == tool ? Color.accentColor : .primary)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(activeTool == tool ? Color.accentColor.opacity(0.15) : .clear)
                        )
                }
                .buttonStyle(.plain)
                .help(tool.label)
            }

            Divider().frame(height: 20)

            // Colors
            ForEach(palette, id: \.1) { color, name in
                Button { activeColor = color } label: {
                    Circle()
                        .fill(color)
                        .frame(width: 18, height: 18)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.primary.opacity(0.3), lineWidth: 0.5)
                        )
                        .overlay(
                            Circle()
                                .strokeBorder(activeColor == color ? Color.accentColor : .clear,
                                              lineWidth: 2.5)
                                .padding(-3)
                        )
                }
                .buttonStyle(.plain)
                .help(name)
            }

            Divider().frame(height: 20)

            // Espessura
            Button {
                lineWidth = lineWidth == 3 ? 6 : 3
            } label: {
                Image(systemName: "line.diagonal")
                    .font(.system(size: lineWidth == 3 ? 11 : 16, weight: .bold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help("Espessura da linha")

            Spacer()

            // Undo
            Button {
                if !annotations.isEmpty { annotations.removeLast() }
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 13))
            }
            .buttonStyle(.plain)
            .disabled(annotations.isEmpty)
            .help("Desfazer")

            Divider().frame(height: 20)

            Button("Cancelar") { onDone() }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

            Button("Copiar e Fechar") { exportToClipboard() }
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(height: 58)
    }

    // ── Gesture handlers ──────────────────────────────────────────────────────

    private func handleDrag(_ v: DragGesture.Value) {
        guard activeTool != .text else { return }
        if activeTool == .pen {
            if current == nil {
                current = Annotation(tool: .pen, start: v.startLocation, end: v.location,
                                     points: [v.startLocation], color: activeColor, lineWidth: lineWidth)
            } else {
                current?.points.append(v.location)
                current?.end = v.location
            }
        } else {
            current = Annotation(tool: activeTool, start: v.startLocation, end: v.location,
                                 color: activeColor, lineWidth: lineWidth)
        }
    }

    private func handleDragEnd(_ v: DragGesture.Value) {
        guard activeTool != .text, let ann = current else { return }
        annotations.append(ann)
        current = nil
    }

    private func commitText(at pos: CGPoint) {
        guard !pendingText.isEmpty else { pendingTextPos = nil; return }
        var ann = Annotation(tool: .text, start: pos, end: pos, color: activeColor, lineWidth: lineWidth)
        ann.text = pendingText
        annotations.append(ann)
        pendingTextPos = nil
        pendingText    = ""
    }

    private func flushText() {
        if let pos = pendingTextPos { commitText(at: pos) }
    }

    // ── Canvas drawing ────────────────────────────────────────────────────────

    private func draw(_ ann: Annotation, in ctx: GraphicsContext) {
        switch ann.tool {
        case .arrow:
            drawArrow(ctx: ctx, from: ann.start, to: ann.end,
                      color: ann.color, width: ann.lineWidth)
        case .rectangle:
            let rect = CGRect(
                x: min(ann.start.x, ann.end.x), y: min(ann.start.y, ann.end.y),
                width: abs(ann.end.x - ann.start.x), height: abs(ann.end.y - ann.start.y)
            )
            ctx.stroke(Path(rect), with: .color(ann.color),
                       style: StrokeStyle(lineWidth: ann.lineWidth, lineJoin: .round))
        case .pen:
            guard ann.points.count > 1 else { return }
            var path = Path()
            path.move(to: ann.points[0])
            ann.points.dropFirst().forEach { path.addLine(to: $0) }
            ctx.stroke(path, with: .color(ann.color),
                       style: StrokeStyle(lineWidth: ann.lineWidth, lineCap: .round, lineJoin: .round))
        case .text:
            ctx.drawLayer { layer in
                layer.addFilter(.shadow(color: .black.opacity(0.6), radius: 2, x: 1, y: 1))
                let resolved = layer.resolve(
                    Text(ann.text).font(.system(size: 18, weight: .bold)).foregroundStyle(ann.color)
                )
                layer.draw(resolved, at: ann.start, anchor: .leading)
            }
        }
    }

    private func drawArrow(ctx: GraphicsContext, from: CGPoint, to: CGPoint,
                           color: Color, width: CGFloat) {
        var path = Path()
        path.move(to: from)
        path.addLine(to: to)

        let angle   = atan2(to.y - from.y, to.x - from.x)
        let headLen = max(14, width * 4)
        let spread: CGFloat = .pi / 6

        let p1 = CGPoint(x: to.x - headLen * cos(angle - spread),
                         y: to.y - headLen * sin(angle - spread))
        let p2 = CGPoint(x: to.x - headLen * cos(angle + spread),
                         y: to.y - headLen * sin(angle + spread))
        path.move(to: to); path.addLine(to: p1)
        path.move(to: to); path.addLine(to: p2)

        ctx.stroke(path, with: .color(color),
                   style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    // ── Export ────────────────────────────────────────────────────────────────

    @MainActor
    private func exportToClipboard() {
        flushText()
        guard canvasSize.width > 0, canvasSize.height > 0,
              let rendered = renderAnnotated() else { return }

        // 1. Coloca na área de transferência do sistema
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([rendered])

        // 2. Salva direto no histórico (não depende do timer do monitor)
        if let b64 = compressToBase64(rendered) {
            Task { await HistoryStore.shared.addItem(content: b64, contentType: "image") }
        }

        onDone()
    }

    // Renderiza screenshot + anotações via CoreGraphics (confiável fora da árvore SwiftUI)
    private func renderAnnotated() -> NSImage? {
        // Tamanho em pixels da imagem original
        let pixW: Int
        let pixH: Int
        if let rep = image.representations.first as? NSBitmapImageRep {
            pixW = rep.pixelsWide
            pixH = rep.pixelsHigh
        } else {
            pixW = Int(image.size.width)
            pixH = Int(image.size.height)
        }
        guard pixW > 0, pixH > 0 else { return nil }

        let scaleX = CGFloat(pixW) / canvasSize.width
        let scaleY = CGFloat(pixH) / canvasSize.height

        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx   = CGContext(data: nil, width: pixW, height: pixH,
                                    bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }

        // Desenha screenshot de fundo
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: pixW, height: pixH))
        }

        // Transforma para espaço SwiftUI (origem no topo-esquerdo, Y cresce para baixo)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(pixH))
        ctx.scaleBy(x: scaleX, y: -scaleY)

        for ann in annotations { drawAnnotationCG(ann, ctx: ctx) }

        ctx.restoreGState()

        guard let cgImg = ctx.makeImage() else { return nil }
        return NSImage(cgImage: cgImg, size: NSSize(width: pixW, height: pixH))
    }

    private func drawAnnotationCG(_ ann: Annotation, ctx: CGContext) {
        let cgColor = NSColor(ann.color).cgColor
        ctx.setStrokeColor(cgColor)
        ctx.setLineWidth(ann.lineWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        switch ann.tool {
        case .arrow:
            ctx.beginPath()
            ctx.move(to: ann.start)
            ctx.addLine(to: ann.end)
            let angle   = atan2(ann.end.y - ann.start.y, ann.end.x - ann.start.x)
            let headLen = max(14, ann.lineWidth * 4)
            let spread: CGFloat = .pi / 6
            ctx.move(to: ann.end)
            ctx.addLine(to: CGPoint(x: ann.end.x - headLen * cos(angle - spread),
                                    y: ann.end.y - headLen * sin(angle - spread)))
            ctx.move(to: ann.end)
            ctx.addLine(to: CGPoint(x: ann.end.x - headLen * cos(angle + spread),
                                    y: ann.end.y - headLen * sin(angle + spread)))
            ctx.strokePath()

        case .rectangle:
            ctx.stroke(CGRect(
                x: min(ann.start.x, ann.end.x), y: min(ann.start.y, ann.end.y),
                width: abs(ann.end.x - ann.start.x), height: abs(ann.end.y - ann.start.y)
            ))

        case .pen:
            guard ann.points.count > 1 else { return }
            ctx.beginPath()
            ctx.move(to: ann.points[0])
            ann.points.dropFirst().forEach { ctx.addLine(to: $0) }
            ctx.strokePath()

        case .text:
            // Desfaz o flip de Y só para o texto (Core Text espera Y crescendo para cima)
            ctx.saveGState()
            ctx.translateBy(x: ann.start.x, y: ann.start.y)
            ctx.scaleBy(x: 1, y: -1)
            ctx.setShadow(offset: CGSize(width: 1, height: -1), blur: 2,
                          color: CGColor(gray: 0, alpha: 0.5))
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: ann.text,
                attributes: [.font: NSFont.boldSystemFont(ofSize: 18),
                             .foregroundColor: NSColor(ann.color)]
            ))
            ctx.textPosition = .zero
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }
    }

    private func compressToBase64(_ img: NSImage) -> String? {
        let maxDim: CGFloat = 1200
        let size  = img.size
        let scale = min(maxDim / size.width, maxDim / size.height, 1.0)
        let newSize = NSSize(width: max(floor(size.width * scale), 1),
                             height: max(floor(size.height * scale), 1))
        let thumb = NSImage(size: newSize, flipped: false) { rect in
            img.draw(in: rect, from: .zero, operation: .copy, fraction: 1)
            return true
        }
        guard let tiff   = thumb.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let jpeg   = bitmap.representation(using: .jpeg,
                               properties: [.compressionFactor: 0.85])
        else { return nil }
        return jpeg.base64EncodedString()
    }
}
