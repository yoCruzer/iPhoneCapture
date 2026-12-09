import Foundation
import StitchCore
import XCTest

final class ProjectTests: XCTestCase {
    func testOverlapsAndTrimMapToContiguousSourceRows() throws {
        let sources = (0..<3).map { _ in Source(size: PixelSize(width: 400, height: 700)) }
        var draft = Draft(
            kind: .screenshots, sources: sources, seams: [
                Seam(before: sources[0].id, after: sources[1].id, shift: 320, status: .automatic),
                Seam(before: sources[1].id, after: sources[2].id, shift: 280, status: .automatic),
            ], header: 44, footer: 50
        )
        let full = try XCTUnwrap(draft.layout(segment: 0))
        XCTAssertEqual(full.entries.map(\.rows), [0..<650, 330..<650, 370..<700])
        XCTAssertEqual(full.height, 1_300)

        draft.retainBars = false
        draft.trimTop = 12
        draft.trimBottom = 18
        let trimmed = try XCTUnwrap(draft.layout(segment: 0))
        XCTAssertEqual(trimmed.entries.map(\.rows), [56..<650, 330..<650, 370..<632])
        XCTAssertEqual(trimmed.height, 1_176)
        XCTAssertEqual(trimmed.entries.map(\.y), [0, 594, 914])
    }

    func testUncertainSeamBlocksExportAndGapSeparatesSegments() throws {
        let sources = (0..<4).map { _ in Source(size: PixelSize(width: 400, height: 700)) }
        var draft = Draft(
            kind: .recording, sources: sources, seams: [
                Seam(before: sources[0].id, after: sources[1].id, shift: 330, status: .review),
                Seam(before: sources[1].id, after: sources[2].id, shift: 700, status: .gap),
                Seam(before: sources[2].id, after: sources[3].id, shift: 405, status: .automatic),
            ]
        )
        XCTAssertEqual(draft.segments, [0..<2, 2..<4])
        XCTAssertFalse(draft.canExport(segment: 0))
        XCTAssertTrue(draft.canExport(segment: 1))
        XCTAssertFalse(draft.canExport(segment: 2))
        draft.seams[0].shift = 320
        draft.seams[0].status = .confirmed
        XCTAssertTrue(draft.canExport(segment: 0))
        draft.seams[0].reset()
        XCTAssertEqual(draft.seams[0].shift, 330)
        XCTAssertFalse(draft.canExport(segment: 0))
        XCTAssertEqual(draft.layout(segment: 1)?.entries.map(\.id), [sources[2].id, sources[3].id])
    }

    func testOriginalWidthSegmentationIsContiguousAndRespectsBothCaps() throws {
        let sources = (0..<14).map { _ in Source(size: PixelSize(width: 1_170, height: 2_532)) }
        let draft = Draft(
            kind: .screenshots, sources: sources,
            seams: zip(sources, sources.dropFirst()).map {
                Seam(before: $0.id, after: $1.id, shift: 1_702, status: .automatic)
            }
        )
        let layout = try XCTUnwrap(draft.layout(segment: 0))
        let ranges = layout.exportRanges
        XCTAssertEqual(ranges.count, 2)
        XCTAssertEqual(ranges.first?.lowerBound, 0)
        XCTAssertEqual(ranges[0].upperBound, ranges[1].lowerBound)
        XCTAssertEqual(ranges.last?.upperBound, layout.height)
        for range in ranges {
            XCTAssertLessThanOrEqual(range.count, 20_000)
            XCTAssertLessThanOrEqual(range.count * layout.width, 20_000_000)
        }
    }

    func testBlankDuplicateAndRepeatingRowsRequireReview() {
        let height = 400
        for pattern in [
            (0..<height * Scan.lanes).map { _ in UInt8(225) },
            (0..<height * Scan.lanes).map { UInt8((($0 / Scan.lanes) % 31) * 6) },
            (0..<height * Scan.lanes).map { UInt8(truncatingIfNeeded: ($0 ^ ($0 * 41)) * 9) },
        ] {
            let screen = Scan(height: height, values: pattern)
            XCTAssertFalse(Matcher.match(screen, screen).reliable)
        }
    }

    func testNativeHeightMatchingChecksEveryPixelOffset() {
        let height = 2_532
        func viewport(start: Int) -> Scan {
            let values = (0..<(height * Scan.lanes)).map { index -> UInt8 in
                var sample = UInt32((start * Scan.lanes) + index)
                sample = (sample ^ (sample >> 16)) &* 0x7feb352d
                sample = (sample ^ (sample >> 15)) &* 0x846ca68b
                return UInt8(truncatingIfNeeded: sample ^ (sample >> 16))
            }
            return Scan(height: height, values: values)
        }
        let upper = viewport(start: 0)
        for shift in [871, 872, 873] {
            let lower = viewport(start: shift)
            let forward = Matcher.match(upper, lower)
            XCTAssertTrue(forward.reliable)
            XCTAssertEqual(forward.shift, shift)
            let backward = Matcher.match(lower, upper, bidirectional: true)
            XCTAssertTrue(backward.reliable)
            XCTAssertEqual(backward.shift, -shift)
        }
        XCTAssertFalse(Matcher.match(upper, upper).reliable)
        XCTAssertFalse(Matcher.match(upper, viewport(start: height)).reliable)
    }
}
