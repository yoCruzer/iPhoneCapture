import CaptureMedia
import StitchCore
import SwiftUI

struct EditorView: View {
    @ObservedObject var workspace: Workspace
    let id: UUID
    @State private var selectedSegment = 0
    @State private var tool: Tool?
    @State private var exportMenu = false
    @State private var isCovering = false
    @State private var zoom: CGFloat = 1

    private enum Tool: Identifiable {
        case seams, seam(UUID), sources, edges, coordinates
        var id: String {
            switch self {
            case .seams: "seams"
            case .seam(let id): id.uuidString
            case .sources: "sources"
            case .edges: "edges"
            case .coordinates: "coordinates"
            }
        }
    }

    var body: some View {
        Group {
            if let draft = workspace.draft(id) {
                let segment = min(selectedSegment, max(0, draft.segments.count - 1))
                if let layout = draft.layout(segment: segment) {
                    VStack(spacing: 0) {
                        controls(draft, segment: segment, layout: layout)
                        if isCovering { coverInstructions(draft) }
                        LongPreview(
                            draft: draft, layout: layout, vault: workspace.vault, zoom: $zoom, isCovering: isCovering,
                            openSeam: { tool = .seam($0) }, addCover: { addCover($0, to: draft, layout: layout) }
                        )
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) { footer(draft, segment: segment) }
                    .toolbar { toolbar(draft) }
                    .sheet(item: $tool) { active in
                        editingTool(active, draft: draft, segment: segment, layout: layout)
                    }
                    .confirmationDialog(
                        Text(verbatim: exportTitle(draft, segment: segment)), isPresented: $exportMenu, titleVisibility: .visible
                    ) {
                        Button("export.photos") { workspace.export(draft, segment: segment, toPhotos: true) }
                        Button("export.share") { workspace.export(draft, segment: segment, toPhotos: false) }
                        Button("general.cancel", role: .cancel) {}
                    } message: {
                        if layout.exportRanges.count > 1 {
                            Text(L10n.format("export.split", layout.exportRanges.count))
                        } else {
                            Text(L10n.format("editor.dimensions", layout.width, layout.height))
                        }
                    }
                }
            } else {
                ContentUnavailableView("editor.missing", systemImage: "doc.questionmark")
            }
        }
        .background(Palette.paper.ignoresSafeArea())
        .navigationTitle("editor.title")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func controls(_ draft: Draft, segment: Int, layout: LongImageLayout) -> some View {
        let segments = draft.segments
        return VStack(alignment: .leading, spacing: 8) {
            if segments.count > 1 {
                Label("editor.gap", systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(Palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
                Picker("editor.segments", selection: $selectedSegment) {
                    ForEach(segments.indices, id: \.self) { index in
                        Text(L10n.format("editor.segment", index + 1)).tag(index)
                    }
                }
                .pickerStyle(.menu)
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    sizeLabel(layout)
                    Spacer(minLength: 12)
                    zoomControls
                }
                VStack(alignment: .leading, spacing: 3) { sizeLabel(layout); zoomControls }
            }
            if !draft.canExport(segment: segment) {
                Button {
                    tool = .seams
                } label: {
                    Label("editor.review", systemImage: "exclamationmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.warning)
                        .frame(minHeight: 32, alignment: .leading)
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card)
        .overlay(alignment: .bottom) { Palette.rule.frame(height: 1) }
    }

    private func sizeLabel(_ layout: LongImageLayout) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L10n.format("editor.dimensions", layout.width, layout.height))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Palette.ink)
                .accessibilityIdentifier("editor.dimensions")
            if layout.exportRanges.count > 1 {
                Text(L10n.format("export.split", layout.exportRanges.count))
                    .font(.caption).foregroundStyle(Palette.subdued)
            }
        }
    }

    private var zoomControls: some View {
        HStack(spacing: 1) {
            Button { zoom = max(1, zoom - 0.5) } label: {
                Image(systemName: "minus.magnifyingglass").frame(width: 44, height: 44)
            }
            .disabled(zoom <= 1)
            .accessibilityLabel(Text("editor.zoomOut"))
            Button { zoom = min(3, zoom + 0.5) } label: {
                Image(systemName: "plus.magnifyingglass").frame(width: 44, height: 44)
            }
            .disabled(zoom >= 3)
            .accessibilityLabel(Text("editor.zoomIn"))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Palette.green)
    }

    private func coverInstructions(_ draft: Draft) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("cover.instructions").font(.footnote).foregroundStyle(Palette.subdued)
            HStack {
                Button("cover.coordinates") { tool = .coordinates }
                if !draft.covers.isEmpty {
                    Spacer(minLength: 4)
                    Button("cover.clear") { workspace.edit(draft) { $0.covers = [] } }
                }
            }
            .font(.footnote.weight(.semibold))
            .frame(minHeight: 40)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.mint)
    }

    private func footer(_ draft: Draft, segment: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                coverButton.disabled(!draft.canExport(segment: segment))
                Spacer(minLength: 2)
                exportButton(draft, segment: segment)
            }
            VStack(spacing: 4) {
                coverButton.disabled(!draft.canExport(segment: segment))
                exportButton(draft, segment: segment)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private var coverButton: some View {
        Button {
            isCovering.toggle()
        } label: {
            Label(isCovering ? "cover.done" : "cover.title", systemImage: isCovering ? "checkmark" : "rectangle.fill")
                .frame(minHeight: 34)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("editor.cover")
    }

    private func exportButton(_ draft: Draft, segment: Int) -> some View {
        Button {
            exportMenu = true
        } label: {
            Label("export.title", systemImage: "square.and.arrow.up")
                .frame(minHeight: 34)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!draft.canExport(segment: segment))
        .accessibilityIdentifier("editor.export")
    }

    @ToolbarContentBuilder
    private func toolbar(_ draft: Draft) -> some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                workspace.undo(id)
            } label: {
                Image(systemName: "arrow.uturn.backward").accessibilityLabel(Text("general.undo"))
            }
            .disabled(!workspace.canUndo(id))
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("seam.title", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { tool = .seams }
                if draft.kind == .recording {
                    Button("trim.video", systemImage: "film") { workspace.retrim(draft) }
                        .disabled(!draft.covers.isEmpty)
                } else {
                    Button("source.title", systemImage: "square.stack") { tool = .sources }
                        .disabled(!draft.covers.isEmpty)
                }
                Button("trim.edges", systemImage: "crop") { tool = .edges }
                    .disabled(!draft.covers.isEmpty)
            } label: {
                Image(systemName: "ellipsis.circle").accessibilityLabel(Text("editor.actions"))
            }
        }
    }

    @ViewBuilder
    private func editingTool(_ active: Tool, draft: Draft, segment: Int, layout: LongImageLayout) -> some View {
        switch active {
        case .sources:
            SourceManager(draft: draft, workspace: workspace)
        case .seams:
            SeamList(draft: draft, vault: workspace.vault) { seam in apply(seam, draft: draft) }
        case .seam(let id):
            if let index = draft.seams.firstIndex(where: { $0.id == id }) {
                NavigationStack {
                    SeamEditor(draft: draft, index: index, vault: workspace.vault) { seam in apply(seam, draft: draft) }
                }
            }
        case .edges:
            EdgeEditor(draft: draft, segment: segment, vault: workspace.vault) { top, bottom, retain in
                workspace.edit(draft) {
                    $0.trimTop = top
                    $0.trimBottom = bottom
                    $0.retainBars = retain
                }
                tool = nil
            }
        case .coordinates:
            CoverCoordinates(layout: layout) { rect in
                addCover(rect, to: draft, layout: layout)
                tool = nil
            }
        }
    }

    private func apply(_ seam: Seam, draft: Draft) {
        guard draft.covers.isEmpty else { return }
        workspace.edit(draft) {
            guard let index = $0.seams.firstIndex(where: { $0.id == seam.id }) else { return }
            $0.seams[index] = seam
        }
        tool = nil
    }

    private func addCover(_ box: CGRect, to draft: Draft, layout: LongImageLayout) {
        guard !box.isNull, !box.isInfinite else { return }
        let clipped = box.standardized.intersection(CGRect(x: 0, y: 0, width: layout.width, height: layout.height))
        guard !clipped.isNull, clipped.width >= 1, clipped.height >= 1 else { return }
        let area = clipped.integral
        let rows = Int(area.minY)..<Int(area.maxY)
        let covers: [Cover] = layout.entries.compactMap { entry in
            let overlap = entry.outputRows.clamped(to: rows)
            guard !overlap.isEmpty else { return nil }
            return Cover(
                source: entry.source.id, x: Int(area.minX), y: entry.rows.lowerBound + overlap.lowerBound - entry.y,
                width: Int(area.width), height: overlap.count
            )
        }
        workspace.edit(draft) { $0.covers.append(contentsOf: covers) }
    }

    private func exportTitle(_ draft: Draft, segment: Int) -> String {
        draft.segments.count > 1 ? L10n.format("export.segment", segment + 1) : L10n.text("export.title")
    }
}

