import AVFoundation
import CoreImage
import Foundation
import StitchCore

public enum Recording {
    public static let maximumDuration: Double = 60

    public static func duration(_ url: URL) async throws -> Double {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw MediaError.unsupportedVideo }
        guard !(try await asset.loadTracks(withMediaType: .video)).isEmpty else { throw MediaError.unsupportedVideo }
        return duration
    }

    public static func convert(
        _ url: URL, id: UUID, recordingID: UUID, range: VideoRange,
        save: (Source, CGImage) throws -> Void, progress: (Double) -> Void = { _ in }
    ) async throws -> Draft {
        try Task.checkCancellation()
        guard range.start.isFinite, range.end.isFinite, range.start >= 0,
              range.end > range.start, range.end - range.start <= maximumDuration else {
            throw MediaError.invalidRange
        }
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw MediaError.unsupportedVideo
        }
        let duration = try await asset.load(.duration).seconds
        guard range.end <= duration + 0.05 else { throw MediaError.invalidRange }
        let transform = try await track.load(.preferredTransform)
        let nativeSize = try await track.load(.naturalSize)
        let frameRect = CGRect(origin: .zero, size: nativeSize).applying(transform).standardized.integral
        guard frameRect.width > 24, frameRect.width < frameRect.height,
              frameRect.width * frameRect.height <= 24_000_000 else { throw MediaError.incompatibleSize(1) }

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(
            track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        )
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw MediaError.unsupportedVideo }
        reader.add(output)
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: range.start, preferredTimescale: 60_000),
            duration: CMTime(seconds: range.end - range.start, preferredTimescale: 60_000)
        )
        guard reader.startReading() else { throw reader.error ?? MediaError.unsupportedVideo }
        defer { if reader.status == .reading { reader.cancelReading() } }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: colorSpace])
        let size = PixelSize(width: Int(frameRect.width), height: Int(frameRect.height))
        var stitch = Timeline(size: size)
        var lastSampleTime = -Double.infinity
        var lastProgress = -Double.infinity

        func persist(_ frames: [Timeline.Frame]) throws {
            for frame in frames {
                try Task.checkCancellation()
                try autoreleasepool {
                    guard let image = context.createCGImage(
                        frame.image, from: frame.image.extent, format: .RGBA8, colorSpace: colorSpace
                    ) else { throw MediaError.rendering }
                    try save(frame.source, image)
                }
            }
        }

        while try autoreleasepool(invoking: {
            try Task.checkCancellation()
            guard let sample = output.copyNextSampleBuffer() else { return false }
            let time = sample.presentationTimeStamp.seconds
            guard time.isFinite, time - lastSampleTime >= 1.0 / 12.0 - 0.001,
                  let pixels = sample.imageBuffer else { return true }
            lastSampleTime = time
            let image = CIImage(cvPixelBuffer: pixels).transformed(by: transform).transformed(
                by: CGAffineTransform(translationX: -frameRect.minX, y: -frameRect.minY)
            )
            let scaled = image.transformed(by: CGAffineTransform(scaleX: 120 / frameRect.width, y: 1))
            guard let narrow = context.createCGImage(scaled, from: scaled.extent, format: .RGBA8, colorSpace: colorSpace) else {
                throw MediaError.rendering
            }
            let scan = try Images.scan(narrow)
            let source = Source(size: size, time: time)
            try persist(stitch.append(Timeline.Frame(source: source, scan: scan, image: image), time: time))
            if time - lastProgress >= 0.2 {
                progress(min(0.99, max(0, (time - range.start) / (range.end - range.start))))
                lastProgress = time
            }
            return true
        }) {}
        try Task.checkCancellation()
        if reader.status == .failed { throw reader.error ?? MediaError.unsupportedVideo }
        try persist(stitch.finish())
        guard stitch.sources.count >= 2 else { throw MediaError.noScroll }
        var draft = Draft(
            id: id, kind: .recording, sources: stitch.sources, seams: stitch.seams,
            header: stitch.header ?? 0, footer: stitch.footer ?? 0
        )
        draft.recordingID = recordingID
        draft.videoRange = range
        progress(1)
        return draft
    }
}

