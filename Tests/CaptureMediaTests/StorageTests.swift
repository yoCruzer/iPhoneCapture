import CaptureMedia
import CoreGraphics
import Foundation
import StitchCore
import XCTest

final class StorageTests: XCTestCase {
    func testDraftRoundTripAndFlattenedCoverKeepTheOriginalImmutable() throws {
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let vault = Vault(root: directory.appending(path: "drafts"))
        let page = KnownPage(seed: 8, dark: false)
        let id = UUID()
        try vault.prepare(id)
        let sources = try [0, 167].map { offset -> Source in
            let image = try page.still(offset: offset)
            let source = Source(size: PixelSize(width: image.width, height: image.height))
            try Images.writePNG(image, to: vault.source(id, source.id))
            return source
        }

        let original = vault.source(id, sources[0].id)
        let bytes = try Data(contentsOf: original)
        var draft = try Images.makeDraft(id: id, kind: .screenshots, sources: sources) {
            try Images.read(vault.source(id, $0.id))
        }
        draft.covers.append(Cover(source: sources[0].id, x: 0, y: 50, width: 9, height: 24))
        try vault.save(draft)
        let restored = try XCTUnwrap(vault.load().first)
        XCTAssertEqual(restored, draft)
        let files = try Rendering.export(draft: restored, segment: 0, vault: vault, directory: directory.appending(path: "exports"))
        XCTAssertEqual(files.count, 1)
        let output = try Images.read(XCTUnwrap(files.first))
        XCTAssertEqual(try redPixels(output, x: 4, rows: 50..<74), Array(repeating: 0, count: 24))
        XCTAssertNotEqual(try redPixels(output, x: 4, rows: 74..<75), [0])
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        try vault.delete(id)
        XCTAssertTrue(try vault.load().isEmpty)
    }

    func testCorruptSourceLeavesManifestAndNoPartialExports() throws {
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let vault = Vault(root: directory.appending(path: "drafts"))
        let source = Source(size: PixelSize(width: 192, height: 384))
        let draft = Draft(kind: .screenshots, sources: [source], seams: [])
        try vault.prepare(draft.id)
        try Data("not an image".utf8).write(to: vault.source(draft.id, source.id))
        try vault.save(draft)
        let export = directory.appending(path: "exports")
        XCTAssertThrowsError(try Rendering.export(draft: draft, segment: 0, vault: vault, directory: export))
        XCTAssertFalse(FileManager.default.fileExists(atPath: export.path))
        XCTAssertEqual(try vault.load().first, draft)
    }

    func testRecordingKeepsContainerSuffixThroughRecoveryAndCleanup() throws {
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let vault = Vault(root: directory)
        let id = UUID()
        let recording = UUID()
        try vault.prepare(id)
        let source = Source(size: PixelSize(width: 192, height: 384))
        var draft = Draft(id: id, kind: .recording, sources: [source], seams: [])
        draft.recordingID = recording
        draft.recordingFileExtension = Vault.recordingExtension("MP4")
        let file = vault.recording(id, recording, fileExtension: draft.recordingFileExtension)
        try Data([1, 2, 3]).write(to: file)
        let abandoned = vault.recording(id, UUID(), fileExtension: "mov")
        try Data([4, 5, 6]).write(to: abandoned)
        try vault.save(draft)
        let restored = try XCTUnwrap(vault.load().first)
        XCTAssertEqual(restored.recordingFileExtension, "mp4")
        XCTAssertEqual(file.pathExtension, "mp4")
        XCTAssertEqual(vault.recording(id, recording, fileExtension: nil).pathExtension, "video")
        try vault.removeUnusedFiles(in: restored)
        XCTAssertEqual(try Data(contentsOf: file), Data([1, 2, 3]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: abandoned.path))
    }

