import CaptureMedia
import CoreTransferable
import Foundation
import Photos
import PhotosUI
import StitchCore
import SwiftUI
import UniformTypeIdentifiers

enum L10n {
    static func text(_ key: String) -> String {
        NSLocalizedString(key, comment: "")
    }

    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: text(key), locale: Locale.current, arguments: arguments)
    }
}

private struct ImportedPhoto: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { file in
            ImportedPhoto(url: try ImportCopy.make(file.file))
        }
    }
}

private struct ImportedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { file in
            ImportedMovie(url: try ImportCopy.make(file.file))
        }
    }
}

private enum ImportCopy {
    static let root = FileManager.default.temporaryDirectory.appending(path: "LongScreenshot-Imports")

    static func cleanPreviousSession() {
        if FileManager.default.fileExists(atPath: root.path) { try? FileManager.default.removeItem(at: root) }
    }

    static func make(_ original: URL) throws -> URL {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let target = root.appending(path: UUID().uuidString)
            .appendingPathExtension(original.pathExtension)
        try FileManager.default.copyItem(at: original, to: target)
        return target
    }
}

struct RecordingInput: Identifiable, Sendable {
    let id = UUID()
    let url: URL
    let duration: Double
    let existing: Draft?

    var initialRange: VideoRange {
        existing?.videoRange ?? VideoRange(start: 0, end: min(Recording.maximumDuration, duration))
    }
}

private struct PreparedDraft: Sendable {
    let draft: Draft
    let isNew: Bool
    let created: [URL]

    func discard(vault: Vault) {
        if isNew {
            try? vault.delete(draft.id)
        } else {
            for url in created { try? FileManager.default.removeItem(at: url) }
        }
    }
}

@MainActor
final class Workspace: ObservableObject {
    struct Job {
        let id = UUID()
        var title: String
        var fraction: Double?
    }

    struct Notice: Identifiable {
        let id = UUID()
        var title: String
        var message: String
        var files: [URL] = []
    }

    struct SharedFiles: Identifiable {
        let id = UUID()
        let urls: [URL]
    }

    let vault: Vault
    @Published private(set) var drafts: [Draft] = []
    @Published private(set) var job: Job?
    @Published private(set) var isSavingPhotos = false
    @Published private(set) var opened: UUID?
    @Published var notice: Notice?
    @Published var trim: RecordingInput?
    @Published var share: SharedFiles?
    private var workTask: Task<Void, Never>?
    private var undoHistory: [UUID: [Draft]] = [:]
    private var loaded = false
    private let transferRoot = FileManager.default.temporaryDirectory.appending(path: "LongScreenshot-Exports")

    init(vault: Vault = .defaultLocation()) { self.vault = vault }

    func load() {
        guard !loaded else { return }
        loaded = true
        do {
            ImportCopy.cleanPreviousSession()
            try? vault.removeAbandonedProjects()
            drafts = try vault.load()
            for value in drafts { try? vault.removeUnusedFiles(in: value) }
            let stale = try? FileManager.default.contentsOfDirectory(
                at: transferRoot, includingPropertiesForKeys: [.contentModificationDateKey]
            )
            for directory in stale ?? [] {
                let date = try? directory.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                if let date, date < Date().addingTimeInterval(-86_400) { try? FileManager.default.removeItem(at: directory) }
            }
        } catch {
            show(error)
        }
    }

    func draft(_ id: UUID) -> Draft? { drafts.first { $0.id == id } }

    func importPhotos(_ items: [PhotosPickerItem], into existing: Draft? = nil) {
        guard !items.isEmpty else { return }
        if let existing, !existing.covers.isEmpty { return }
        let vault = self.vault
        let id = existing?.id ?? UUID()
        run("job.images") { report in
            var files: [URL] = []
            do {
                var sources = existing?.sources ?? []
                guard sources.count + items.count >= 2 else { throw MediaError.tooFewImages }
                try vault.prepare(id)
                for (index, item) in items.enumerated() {
                    try Task.checkCancellation()
                    let number = sources.count + 1
                    let file: ImportedPhoto
                    do {
                        guard let input = try await item.loadTransferable(type: ImportedPhoto.self) else {
                            throw MediaError.unreadableImage(number)
                        }
                        file = input
                    } catch {
                        try Task.checkCancellation()
                        if (error as NSError).isStorageError { throw MediaError.storage }
                        throw MediaError.unreadableImage(number)
                    }
                    defer { try? FileManager.default.removeItem(at: file.url) }
                    try Task.checkCancellation()
                    let source = try autoreleasepool {
                        let image: CGImage
                        do { image = try Images.read(file.url) }
                        catch { throw MediaError.unreadableImage(number) }
                        let source = Source(size: PixelSize(width: image.width, height: image.height))
                        if image.width >= image.height || sources.first.map({ $0.size.width != image.width }) == true {
                            throw MediaError.incompatibleSize(number)
                        }
                        let target = vault.source(id, source.id)
                        files.append(target)
                        try Images.writePNG(image, to: target)
                        return source
                    }
                    sources.append(source)
                    report(Double(index + 1) / Double(items.count) * 0.65)
                }
                let result = try Images.makeDraft(
                    id: id, kind: existing?.kind ?? .screenshots, sources: sources, originals: existing
                ) { source in try Images.read(vault.source(id, source.id)) }
                return PreparedDraft(draft: result, isNew: existing == nil, created: files)
            } catch {
                if existing == nil { try? vault.delete(id) }
                else { for file in files { try? FileManager.default.removeItem(at: file) } }
                throw error
            }
        } discard: { $0.discard(vault: vault) } success: { [weak self] prepared in
            try self?.commit(prepared.draft, remembering: existing)
            if existing == nil { self?.opened = id }
        }
    }