private struct PreviewTile: Identifiable {
    var rows: Range<Int>
    var preceding: Seam?
    var id: Int { rows.lowerBound }
}

private struct LongPreview: View {
    let draft: Draft
    let layout: LongImageLayout
    let vault: Vault
    @Binding var zoom: CGFloat
    let isCovering: Bool
    let openSeam: (UUID) -> Void
    let addCover: (CGRect) -> Void
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        GeometryReader { geometry in
            let base = max(1, geometry.size.width - 28)
            let width = base * min(3, max(1, zoom * pinch))
            ScrollView(zoom > 1 || pinch > 1 ? [.horizontal, .vertical] : [.vertical]) {
                LazyVStack(spacing: 0) {
                    ForEach(tiles) { tile in
                        if let seam = tile.preceding {
                            Button {
                                openSeam(seam.id)
                            } label: {
                                Label("seam.review", systemImage: "exclamationmark.circle.fill")
                                    .font(.footnote.weight(.semibold))
                                    .padding(9)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(Palette.mint)
                            }
                            .buttonStyle(.plain)
                            .disabled(isCovering || !draft.covers.isEmpty)
                        }
                        DragCoverTile(
                            draft: draft, layout: layout, rows: tile.rows, vault: vault,
                            width: width, enabled: isCovering, addCover: addCover
                        )
                    }
                }
                .frame(width: width)
                .background(Palette.card)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .padding(14)
            }
            .simultaneousGesture(
                MagnifyGesture()
                    .updating($pinch) { value, state, _ in if !isCovering { state = value.magnification } }
                    .onEnded { if !isCovering { zoom = min(3, max(1, zoom * $0.magnification)) } }
            )
        }
    }

    private var tiles: [PreviewTile] {
        layout.entries.flatMap { entry in
            stride(from: entry.outputRows.lowerBound, to: entry.outputRows.upperBound, by: max(100, layout.width * 2)).map { start in
                let seam = start > 0 && start == entry.y
                    ? draft.seams.first { $0.after == entry.id && $0.status == .review }
                    : nil
                return PreviewTile(rows: start..<min(entry.outputRows.upperBound, start + max(100, layout.width * 2)), preceding: seam)
            }
        }
    }
}

