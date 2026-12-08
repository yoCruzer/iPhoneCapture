import AVFoundation
import CoreGraphics
import Foundation
@testable import CaptureMedia

struct KnownPage {
    static let width = 192
    static let height = 384
    static let header = 34
    static let footer = 28
    static let body = height - header - footer
    static let total = 2_180

    let seed: Int
    let dark: Bool

    func still(offset: Int, bars: Bool = true) throws -> CGImage {
        let width = Self.width
        let height = Self.height
        let canvas = try Images.canvas(width: width, height: height)
        let header = bars ? Self.header : 0
        let footer = bars ? Self.footer : 0
        for y in 0..<height {
            let world = offset + y - header
            if y < header || y >= height - footer {
                let gray: CGFloat = y.isMultiple(of: 12) ? 0.52 : 0.19
                canvas.setFillColor(red: gray, green: gray, blue: gray, alpha: 1)
                canvas.fill(CGRect(x: 0, y: height - y - 1, width: width, height: 1))
                continue
            }
            let base: CGFloat = dark ? 0.13 : 0.92
            canvas.setFillColor(red: base, green: base, blue: base, alpha: 1)
            canvas.fill(CGRect(x: 0, y: height - y - 1, width: width, height: 1))
            let ink = marker(world)
            let stamp = CGFloat(ink) / 255
            canvas.setFillColor(red: stamp, green: stamp, blue: stamp, alpha: 1)
            canvas.fill(CGRect(x: 0, y: height - y - 1, width: 8, height: 1))

            // Independent content patterns approximate bubbles, dense text and structured rows.
            for block in 0..<12 {
                let rhythm = 7 + (seed + block * 3) % 14
                let hash = noise((world / rhythm) &+ block &* 1651 &+ seed &* 49)
                let phase = (world + block * (seed % 3)) % rhythm
                let isLine = phase < max(2, rhythm / (seed % 3 + 2))
                let isBubble = seed % 3 == 0 && (world / 41).isMultiple(of: 2) == (block > 5)
                let ink: CGFloat = dark ? 0.74 : 0.16
                let shade: CGFloat = isLine && hash % 5 != 1 ? ink * (0.72 + CGFloat(hash % 31) / 100)
                    : (isBubble ? (dark ? 0.29 : 0.73) : base)
                canvas.setFillColor(red: shade, green: shade, blue: shade, alpha: 1)
                canvas.fill(CGRect(x: 20 + block * 13, y: height - y - 1, width: 11 + hash % 3, height: 1))
            }
        }
        guard let picture = canvas.makeImage() else { throw MediaError.rendering }
        return picture
    }

    func marker(_ position: Int) -> UInt8 { UInt8(24 + noise(position &+ seed &* 7919) % 209) }

    private func noise(_ index: Int) -> Int {
        var value = UInt32(truncatingIfNeeded: index)
        value = (value ^ (value >> 16)) &* 0x7feb352d
        value = (value ^ (value >> 15)) &* 0x846ca68b
        return Int(value ^ (value >> 16))
    }
}

func writeMovie(_ frames: [CGImage], to url: URL) async throws {
    let first = try requiredFrame(frames.first)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let video = AVAssetWriterInput(
        mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: first.width, AVVideoHeightKey: first.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000],
        ]
    )
    let input = AVAssetWriterInputPixelBufferAdaptor(
        assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: first.width, kCVPixelBufferHeightKey as String: first.height,
        ]
    )
    guard writer.canAdd(video) else { throw MediaError.unsupportedVideo }
    writer.add(video)
    guard writer.startWriting() else { throw writer.error ?? MediaError.unsupportedVideo }
    writer.startSession(atSourceTime: .zero)
    let timeout = ContinuousClock.now.advanced(by: .seconds(12))
    for (index, frame) in frames.enumerated() {
        while !video.isReadyForMoreMediaData {
            guard writer.status == .writing, ContinuousClock.now < timeout else {
                writer.cancelWriting()
                throw writer.error ?? MediaError.unsupportedVideo
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        try autoreleasepool {
            guard let pool = input.pixelBufferPool else { throw MediaError.unsupportedVideo }
            var buffer: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) == kCVReturnSuccess,
                  let buffer else { throw MediaError.rendering }
            CVPixelBufferLockBaseAddress(buffer, [])
            defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
            guard let context = CGContext(
                data: CVPixelBufferGetBaseAddress(buffer), width: first.width, height: first.height, bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) else { throw MediaError.rendering }
            context.draw(frame, in: CGRect(x: 0, y: 0, width: first.width, height: first.height))
            let time = CMTime(value: Int64(index), timescale: 12)
            guard input.append(buffer, withPresentationTime: time) else { throw writer.error ?? MediaError.unsupportedVideo }
        }
    }
    video.markAsFinished()
    await writer.finishWriting()
    guard writer.status == .completed else { throw writer.error ?? MediaError.unsupportedVideo }
}

private func requiredFrame<T>(_ value: T?) throws -> T {
    guard let value else { throw MediaError.unsupportedVideo }
    return value
}
