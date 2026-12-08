import CaptureMedia
import PhotosUI
import StitchCore
import SwiftUI

@main
struct LongScreenshotApp: App {
    @StateObject private var workspace = Workspace()

    var body: some Scene {
        WindowGroup { RootView(workspace: workspace) }
    }
}

enum Palette {
    static let paper = adaptive(0xf6f5ee, 0x131915)
    static let card = adaptive(0xfffef9, 0x1c261f)
    static let ink = adaptive(0x172b23, 0xeaf4eb)
    static let subdued = adaptive(0x4e655b, 0xb3c7bb)
    static let green = adaptive(0x116348, 0x8ae3b6)
    static let mint = adaptive(0xd6ecdf, 0x204c3c)
    static let rule = adaptive(0xdde4da, 0x36483d)
    static let warning = adaptive(0x875214, 0xffcb82)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { mode in
            let hex = mode.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1
            )
        })
    }
}

struct RootView: View {
    @ObservedObject var workspace: Workspace
    @Environment(\.locale) private var locale
    @State private var path: [UUID] = []
    @State private var showHelp = false
    @State private var showImages = false
    @State private var showVideo = false
    @State private var imageItems: [PhotosPickerItem] = []
    @State private var videoItem: PhotosPickerItem?
    @State private var draftToDelete: Draft?
    @State private var launchPickerAfterHelp = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    heading
                    VStack(spacing: 12) {
                        action("home.images", "home.images.detail", symbol: "square.on.square", prominent: true) { showImages = true }
                            .accessibilityIdentifier("home.screenshots")
                        action("home.recording", "home.recording.detail", symbol: "record.circle", prominent: false) { showHelp = true }
                            .accessibilityIdentifier("home.recording")
                    }
                    Button {
                        workspace.example(chinese: locale.language.languageCode?.identifier == "zh")
                    } label: {
                        Label("home.example", systemImage: "play.circle")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("home.example")
                    if !workspace.drafts.isEmpty { draftList }
                }
                .frame(maxWidth: 550)
                .padding(.horizontal, 22)
                .padding(.top, 18)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
            }
            .background(Palette.paper.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { id in
                EditorView(workspace: workspace, id: id)
            }
        }
        .tint(Palette.green)
        .task { workspace.load() }
        .onChange(of: workspace.opened) { _, id in
            if let id, path.last != id { path.append(id) }
        }
        .photosPicker(
            isPresented: $showImages, selection: $imageItems, maxSelectionCount: 60,
            selectionBehavior: .ordered, matching: .images, preferredItemEncoding: .current
        )
        .photosPicker(isPresented: $showVideo, selection: $videoItem, matching: .videos, preferredItemEncoding: .current)
        .onChange(of: imageItems) { _, items in
            guard !items.isEmpty else { return }
            imageItems = []
            workspace.importPhotos(items)
        }
        .onChange(of: videoItem) { _, item in
            guard let item else { return }
            videoItem = nil
            workspace.chooseMovie(item)
        }
        .sheet(isPresented: $showHelp, onDismiss: {
            if launchPickerAfterHelp {
                launchPickerAfterHelp = false
                showVideo = true
            }
        }) {
            RecordingHelp(dismiss: { showHelp = false }, openPicker: {
                launchPickerAfterHelp = true
                showHelp = false
            })
        }
        .sheet(item: $workspace.trim) { input in
            RecordingTrim(input: input, workspace: workspace)
                .interactiveDismissDisabled()
        }
        .sheet(item: $workspace.share) { share in
            ShareSheet(urls: share.urls)
                .presentationDetents([.medium, .large])
        }
        .alert(item: $workspace.notice) { notice in
            makeNotice(notice) { workspace.handlePhotoFallback(notice) }
        }
        .confirmationDialog("draft.delete.title", isPresented: Binding(
            get: { draftToDelete != nil }, set: { if !$0 { draftToDelete = nil } }
        ), titleVisibility: .visible, presenting: draftToDelete) { draft in
            Button("draft.delete", role: .destructive) { workspace.delete(draft.id) }
        } message: { _ in
            Text("draft.delete.detail")
        }
        .overlay {
            if workspace.trim == nil, let job = workspace.job { WorkOverlay(job: job, cancel: workspace.cancel) }
            else if workspace.isSavingPhotos { WorkOverlay(job: .init(title: L10n.text("job.photos")), cancel: nil) }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "rectangle.portrait.on.rectangle.portrait")
                    .font(.system(size: 24, weight: .semibold))
                    .frame(width: 49, height: 49)
                    .foregroundStyle(Palette.green)
                    .background(Palette.mint, in: RoundedRectangle(cornerRadius: 15))
                    .accessibilityHidden(true)
                Spacer()
                Button {
                    showHelp = true
                } label: {
                    Image(systemName: "questionmark.circle").font(.title2)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("home.help"))
            }
            Text("app.title")
                .font(.system(.largeTitle, design: .serif, weight: .bold))
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text("home.intro")
                .font(.body)
                .foregroundStyle(Palette.subdued)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func action(
        _ title: LocalizedStringKey, _ detail: LocalizedStringKey, symbol: String, prominent: Bool,
        run: @escaping () -> Void
    ) -> some View {
        Button(action: run) {
            HStack(spacing: 15) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .frame(width: 47, height: 47)
                    .background(prominent ? Palette.card : Palette.mint, in: RoundedRectangle(cornerRadius: 13))
                    .foregroundStyle(Palette.green)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).foregroundStyle(Palette.ink)
                    Text(detail).font(.subheadline).foregroundStyle(Palette.subdued)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 2)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.green)
                    .accessibilityHidden(true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(prominent ? Palette.mint : Palette.card, in: RoundedRectangle(cornerRadius: 19))
            .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(Palette.rule) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var draftList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("draft.title")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(workspace.drafts) { draft in
                HStack(spacing: 0) {
                    NavigationLink(value: draft.id) {
                        HStack(spacing: 11) {
                            if let source = draft.sources.first {
                                Thumbnail(url: workspace.vault.source(draft.id, source.id), size: 110)
                                    .frame(width: 38, height: 47)
                                    .background(Palette.mint)
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                                    .accessibilityHidden(true)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(draftDisplayName(draft.kind))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Palette.ink)
                                Text(draft.modified, format: .dateTime.month().day().hour().minute())
                                    .font(.caption).foregroundStyle(Palette.subdued)
                            }
                            Spacer()
                        }
                        .padding(.leading, 12)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Menu {
                        Button("draft.delete", systemImage: "trash", role: .destructive) { draftToDelete = draft }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(Text("draft.actions"))
                }
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

func draftDisplayName(_ kind: Draft.Kind) -> String {
    L10n.text("kind." + kind.rawValue)
}

func makeNotice(_ notice: Workspace.Notice, share: (() -> Void)? = nil) -> Alert {
    if !notice.files.isEmpty, let share {
        return Alert(
            title: Text(verbatim: notice.title), message: Text(verbatim: notice.message),
            primaryButton: .default(Text("export.share"), action: share), secondaryButton: .cancel()
        )
    }
    return Alert(title: Text(verbatim: notice.title), message: Text(verbatim: notice.message), dismissButton: .default(Text("general.ok")))
}

struct WorkOverlay: View {
    let job: Workspace.Job
    let cancel: (() -> Void)?

    var body: some View {
        ZStack {
            Color.black.opacity(0.28).ignoresSafeArea()
            VStack(spacing: 15) {
                if let fraction = job.fraction { ProgressView(value: fraction) }
                else { ProgressView() }
                Text(verbatim: job.title).font(.headline)
                if let cancel { Button("general.cancel", action: cancel).frame(minHeight: 44) }
            }
            .padding(24)
            .frame(maxWidth: 300)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            .padding()
            .accessibilityAddTraits(.isModal)
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    var urls: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct Thumbnail: View {
    let url: URL
    let size: Int
    @State private var bitmap: UIImage?

    var body: some View {
        Group {
            if let bitmap {
                Image(uiImage: bitmap).resizable().scaledToFit()
            } else {
                Image(systemName: "photo").foregroundStyle(Palette.subdued)
            }
        }
        .task(id: url) {
            bitmap = nil
            let read = Task.detached(priority: .utility) {
                try? Images.read(url, maximumSize: size)
            }
            let image = await read.value
            if !Task.isCancelled { bitmap = image.map { UIImage(cgImage: $0) } }
        }
    }
}
