import CaptureMedia
import PhotosUI
import StitchCore
import SwiftUI

struct SourceManager: View {
    let draft: Draft
    @ObservedObject var workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var sources: [Source]
    @State private var picker = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var viewing: Source?

    init(draft: Draft, workspace: Workspace) {
        self.draft = draft
        self.workspace = workspace
        _sources = State(initialValue: draft.sources)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(sources.enumerated()), id: \.element.id) { index, source in
                        HStack {
                            Button {
                                viewing = source
                            } label: {
                                HStack {
                                    Text("\(index + 1)")
                                        .font(.caption.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(Palette.green)
                                        .frame(width: 28, height: 28)
                                        .background(Palette.mint, in: Circle())
                                    Thumbnail(url: workspace.vault.source(draft.id, source.id), size: 130)
                                        .frame(width: 42, height: 53)
                                        .accessibilityHidden(true)
                                    Text(L10n.format("source.item", index + 1))
                                        .foregroundStyle(Palette.ink)
                                }
                                .frame(minHeight: 45)
                            }
                            .buttonStyle(.borderless)
                            Spacer(minLength: 4)
                            Menu {
                                Button("source.up", systemImage: "arrow.up") { sources.swapAt(index, index - 1) }.disabled(index == 0)
                                Button("source.down", systemImage: "arrow.down") { sources.swapAt(index, index + 1) }
                                    .disabled(index + 1 == sources.count)
                                Button("source.remove", systemImage: "minus.circle", role: .destructive) { sources.remove(at: index) }
                                    .disabled(sources.count <= 2)
                            } label: {
                                Image(systemName: "ellipsis").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel(Text(L10n.format("source.actions", index + 1)))
                        }
                    }
                    .onMove { sources.move(fromOffsets: $0, toOffset: $1) }
                }
                Button {
                    picker = true
                } label: {
                    Label("source.add", systemImage: "plus.circle")
                }
                .disabled(sources != draft.sources || sources.count >= 60)
                Section("source.tip") { overlapTip }
            }
            .navigationTitle("source.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("general.close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("general.apply") {
                        dismiss()
                        if sources != draft.sources { workspace.updateOrder(sources, previous: draft) }
                    }
                    .disabled(sources == draft.sources)
                }
            }
            .photosPicker(
                isPresented: $picker, selection: $photos, maxSelectionCount: max(1, 60 - sources.count),
                selectionBehavior: .ordered, matching: .images, preferredItemEncoding: .current
            )
            .onChange(of: photos) { _, items in
                guard !items.isEmpty else { return }
                photos = []
                dismiss()
                workspace.importPhotos(items, into: draft)
            }
            .sheet(item: $viewing) { source in
                NavigationStack {
                    Thumbnail(url: workspace.vault.source(draft.id, source.id), size: 1_200)
                        .padding()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Palette.paper.ignoresSafeArea())
                        .navigationTitle("editor.preview")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("general.close") { viewing = nil } } }
                }
            }
        }
    }

    private var overlapTip: some View {
        HStack(spacing: 15) {
            ZStack {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Palette.mint).strokeBorder(Palette.green, lineWidth: 1)
                    .frame(width: 35, height: 53)
                    .offset(x: -8, y: -7)
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(Palette.green, lineWidth: 1)
                    .frame(width: 35, height: 53)
                    .offset(x: 8, y: 7)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Palette.green.opacity(0.52))
                    .frame(width: 17, height: 37)
            }
            .frame(width: 62, height: 73)
            .accessibilityHidden(true)
            Text("source.tip.detail")
                .font(.footnote).foregroundStyle(Palette.subdued)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct SeamList: View {
    let draft: Draft
    let vault: Vault
    let apply: (Seam) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if !draft.covers.isEmpty {
                    Text("cover.locked").font(.footnote).foregroundStyle(Palette.subdued)
                }
                ForEach(Array(draft.seams.enumerated()), id: \.element.id) { index, seam in
                    NavigationLink {
                        SeamEditor(draft: draft, index: index, vault: vault, apply: apply)
                    } label: {
                        HStack {
                            Text(L10n.format("seam.number", index + 1))
                            Spacer()
                            Text(L10n.text("seam.status." + seam.status.rawValue))
                                .font(.subheadline)
                                .foregroundStyle(seam.status == .review || seam.status == .gap ? Palette.warning : Palette.subdued)
                        }
                    }
                    .disabled(seam.status == .gap || !draft.covers.isEmpty)
                }
            }
            .navigationTitle("seam.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("general.close") { dismiss() } } }
        }
    }
}

struct SeamEditor: View {
    let draft: Draft
    let index: Int
    let vault: Vault
    let apply: (Seam) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var shift: Int
    @State private var blend = 0.55
    @GestureState private var translation: CGFloat = 0

    init(draft: Draft, index: Int, vault: Vault, apply: @escaping (Seam) -> Void) {
        self.draft = draft
        self.index = index
        self.vault = vault
        self.apply = apply
        let upper = draft.sources[index].size.height
        let lower = draft.sources[index + 1].size.height
        let maxShift = max(0, upper - draft.header - draft.footer)
        let minShift = min(maxShift, max(0, upper - lower + 1))
        _shift = State(initialValue: min(maxShift, max(minShift, draft.seams[index].shift)))
    }

