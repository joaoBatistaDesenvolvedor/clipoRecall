import SwiftUI
import AppKit

// ── Root ──────────────────────────────────────────────────────────────────────

struct ClipboardHistoryView: View {
    @EnvironmentObject var vm: ClipboardViewModel
    @EnvironmentObject var license: LicenseManager
    @State private var showUpgrade = false

    var body: some View {
        VStack(spacing: 0) {
            header
            searchBar
            Divider().opacity(0.5)
            itemList
            Divider().opacity(0.5)
            footer
        }
        .frame(width: 440, height: 560)
        .onAppear { vm.load() }
        .onChange(of: license.isPro) { _, isPro in
            if isPro { vm.load() }
        }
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
                    vm.selectedId = vm.allVisible.first?.id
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
                .onChange(of: vm.selectedId) { _, id in
                    if let id { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
    }

    // ── Footer ────────────────────────────────────────────────────────────────

    var footer: some View {
        HStack {
            if license.isPro {
                HStack(spacing: 4) {
                    Image(systemName: "star.fill")
                        .foregroundStyle(.yellow)
                        .font(.system(size: 10))
                    Text("Pro · \(vm.items.count) \(vm.items.count == 1 ? "item" : "itens")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Button { showUpgrade = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "star.circle.fill")
                            .foregroundStyle(.yellow)
                        Text("\(vm.items.count)/\(LicenseManager.freeLimit) itens · Obter Pro →")
                    }
                    .font(.caption)
                    .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
            }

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
        .sheet(isPresented: $showUpgrade) {
            ProUpgradeView()
                .environmentObject(license)
        }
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
    @State private var priceLabel = "—"

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Image(systemName: "star.circle.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(.yellow)
                    .padding(.bottom, 4)
                Text("ClipRecall Pro")
                    .font(.title2.bold())
                Text("Desbloqueie todo o potencial")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 32)
            .padding(.bottom, 24)

            VStack(alignment: .leading, spacing: 14) {
                featureRow("Histórico ilimitado (300 itens)", icon: "clock.fill",      color: .blue)
                featureRow("Transformações de texto",         icon: "wand.and.stars",  color: .purple)
                featureRow("Suporte ao desenvolvedor",        icon: "heart.fill",      color: .red)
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
                        Text("Comprar — \(priceLabel)")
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
        .task { await loadPrice() }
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

    private func loadPrice() async {
        if let product = await license.fetchProduct() {
            priceLabel = product.displayPrice
        }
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
        .onHover { hovered in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovered = hovered
                if hovered { vm.selectedId = item.id }
            }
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
            Text(item.content)
                .lineLimit(2)
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(relativeTime(item.createdAt))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
    }

    private var imagePreview: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let data = Data(base64Encoded: item.content),
               let nsImg = NSImage(data: data) {
                Image(nsImage: nsImg)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 130)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                Label("Imagem", systemImage: "photo")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Text(relativeTime(item.createdAt))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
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
            Text(relativeTime(item.createdAt))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // ── Actions ───────────────────────────────────────────────────────────────

    private var actions: some View {
        HStack(spacing: 6) {
            iconButton(systemName: item.pinned ? "pin.fill" : "pin",
                       tint: item.pinned ? .yellow : .secondary) { vm.togglePin(item.id) }

            if license.isPro && item.contentType != "image" {
                iconButton(systemName: "wand.and.stars", tint: .purple) { showTransforms.toggle() }
                    .popover(isPresented: $showTransforms, arrowEdge: .bottom) {
                        TransformPopover(text: item.content, isPresented: $showTransforms)
                    }
            }

            iconButton(systemName: "square.and.arrow.up", tint: .secondary) { shareItem() }
            iconButton(systemName: "trash", tint: .secondary) { vm.delete(item.id) }
        }
    }

    private func shareItem() {
        var sharingItems: [Any] = []
        switch item.contentType {
        case "image":
            if let data = Data(base64Encoded: item.content),
               let img = NSImage(data: data) {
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

// ── Relative time ─────────────────────────────────────────────────────────────

private func relativeTime(_ iso: String) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var date = f.date(from: iso)
    if date == nil {
        f.formatOptions = [.withInternetDateTime]
        date = f.date(from: iso)
    }
    guard let date else { return "" }
    let diff = Int(Date().timeIntervalSince(date))
    if diff < 60   { return "agora" }
    if diff < 3600 { return "\(diff / 60)m" }
    if diff < 86400 { return "\(diff / 3600)h" }
    return "\(diff / 86400)d"
}
