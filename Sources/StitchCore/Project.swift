import Foundation

public struct PixelSize: Codable, Equatable, Sendable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

public struct Source: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var size: PixelSize
    public var time: Double?

    public init(id: UUID = UUID(), size: PixelSize, time: Double? = nil) {
        self.id = id
        self.size = size
        self.time = time
    }
}

public enum SeamStatus: String, Codable, Sendable {
    case automatic, review, confirmed, gap
}

public struct Seam: Codable, Equatable, Identifiable, Sendable {
    public var before: UUID
    public var after: UUID
    // A row at offset n in the lower image corresponds to row n + shift in the upper one.
    public var shift: Int
    public var status: SeamStatus
    public var originalShift: Int
    public var originalStatus: SeamStatus

    public var id: UUID { after }

    public init(before: UUID, after: UUID, shift: Int, status: SeamStatus) {
        self.before = before
        self.after = after
        self.shift = shift
        self.status = status
        self.originalShift = shift
        self.originalStatus = status
    }

    public mutating func reset() {
        shift = originalShift
        status = originalStatus
    }
}

public struct Cover: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var source: UUID
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(source: UUID, x: Int, y: Int, width: Int, height: Int) {
        self.id = UUID()
        self.source = source
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct VideoRange: Codable, Equatable, Sendable {
    public var start: Double
    public var end: Double

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }
}

public struct Draft: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case screenshots, recording, example
    }

    public var id: UUID
    public var kind: Kind
    public var sources: [Source]
    public var seams: [Seam]
    public var header: Int
    public var footer: Int
    public var retainBars = true
    public var trimTop = 0
    public var trimBottom = 0
    public var covers: [Cover] = []
    public var recordingID: UUID?
    public var recordingFileExtension: String?
    public var videoRange: VideoRange?
    public var modified = Date()

    public init(
        id: UUID = UUID(), kind: Kind, sources: [Source], seams: [Seam],
        header: Int = 0, footer: Int = 0
    ) {
        self.id = id
        self.kind = kind
        self.sources = sources
        self.seams = seams
        self.header = header
        self.footer = footer
    }

    public var segments: [Range<Int>] {
        guard !sources.isEmpty else { return [] }
        var start = 0
        var ranges: [Range<Int>] = []
        for (index, seam) in seams.enumerated() where seam.status == .gap {
            ranges.append(start..<(index + 1))
            start = index + 1
        }
        ranges.append(start..<sources.count)
        return ranges
    }

    public func canExport(segment: Int) -> Bool {
        guard segments.indices.contains(segment) else { return false }
        let range = segments[segment]
        return seams[range.lowerBound..<(range.upperBound - 1)].allSatisfy { $0.status != .review }
    }

    public func layout(segment: Int) -> LongImageLayout? {
        guard segments.indices.contains(segment) else { return nil }
        let range = segments[segment]
        let width = sources[range.lowerBound].size.width
        var entries: [LongImageLayout.Entry] = []
        var outputY = 0
        for index in range {
            let source = sources[index]
            let first = index == range.lowerBound
            let last = index == range.upperBound - 1
            let end = last && retainBars ? source.size.height : max(1, source.size.height - footer)
            let start: Int
            if first {
                start = retainBars ? 0 : min(header, end - 1)
            } else {
                let previous = sources[index - 1]
                let cut = max(1, previous.size.height - footer) - seams[index - 1].shift
                start = min(end - 1, max(header, cut))
            }
            entries.append(.init(source: source, rows: start..<end, y: outputY))
            outputY += end - start
        }
        let top = min(max(0, trimTop), outputY - 1)
        let bottom = min(max(0, trimBottom), outputY - top - 1)
        let visible = top..<(outputY - bottom)
        let cropped = entries.compactMap { entry -> LongImageLayout.Entry? in
            let overlap = entry.outputRows.clamped(to: visible)
            guard !overlap.isEmpty else { return nil }
            let start = entry.rows.lowerBound + overlap.lowerBound - entry.y
            return .init(source: entry.source, rows: start..<(start + overlap.count), y: overlap.lowerBound - top)
        }
        return LongImageLayout(width: width, height: visible.count, entries: cropped)
    }
}

public struct LongImageLayout: Equatable, Sendable {
    public struct Entry: Equatable, Identifiable, Sendable {
        public var source: Source
        public var rows: Range<Int>
        public var y: Int
        public var id: UUID { source.id }
        public var outputRows: Range<Int> { y..<(y + rows.count) }
    }

    public var width: Int
    public var height: Int
    public var entries: [Entry]

    public var exportRanges: [Range<Int>] {
        guard width > 0, height > 0 else { return [] }
        let maximumHeight = max(1, min(20_000, 20_000_000 / width))
        return stride(from: 0, to: height, by: maximumHeight).map {
            $0..<min($0 + maximumHeight, height)
        }
    }
}