    private var upper: Source { draft.sources[index] }
    private var lower: Source { draft.sources[index + 1] }
    private var shiftRange: ClosedRange<Int> {
        let maximum = max(0, upper.size.height - draft.header - draft.footer)
        let minimum = min(maximum, max(0, upper.size.height - lower.size.height + 1))
        return minimum...maximum
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("seam.instructions").foregroundStyle(Palette.subdued)
                GeometryReader { geometry in
                    let scale = geometry.size.width / CGFloat(upper.size.width)
                    let line = geometry.size.height * 0.50
                    let upperY = line - CGFloat(upper.size.height - draft.footer) * scale
                    let lowerY = upperY + CGFloat(shift) * scale + translation
                    ZStack(alignment: .topLeading) {
                        Palette.paper
                        Thumbnail(url: vault.source(draft.id, upper.id), size: 1_150)
                            .frame(width: geometry.size.width, height: CGFloat(upper.size.height) * scale)
                            .offset(y: upperY)
                        Thumbnail(url: vault.source(draft.id, lower.id), size: 1_150)
                            .frame(width: geometry.size.width, height: CGFloat(lower.size.height) * scale)
                            .offset(y: lowerY)
                            .opacity(blend)
                        Rectangle().fill(Palette.warning)
                            .frame(height: 2).offset(y: line)
                    }
                    .clipped()
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 2)
                        .updating($translation) { value, state, _ in state = value.translation.height }
                        .onEnded {
                            shift = min(shiftRange.upperBound, max(shiftRange.lowerBound, shift + Int(($0.translation.height / scale).rounded())))
                        })
                }
                .frame(height: 228)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
                Stepper(value: $shift, in: shiftRange) {
                    Text(L10n.format("seam.offset", shift))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("seam.opacity").font(.subheadline.weight(.medium))
                    Slider(value: $blend, in: 0...1) { Text("seam.opacity") }
                }
                if draft.seams[index].status == .review {
                    Text("seam.confirm.detail").font(.footnote).foregroundStyle(Palette.warning)
                }
                if draft.seams[index].status == .confirmed {
                    Button("seam.reset") {
                        var seam = draft.seams[index]
                        seam.reset()
                        apply(seam)
                    }
                }
            }
            .padding(20)
        }
        .background(Palette.card.ignoresSafeArea())
        .navigationTitle(Text(L10n.format("seam.number", index + 1)))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("general.close") { dismiss() } }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                var seam = draft.seams[index]
                seam.shift = shift
                seam.status = .confirmed
                apply(seam)
            } label: {
                Label("seam.confirm", systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .padding()
            .background(.bar)
        }
    }
}

struct EdgeEditor: View {
    let draft: Draft
    let segment: Int
    let vault: Vault
    let apply: (Int, Int, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var top: Int
    @State private var bottom: Int
    @State private var retain: Bool
    @State private var viewBottom = false

    init(draft: Draft, segment: Int, vault: Vault, apply: @escaping (Int, Int, Bool) -> Void) {
        self.draft = draft
        self.segment = segment
        self.vault = vault
        self.apply = apply
        _top = State(initialValue: draft.trimTop)
        _bottom = State(initialValue: draft.trimBottom)
        _retain = State(initialValue: draft.retainBars)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Toggle("trim.bars", isOn: $retain)
                        .disabled(draft.header == 0 && draft.footer == 0)
                    edge("trim.top", value: Binding(get: { top }, set: { top = $0; viewBottom = false }))
                    edge("trim.bottom", value: Binding(get: { bottom }, set: { bottom = $0; viewBottom = true }))
                    if let layout = edited.layout(segment: segment) {
                        let count = min(layout.height, max(1, layout.width / 2))
                        let rows = viewBottom ? (layout.height - count)..<layout.height : 0..<count
                        Text(L10n.format("editor.dimensions", layout.width, layout.height)).font(.footnote)
                        PreviewImage(draft: edited, layout: layout, rows: rows, vault: vault)
                            .aspectRatio(CGFloat(layout.width) / CGFloat(count), contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(20)
            }
            .background(Palette.paper.ignoresSafeArea())
            .navigationTitle("trim.edges")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("general.cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("general.apply") { apply(top, bottom, retain) } }
            }
        }
    }

    private var edited: Draft {
        var value = draft
        value.trimTop = top
        value.trimBottom = bottom
        value.retainBars = retain
        return value
    }

    private var maximum: Int {
        var value = edited
        value.trimTop = 0
        value.trimBottom = 0
        return max(1, (value.layout(segment: segment)?.height ?? 2) - 1)
    }

    private func edge(_ title: LocalizedStringKey, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(L10n.format("general.pixels", value.wrappedValue)).monospacedDigit()
            }
            Slider(value: Binding(
                get: { Double(min(maximum, value.wrappedValue)) },
                set: { value.wrappedValue = Int($0.rounded()) }
            ), in: 0...Double(maximum)) { Text(title) }
        }
    }
}

struct CoverCoordinates: View {
    let layout: LongImageLayout
    let add: (CGRect) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var left = ""
    @State private var top = ""
    @State private var width = ""
    @State private var height = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    field("cover.left", value: $left)
                    field("trim.top", value: $top)
                    field("cover.width", value: $width)
                    field("cover.height", value: $height)
                } footer: {
                    Text(L10n.format("editor.dimensions", layout.width, layout.height))
                }
            }
            .navigationTitle("cover.coordinates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("general.cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("general.apply") { if let rectangle { add(rectangle) } }
                        .disabled(rectangle == nil)
                }
            }
        }
    }

    private var rectangle: CGRect? {
        guard let x = Int(left), let y = Int(top), let w = Int(width), let h = Int(height),
              x >= 0, y >= 0, x < layout.width, y < layout.height,
              w > 0, h > 0, w <= layout.width - x, h <= layout.height - y else { return nil }
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private func field(_ label: LocalizedStringKey, value: Binding<String>) -> some View {
        TextField(label, text: value).keyboardType(.numberPad)
    }
}