private struct Timeline {
    struct Frame {
        var source: Source
        var scan: Scan
        var image: CIImage
    }

    struct Observation {
        var frame: Frame
        var offset: Int
    }

    let size: PixelSize
    var sources: [Source] = []
    var seams: [Seam] = []
    var header: Int?
    var footer: Int?
    private var frontier: Frame?
    private var previous: Observation?
    private var best: (frame: Frame, match: Match)?
    private var uncertainSince: Double?
    private var unresolved: Frame?

    init(size: PixelSize) { self.size = size }

    mutating func append(_ frame: Frame, time: Double) -> [Frame] {
        guard let frontier, let previous else {
            return [commit(frame, match: nil, status: .automatic)]
        }
        if nearlyIdentical(previous.frame.scan, frame.scan) {
            uncertainSince = nil
            unresolved = nil
            return []
        }

        let motion = Matcher.match(previous.frame.scan, frame.scan, bidirectional: true)
        guard motion.reliable else {
            if let start = uncertainSince, time - start >= 0.38 {
                var frames = commitBest()
                frames.append(commit(frame, match: nil, status: .gap))
                return frames
            }
            uncertainSince = uncertainSince ?? time
            unresolved = frame
            return []
        }
        uncertainSince = nil
        let offset = previous.offset + motion.shift
        self.previous = Observation(frame: frame, offset: offset)
        guard offset > (best?.match.shift ?? 0) else {
            unresolved = nil
            return []
        }
        let direct: Match
        if frontier.source.id == previous.frame.source.id {
            direct = motion
        } else {
            direct = Matcher.match(frontier.scan, frame.scan)
        }
        guard direct.reliable, abs(direct.shift - offset) <= max(3, size.height / 180) else {
            if offset > size.height / 2 {
                var frames = commitBest()
                frames.append(commit(frame, match: nil, status: .gap))
                return frames
            }
            unresolved = frame
            return []
        }
        unresolved = nil
        best = (frame, direct)
        if direct.shift >= size.height * 3 / 10 { return commitBest() }
        return []
    }

    mutating func finish() -> [Frame] {
        let pending = unresolved
        var selected = commitBest()
        if let pending { selected.append(commit(pending, match: nil, status: .gap)) }
        return selected
    }

    private mutating func commitBest() -> [Frame] {
        guard let best else { return [] }
        // A slow scroll can end between keyframes. Preserve its furthest verified viewport.
        return [commit(best.frame, match: best.match, status: .automatic)]
    }

    private mutating func commit(_ frame: Frame, match: Match?, status: SeamStatus) -> Frame {
        if let frontier {
            seams.append(Seam(
                before: frontier.source.id, after: frame.source.id, shift: match?.shift ?? size.height, status: status
            ))
        }
        if let match, match.shift >= size.height / 8 {
            header = min(header ?? match.header, match.header)
            footer = min(footer ?? match.footer, match.footer)
        }
        sources.append(frame.source)
        frontier = frame
        previous = Observation(frame: frame, offset: 0)
        uncertainSince = nil
        unresolved = nil
        best = nil
        return frame
    }

    private func nearlyIdentical(_ a: Scan, _ b: Scan) -> Bool {
        guard a.height == b.height else { return false }
        let step = max(1, a.height / 130)
        var changed = 0
        var count = 0
        for row in stride(from: a.height / 10, to: a.height * 9 / 10, by: step) {
            for column in 0..<Scan.lanes {
                let index = row * Scan.lanes + column
                if abs(Int(a.values[index]) - Int(b.values[index])) > 8 { changed += 1 }
                count += 1
            }
        }
        return changed * 100 < count * 2
    }
}
