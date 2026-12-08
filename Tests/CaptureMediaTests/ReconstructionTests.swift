import CaptureMedia
import CoreGraphics
import Foundation
import StitchCore
import XCTest

final class ReconstructionTests: XCTestCase {
    func testThirtyScreenshotGroupsAgainstIndependentPixelRows() throws {
        var correct = 0
        var flagged = 0
        for seed in 0..<30 {
            let page = KnownPage(seed: seed, dark: seed.isMultiple(of: 2))
            let bars = !seed.isMultiple(of: 5)
            let start = (seed * 11) % 29
            let offsets = [start, start + 110 + seed, start + 283 + seed * 2, start + 451 + seed * 2]
            let images = try offsets.map { try page.still(offset: $0, bars: bars) }
            let sources = images.map { Source(size: PixelSize(width: $0.width, height: $0.height)) }
            let byID = Dictionary(uniqueKeysWithValues: zip(sources.map(\.id), images))
            let draft = try Images.makeDraft(id: UUID(), kind: .screenshots, sources: sources) {
                try XCTUnwrap(byID[$0.id])
            }
            if !draft.canExport(segment: 0) {
                flagged += 1
                continue
            }
            let layout = try XCTUnwrap(draft.layout(segment: 0))
            let result = try Rendering.render(layout: layout, rows: 0..<layout.height, covers: []) { source, _ in
                try XCTUnwrap(byID[source.id])
            }
            let startRow = bars ? KnownPage.header : 0
            let bodyHeight = bars ? KnownPage.body : KnownPage.height
            let expected = (start..<(offsets[3] + bodyHeight)).map(page.marker)
            XCTAssertEqual(result.height, KnownPage.height + offsets[3] - start, "seed \(seed)")
            let actual = try redPixels(result, x: 4, rows: startRow..<min(result.height, startRow + expected.count))
            XCTAssertEqual(actual, expected, "seed \(seed), seams \(draft.seams.map(\.shift)), bars \(draft.header)/\(draft.footer)")
            if actual == expected { correct += 1 }
        }
        print("Screenshot truth: \(correct)/30 exact, \(flagged)/30 flagged")
        XCTAssertGreaterThanOrEqual(correct, 27)
        XCTAssertEqual(correct + flagged, 30)
    }

    func testThirtyEncodedRecordingsAgainstKnownViewportOffsets() async throws {
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var correct = 0
        var flagged = 0
        for seed in 0..<30 {
            let page = KnownPage(seed: seed, dark: seed.isMultiple(of: 2))
            let bars = !seed.isMultiple(of: 5)
            let start = seed % 18
            let step = 9 + seed % 9
            var offsets = [start, start]
            offsets += (1...14).map { start + $0 * step }
            if seed.isMultiple(of: 3) {
                offsets += [start + 13 * step, start + 12 * step, start + 12 * step, start + 13 * step, start + 14 * step]
            }
            offsets += (15...24).map { start + $0 * step }
            let last = try XCTUnwrap(offsets.last)
            offsets += [last, last, last]
            let url = directory.appending(path: "truth-\(seed).mov")
            let frames = try offsets.map { try page.still(offset: $0, bars: bars) }
            try await writeMovie(frames, to: url)
            let duration = try await Recording.duration(url)
            var saved: [UUID: CGImage] = [:]
            do {
                let draft = try await Recording.convert(
                    url, id: UUID(), recordingID: UUID(), range: VideoRange(start: 0, end: duration)
                ) { source, bitmap in saved[source.id] = bitmap }
                if draft.segments.count > 1 || !draft.canExport(segment: 0) {
                    flagged += 1
                    continue
                }
                let layout = try XCTUnwrap(draft.layout(segment: 0))
                let expectedShift = last - start
                let plannedRows = draft.seams.reduce(0) { $0 + $1.shift }
                let expectedHeight = KnownPage.height + expectedShift
                let result = try Rendering.render(layout: layout, rows: 0..<layout.height, covers: []) { source, _ in
                    try XCTUnwrap(saved[source.id])
                }
                let bodyStart = bars ? KnownPage.header : 0
                let bodyEnd = min(result.height - (bars ? KnownPage.footer : 0), bodyStart + (bars ? KnownPage.body : KnownPage.height) + expectedShift)
                let preview = try redPixels(result, x: 4, rows: bodyStart..<bodyEnd)
                let expected = (0..<preview.count).map { page.marker(start + $0) }
                // The codec changes color values; the row marker sequence still identifies its source rows.
                let errors = zip(preview, expected).filter { abs(Int($0) - Int($1)) > 24 }.count
                XCTAssertEqual(plannedRows, expectedShift, "seed \(seed), shifts \(draft.seams.map(\.shift))")
                XCTAssertEqual(layout.height, expectedHeight, "seed \(seed)")
                XCTAssertLessThanOrEqual(errors, max(2, expected.count / 40), "seed \(seed), bar estimates \(draft.header)/\(draft.footer)")
                if layout.height == expectedHeight, plannedRows == expectedShift, errors <= max(2, expected.count / 40) { correct += 1 }
            } catch {
                XCTFail("seed \(seed): \(error)")
            }
        }
        print("Recording truth: \(correct)/30 correct, \(flagged)/30 flagged")
        XCTAssertGreaterThanOrEqual(correct, 27)
        XCTAssertEqual(correct + flagged, 30)
    }