    func example(chinese: Bool) {
        let vault = self.vault
        let id = UUID()
        run("job.example") { _ in
            do {
                try vault.prepare(id)
                let sources = try Example.screenshots(chinese: chinese).map { image in
                    try Task.checkCancellation()
                    let source = Source(size: PixelSize(width: image.width, height: image.height))
                    try Images.writePNG(image, to: vault.source(id, source.id))
                    return source
                }
                let draft = try Images.makeDraft(id: id, kind: .example, sources: sources) {
                    try Images.read(vault.source(id, $0.id))
                }
                return PreparedDraft(draft: draft, isNew: true, created: [])
            } catch {
                try? vault.delete(id)
                throw error
            }
        } discard: { $0.discard(vault: vault) } success: { [weak self] prepared in
            try self?.commit(prepared.draft)
            self?.opened = id
        }
    }

    func updateOrder(_ sources: [Source], previous: Draft) {
        guard previous.covers.isEmpty else { return }
        let vault = self.vault
        run("job.images") { _ in
            try Images.makeDraft(id: previous.id, kind: previous.kind, sources: sources, originals: previous) {
                try Images.read(vault.source(previous.id, $0.id))
            }
        } success: { [weak self] draft in
            try self?.commit(draft, remembering: previous)
        }
    }

    func chooseMovie(_ item: PhotosPickerItem) {
        run("job.videoImport") { _ in
            guard let movie = try await item.loadTransferable(type: ImportedMovie.self) else {
                throw MediaError.unsupportedVideo
            }
            do {
                try Task.checkCancellation()
                let duration = try await Recording.duration(movie.url)
                return RecordingInput(url: movie.url, duration: duration, existing: nil)
            } catch {
                try? FileManager.default.removeItem(at: movie.url)
                throw error
            }
        } discard: { try? FileManager.default.removeItem(at: $0.url) } success: { [weak self] input in
            self?.trim = input
        }
    }

    func retrim(_ draft: Draft) {
        guard draft.covers.isEmpty, let recordingID = draft.recordingID else { return }
        let url = vault.recording(draft.id, recordingID, fileExtension: draft.recordingFileExtension)
        run("job.videoImport") { _ in
            try await RecordingInput(url: url, duration: Recording.duration(url), existing: draft)
        } success: { [weak self] input in
            self?.trim = input
        }
    }

    func closeTrim(_ input: RecordingInput) {
        if job == nil {
            if input.existing == nil { try? FileManager.default.removeItem(at: input.url) }
            if trim?.id == input.id { trim = nil }
        }
    }

    func convert(_ input: RecordingInput, range: VideoRange) {
        let vault = self.vault
        let id = input.existing?.id ?? UUID()
        let recordingID = input.existing?.recordingID ?? UUID()
        let fileExtension = input.existing == nil
            ? Vault.recordingExtension(input.url.pathExtension) : input.existing?.recordingFileExtension
        run("job.convert") { report in
            var files: [URL] = []
            do {
                try vault.prepare(id)
                let recording = vault.recording(id, recordingID, fileExtension: fileExtension)
                if input.existing == nil {
                    try FileManager.default.copyItem(at: input.url, to: recording)
                    files.append(recording)
                }
                var draft = try await Recording.convert(
                    recording, id: id, recordingID: recordingID, range: range
                ) { source, image in
                    let target = vault.source(id, source.id)
                    files.append(target)
                    try Images.writePNG(image, to: target)
                } progress: { report($0) }
                draft.recordingFileExtension = fileExtension
                return PreparedDraft(draft: draft, isNew: input.existing == nil, created: files)
            } catch {
                if input.existing == nil { try? vault.delete(id) }
                else { for file in files { try? FileManager.default.removeItem(at: file) } }
                throw error
            }
        } discard: { $0.discard(vault: vault) } success: { [weak self] prepared in
            try self?.commit(prepared.draft, remembering: input.existing)
            if input.existing == nil {
                try? FileManager.default.removeItem(at: input.url)
                self?.opened = id
            }
            self?.trim = nil
        }
    }

