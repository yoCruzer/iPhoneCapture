import Foundation
import StitchCore

public struct Vault: Sendable {
    public let root: URL

    public init(root: URL) { self.root = root }

    public static func defaultLocation() -> Vault {
        Vault(root: URL.applicationSupportDirectory.appending(path: "LongScreenshot", directoryHint: .isDirectory))
    }

    public func project(_ id: UUID) -> URL {
        root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    public func source(_ draftID: UUID, _ id: UUID) -> URL {
        project(draftID).appending(path: id.uuidString + ".png")
    }

    public static func recordingExtension(_ candidate: String) -> String {
        let lower = candidate.lowercased()
        return ["mov", "mp4", "m4v"].contains(lower) ? lower : "mov"
    }

    public func recording(_ draftID: UUID, _ id: UUID, fileExtension: String?) -> URL {
        let suffix = fileExtension.map(Self.recordingExtension) ?? "video"
        return project(draftID).appending(path: id.uuidString + "." + suffix)
    }

    public func prepare(_ id: UUID) throws {
        try FileManager.default.createDirectory(at: project(id), withIntermediateDirectories: true)
        var folder = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        #if os(iOS)
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: project(id).path
        )
        #endif
    }

    public func save(_ draft: Draft) throws {
        try prepare(draft.id)
        try JSONEncoder().encode(draft).write(to: manifest(draft.id), options: .atomic)
    }

    public func load() throws -> [Draft] {
        if !FileManager.default.fileExists(atPath: root.path) { return [] }
        let folders = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        return folders.compactMap { folder in
            guard let id = UUID(uuidString: folder.lastPathComponent),
                  let data = try? Data(contentsOf: manifest(id)),
                  let draft = try? JSONDecoder().decode(Draft.self, from: data),
                  draft.id == id, isValid(draft) else { return nil }
            return draft
        }.sorted { $0.modified > $1.modified }
    }

    /// Remove source files from imports interrupted before their first atomic commit.
    public func removeAbandonedProjects() throws {
        guard FileManager.default.fileExists(atPath: root.path) else { return }
        for url in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            guard let id = UUID(uuidString: url.lastPathComponent),
                  let files = try? FileManager.default.contentsOfDirectory(at: project(id), includingPropertiesForKeys: nil),
                  !files.contains(where: { $0.lastPathComponent == manifest(id).lastPathComponent }) else { continue }
            try delete(id)
        }
    }

    /// Called at launch before any editing tasks exist. Undo state only lives for the current session.
    public func removeUnusedFiles(in draft: Draft) throws {
        let protected = Set(draft.sources.map { source(draft.id, $0.id).lastPathComponent })
            .union([manifest(draft.id).lastPathComponent])
        let recordingName = draft.recordingID.map {
            recording(draft.id, $0, fileExtension: draft.recordingFileExtension).lastPathComponent
        }
        for url in try FileManager.default.contentsOfDirectory(at: project(draft.id), includingPropertiesForKeys: nil) {
            let name = url.lastPathComponent
            if !protected.contains(name), name != recordingName,
               UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil,
               ["png", "video", "mov", "mp4", "m4v"].contains(url.pathExtension) {
                try FileManager.default.removeItem(at: url)
            }
        }
    }

    public func delete(_ id: UUID) throws {
        let location = project(id)
        if FileManager.default.fileExists(atPath: location.path) {
            try FileManager.default.removeItem(at: location)
        }
    }

    private func manifest(_ id: UUID) -> URL {
        project(id).appending(path: "draft.json")
    }

    private func isValid(_ draft: Draft) -> Bool {
        guard let first = draft.sources.first, draft.seams.count == draft.sources.count - 1,
              draft.header >= 0, draft.footer >= 0,
              Set(draft.sources.map(\.id)).count == draft.sources.count,
              draft.sources.allSatisfy({
                  $0.size.width == first.size.width && (1...24_000).contains($0.size.width)
                      && (1...24_000).contains($0.size.height)
              }) else { return false }
        let sizes = Dictionary(uniqueKeysWithValues: draft.sources.map { ($0.id, $0.size) })
        guard draft.covers.allSatisfy({ cover in
            guard let size = sizes[cover.source], (0..<size.width).contains(cover.x),
                  (0..<size.height).contains(cover.y) else { return false }
            return (1...(size.width - cover.x)).contains(cover.width)
                && (1...(size.height - cover.y)).contains(cover.height)
        }) else { return false }
        return draft.seams.enumerated().allSatisfy { index, seam in
            seam.before == draft.sources[index].id && seam.after == draft.sources[index + 1].id
                && (-24_000...48_000).contains(seam.shift) && (-24_000...48_000).contains(seam.originalShift)
        }
    }
}