private struct DragCoverTile: View {
    let draft: Draft
    let layout: LongImageLayout
    let rows: Range<Int>
    let vault: Vault
    let width: CGFloat
    let enabled: Bool
    let addCover: (CGRect) -> Void
    @GestureState private var drag: CGRect?

    var body: some View {
        let scale = width / CGFloat(layout.width)
        PreviewImage(draft: draft, layout: layout, rows: rows, vault: vault)
            .frame(width: width, height: CGFloat(rows.count) * scale)
            .overlay(alignment: .topLeading) {
                if let drag {
                    Rectangle().fill(.black.opacity(0.85))
                        .frame(width: drag.width, height: drag.height)
                        .offset(x: drag.minX, y: drag.minY)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 3)
                    .updating($drag) { value, state, _ in state = box(value) }
                    .onEnded {
                        let region = box($0)
                        addCover(CGRect(
                            x: region.minX / scale, y: CGFloat(rows.lowerBound) + region.minY / scale,
                            width: region.width / scale, height: region.height / scale
                        ))
                    },
                including: enabled ? .all : .none
            )
            .clipped()
    }

    private func box(_ drag: DragGesture.Value) -> CGRect {
        let scale = width / CGFloat(layout.width)
        let rect = CGRect(
            x: min(drag.startLocation.x, drag.location.x), y: min(drag.startLocation.y, drag.location.y),
            width: abs(drag.translation.width), height: abs(drag.translation.height)
        )
        return rect.intersection(CGRect(x: 0, y: 0, width: width, height: CGFloat(rows.count) * scale))
    }
}

struct PreviewImage: View {
    let draft: Draft
    let layout: LongImageLayout
    let rows: Range<Int>
    let vault: Vault
    @State private var image: UIImage?
    @State private var failed = false
    @State private var retry = UUID()

    private struct RenderKey: Equatable {
        var entries: [LongImageLayout.Entry]
        var covers: [Cover]
        var rows: Range<Int>
        var retry: UUID
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Palette.card
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .accessibilityLabel(Text("editor.preview"))
                } else if failed {
                    Button("general.retry") { retry = UUID() }
                } else {
                    ProgressView()
                }
            }
        }
        .task(id: RenderKey(
            entries: layout.entries.filter { $0.outputRows.overlaps(rows) },
            covers: draft.covers.filter { cover in
                layout.entries.contains { $0.source.id == cover.source && $0.outputRows.overlaps(rows) }
            }, rows: rows, retry: retry
        )) {
            image = nil
            failed = false
            let draftID = draft.id
            let covers = draft.covers
            let worker = Task.detached(priority: .userInitiated) {
                try Rendering.render(layout: layout, rows: rows, covers: covers, width: min(600, layout.width)) { source, maximumSize in
                    try Images.read(vault.source(draftID, source.id), maximumSize: maximumSize)
                }
            }
            do {
                let bitmap = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: {
                    worker.cancel()
                }
                if !Task.isCancelled { image = UIImage(cgImage: bitmap) }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}