    func testEditingSourcesKeepsRecordingAndKnownGapAfterReload() throws {
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let vault = Vault(root: directory)
        let page = KnownPage(seed: 8, dark: false)
        let images = try [0, 120, 240, 360].map { try page.still(offset: $0) }
        let size = PixelSize(width: KnownPage.width, height: KnownPage.height)
        let sources = images.map { _ in Source(size: size) }
        var draft = Draft(kind: .recording, sources: Array(sources.prefix(3)), seams: [
            Seam(before: sources[0].id, after: sources[1].id, shift: size.height, status: .gap),
            Seam(before: sources[1].id, after: sources[2].id, shift: 120, status: .confirmed),
        ])
        let recordingID = UUID()
        draft.recordingID = recordingID
        draft.recordingFileExtension = "mp4"
        draft.videoRange = VideoRange(start: 7, end: 11)
        try vault.prepare(draft.id)
        let recording = vault.recording(draft.id, recordingID, fileExtension: "mp4")
        let original = Data([1, 2, 3])
        try original.write(to: recording)
        let byID = Dictionary(uniqueKeysWithValues: zip(sources.map(\.id), images))

        let edited = try Images.makeDraft(id: draft.id, kind: draft.kind, sources: sources, originals: draft) {
            try XCTUnwrap(byID[$0.id])
        }
        try vault.save(edited)
        let restored = try XCTUnwrap(vault.load().first)
        try vault.removeUnusedFiles(in: restored)
        XCTAssertEqual(restored.recordingID, recordingID)
        XCTAssertEqual(restored.recordingFileExtension, "mp4")
        XCTAssertEqual(restored.videoRange, draft.videoRange)
        XCTAssertEqual(restored.segments, [0..<1, 1..<4])
        XCTAssertEqual(Array(restored.seams.prefix(2)), draft.seams)
        XCTAssertEqual(restored.seams.last?.status, .automatic)
        XCTAssertEqual(try? Data(contentsOf: recording), original)
    }

    func testMalformedCoverCannotBeLoadedForDisplayOrExport() throws {
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let vault = Vault(root: directory)
        let source = Source(size: PixelSize(width: 192, height: 384))
        var draft = Draft(kind: .screenshots, sources: [source], seams: [])
        draft.covers = [Cover(source: source.id, x: 182, y: 364, width: 10, height: 20)]
        try vault.save(draft)
        XCTAssertEqual(try vault.load(), [draft])

        let manifest = vault.project(draft.id).appending(path: "draft.json")
        for cover in [
            Cover(source: source.id, x: 1, y: 1, width: Int.max, height: 2),
            Cover(source: source.id, x: 0, y: 383, width: 1, height: 2),
            Cover(source: UUID(), x: 0, y: 0, width: 1, height: 1),
        ] {
            draft.covers = [cover]
            try JSONEncoder().encode(draft).write(to: manifest, options: .atomic)
            XCTAssertTrue(try vault.load().isEmpty)
            try vault.removeAbandonedProjects()
            XCTAssertTrue(FileManager.default.fileExists(atPath: manifest.path))
        }
    }

    func testSplittingKeepsOriginalWidthAndCoversAcrossOutputFiles() throws {
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let vault = Vault(root: directory.appending(path: "drafts"))
        let size = PixelSize(width: 64, height: 12_400)
        let first = Source(size: size)
        let second = Source(size: size)
        let canvas = try Images.canvas(width: size.width, height: size.height)
        let image = try XCTUnwrap(canvas.makeImage())
        var draft = Draft(kind: .screenshots, sources: [first, second], seams: [
            Seam(before: first.id, after: second.id, shift: 12_000, status: .confirmed),
        ])
        draft.covers = [Cover(source: second.id, x: 0, y: 7_990, width: 9, height: 30)]
        try vault.prepare(draft.id)
        try Images.writePNG(image, to: vault.source(draft.id, first.id))
        try Images.writePNG(image, to: vault.source(draft.id, second.id))
        let urls = try Rendering.export(draft: draft, segment: 0, vault: vault, directory: directory.appending(path: "out"))
        XCTAssertEqual(urls.map(\.lastPathComponent), ["Long Screenshot 001.png", "Long Screenshot 002.png"])
        let firstPart = try Images.read(urls[0])
        let secondPart = try Images.read(urls[1])
        XCTAssertEqual(firstPart.height, 20_000)
        XCTAssertEqual(secondPart.height, 4_400)
        XCTAssertEqual(firstPart.width, size.width)
        XCTAssertEqual(secondPart.width, size.width)
        XCTAssertEqual(try redPixels(firstPart, x: 4, rows: 19_989..<19_992), [255, 0, 0])
        XCTAssertEqual(try redPixels(secondPart, x: 4, rows: 19..<21), [0, 255])
    }
}