    func testTwentyAmbiguousScreenshotGroupsNeverAutoExport() throws {
        for seed in 0..<20 {
            let a = KnownPage(seed: seed, dark: seed.isMultiple(of: 2))
            let b = KnownPage(seed: seed + 49, dark: !seed.isMultiple(of: 2))
            let upper = try a.still(offset: 0)
            let lower = seed.isMultiple(of: 2) ? upper : try b.still(offset: 540)
            let size = PixelSize(width: upper.width, height: upper.height)
            let sources = [Source(size: size), Source(size: size)]
            let draft = try Images.makeDraft(id: UUID(), kind: .screenshots, sources: sources) {
                $0.id == sources[0].id ? upper : lower
            }
            XCTAssertEqual(draft.seams.first?.status, .review, "seed \(seed)")
            XCTAssertFalse(draft.canExport(segment: 0))
        }
    }

    func testDemoReconstructsInBothLanguages() throws {
        for chinese in [true, false] {
            let images = try Example.screenshots(chinese: chinese)
            let sources = images.map { Source(size: PixelSize(width: $0.width, height: $0.height)) }
            let byID = Dictionary(uniqueKeysWithValues: zip(sources.map(\.id), images))
            let draft = try Images.makeDraft(id: UUID(), kind: .example, sources: sources) {
                try XCTUnwrap(byID[$0.id])
            }
            XCTAssertTrue(draft.canExport(segment: 0), "Chinese: \(chinese), \(draft.seams)")
            XCTAssertEqual(draft.seams.map(\.shift), [365, 384, 332])
        }
    }

    func testWriteOptionalSimulatorFixtures() async throws {
        guard let folder = ProcessInfo.processInfo.environment["IPHONECAPTURE_SIM_FIXTURES"] else {
            throw XCTSkip("Set IPHONECAPTURE_SIM_FIXTURES to generate synthetic Photos picker inputs.")
        }
        let directory = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let page = KnownPage(seed: 15, dark: false)
        for (index, offset) in [0, 140, 280].enumerated() {
            let image = try page.still(offset: offset)
            try Images.writePNG(image, to: directory.appending(path: "Shot-\(index + 1).png"))
        }
        let video = directory.appending(path: "Scrolling.mov")
        if FileManager.default.fileExists(atPath: video.path) { try FileManager.default.removeItem(at: video) }
        let offsets = [0, 0] + Array(stride(from: 16, through: 368, by: 16)) + [368, 368, 368]
        try await writeMovie(offsets.map { try page.still(offset: $0) }, to: video)
        let duration = try await Recording.duration(video)
        XCTAssertGreaterThan(duration, 1)
    }

    func testFinalUnverifiedFrameIsExposedAsAGap() async throws {
        let page = KnownPage(seed: 9, dark: true)
        let file = temporary().appendingPathExtension("mov")
        defer { try? FileManager.default.removeItem(at: file) }
        let offsets = [0, 0, 18, 36, 54, 72, 90, 90, 808, 808]
        try await writeMovie(offsets.map { try page.still(offset: $0) }, to: file)
        let duration = try await Recording.duration(file)
        let draft = try await Recording.convert(
            file, id: UUID(), recordingID: UUID(), range: .init(start: 0, end: duration)
        ) { _, _ in }
        XCTAssertEqual(draft.segments.count, 2)
        XCTAssertEqual(draft.seams.last?.status, .gap)
    }

    func testRecordingCancellationDoesNotFinalizeAnIncompleteDraft() async throws {
        let page = KnownPage(seed: 10, dark: false)
        let file = temporary().appendingPathExtension("mov")
        defer { try? FileManager.default.removeItem(at: file) }
        try await writeMovie([0, 0, 16, 32, 48].map { try page.still(offset: $0) }, to: file)
        let duration = try await Recording.duration(file)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await Recording.convert(
                file, id: UUID(), recordingID: UUID(), range: .init(start: 0, end: duration)
            ) { _, _ in XCTFail("Cancelled work should not publish a frame") }
        }
        do {
            _ = try await task.value
            XCTFail("Cancelled work returned a draft")
        } catch is CancellationError {
            // Expected.
        }
    }

    func testEncodedJumpRemainsTwoExportableSegments() async throws {
        let page = KnownPage(seed: 6, dark: false)
        let file = temporary().appendingPathExtension("mov")
        defer { try? FileManager.default.removeItem(at: file) }
        let offsets = [0, 0, 18, 36, 54, 72, 90] + [750, 750, 750, 750, 750, 750, 766, 782, 798, 814, 830, 830, 830]
        try await writeMovie(offsets.map { try page.still(offset: $0) }, to: file)
        let duration = try await Recording.duration(file)
        let draft = try await Recording.convert(file, id: UUID(), recordingID: UUID(), range: .init(start: 0, end: duration)) { _, _ in }
        XCTAssertEqual(draft.segments.count, 2)
        XCTAssertEqual(draft.seams.filter { $0.status == .gap }.count, 1)
        XCTAssertTrue(draft.canExport(segment: 0))
        XCTAssertTrue(draft.canExport(segment: 1))
    }
}

func temporary() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "LongScreenshotTest-" + UUID().uuidString)
}

func redPixels(_ image: CGImage, x: Int, rows: Range<Int>) throws -> [UInt8] {
    let canvas = try Images.canvas(width: image.width, height: image.height)
    canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let bytes = try XCTUnwrap(canvas.data).assumingMemoryBound(to: UInt8.self)
    return rows.map { bytes[$0 * canvas.bytesPerRow + x * 4] }
}