    func edit(_ current: Draft, change: (inout Draft) -> Void) {
        guard job == nil else { return }
        var next = current
        change(&next)
        guard next != current else { return }
        do { try commit(next, remembering: current) }
        catch { show(error) }
    }

    func canUndo(_ id: UUID) -> Bool { undoHistory[id]?.isEmpty == false }

    func undo(_ id: UUID) {
        guard job == nil, let previous = undoHistory[id]?.last else { return }
        do {
            try commit(previous)
            undoHistory[id]?.removeLast()
        } catch { show(error) }
    }

    func delete(_ id: UUID) {
        guard job == nil else { return }
        do {
            try vault.delete(id)
            drafts.removeAll { $0.id == id }
            undoHistory[id] = nil
        } catch { show(error) }
    }

    func export(_ draft: Draft, segment: Int, toPhotos: Bool) {
        let vault = self.vault
        let directory = transferRoot.appending(path: UUID().uuidString)
        run("job.export") { _ in
            try Rendering.export(draft: draft, segment: segment, vault: vault, directory: directory)
        } discard: { _ in try? FileManager.default.removeItem(at: directory) } success: { [weak self] files in
            guard let self else { return }
            if toPhotos {
                // Finish rendering first so a permission refusal still leaves shareable files.
                self.isSavingPhotos = true
                Task {
                    await self.saveToPhotos(files)
                    self.isSavingPhotos = false
                }
            } else {
                self.share = SharedFiles(urls: files)
            }
        }
    }

    func cancel() { workTask?.cancel() }

    func handlePhotoFallback(_ notice: Notice) {
        self.notice = nil
        Task { @MainActor in
            await Task.yield()
            share = SharedFiles(urls: notice.files)
        }
    }

    private func saveToPhotos(_ files: [URL]) async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            notice = Notice(title: L10n.text("error.permission"), message: L10n.text("error.permission.detail"), files: files)
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                for file in files {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: file, options: nil)
                }
            }
            notice = Notice(title: L10n.text("saved.title"), message: L10n.format("saved.detail", files.count))
        } catch {
            notice = Notice(title: L10n.text("error.photos"), message: L10n.text("error.permission.detail"), files: files)
        }
    }

    private func commit(_ value: Draft, remembering previous: Draft? = nil) throws {
        var draft = value
        draft.modified = Date()
        try vault.save(draft)
        if let previous {
            undoHistory[value.id, default: []].append(previous)
            if (undoHistory[value.id]?.count ?? 0) > 25 { undoHistory[value.id]?.removeFirst() }
        }
        drafts.removeAll { $0.id == draft.id }
        drafts.insert(draft, at: 0)
    }

    private func run<T: Sendable>(
        _ title: String,
        work: @escaping @Sendable (@escaping @Sendable (Double) -> Void) async throws -> T,
        discard: @escaping (T) -> Void = { _ in },
        success: @escaping (T) throws -> Void
    ) {
        guard job == nil, !isSavingPhotos else { return }
        let next = Job(title: L10n.text(title))
        job = next
        let report: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor [weak self] in
                guard self?.job?.id == next.id else { return }
                self?.job?.fraction = fraction
            }
        }
        workTask = Task {
            let worker = Task.detached(priority: .userInitiated) { try await work(report) }
            defer { job = nil; workTask = nil }
            do {
                let result = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: {
                    worker.cancel()
                }
                do {
                    try Task.checkCancellation()
                    try success(result)
                } catch {
                    discard(result)
                    throw error
                }
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled { show(error) }
            }
        }
    }

    private func show(_ error: Error) {
        #if DEBUG
        let diagnostic = error as NSError
        print("Long Screenshot operation failed: \(diagnostic.domain) (\(diagnostic.code))")
        #endif
        let message: String
        switch error {
        case MediaError.unreadableImage(let index): message = L10n.format("error.image", index)
        case MediaError.incompatibleSize(let index): message = L10n.format("error.size", index)
        case MediaError.tooFewImages: message = L10n.text("error.count")
        case MediaError.unsupportedVideo: message = L10n.text("error.video")
        case MediaError.invalidRange: message = L10n.text("error.range")
        case MediaError.noScroll: message = L10n.text("error.noScroll")
        case MediaError.incomplete: message = L10n.text("error.incomplete")
        case MediaError.storage: message = L10n.text("error.storage")
        default: message = L10n.text((error as NSError).isStorageError ? "error.storage" : "error.generic")
        }
        notice = Notice(title: L10n.text("error.title"), message: message)
    }
}

private extension NSError {
    var isStorageError: Bool {
        (domain == NSCocoaErrorDomain && code == NSFileWriteOutOfSpaceError)
            || (domain == NSPOSIXErrorDomain && code == Int(ENOSPC))
    }
}
