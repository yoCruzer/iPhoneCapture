import CoreGraphics
import Foundation
import ImageIO
import StitchCore
import UniformTypeIdentifiers

public enum Images {
    public static func read(_ url: URL, maximumSize: Int? = nil) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 24_000, height <= 24_000 else {
            throw MediaError.rendering
        }
        guard maximumSize != nil || width * height <= 24_000_000,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maximumSize ?? max(width, height),
                kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary) else {
            throw MediaError.rendering
        }
        return image
    }

    public static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw MediaError.storage
        }
        CGImageDestinationAddImage(file, image, nil)
        guard CGImageDestinationFinalize(file) else { throw MediaError.storage }
    }

    public static func canvas(width: Int, height: Int) throws -> CGContext {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else { throw MediaError.rendering }
        canvas.setFillColor(gray: 1, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return canvas
    }

    public static func scan(_ image: CGImage) throws -> Scan {
        let margin = max(1, image.width / 10)
        guard let center = image.cropping(to: CGRect(x: margin, y: 0, width: image.width - 2 * margin, height: image.height)),
              let context = CGContext(
                data: nil, width: Scan.lanes, height: center.height, bitsPerComponent: 8, bytesPerRow: Scan.lanes,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
              ), let data = context.data else { throw MediaError.rendering }
        context.interpolationQuality = .medium
        context.setFillColor(gray: 1, alpha: 1)
        let rect = CGRect(x: 0, y: 0, width: Scan.lanes, height: center.height)
        context.fill(rect)
        context.draw(center, in: rect)
        let values = Array(UnsafeRawBufferPointer(start: data, count: center.height * Scan.lanes))
        return Scan(height: center.height, values: values)
    }

    public static func makeDraft(
        id: UUID, kind: Draft.Kind, sources: [Source], originals: Draft? = nil,
        read: (Source) throws -> CGImage
    ) throws -> Draft {
        guard sources.count >= 2 else { throw MediaError.tooFewImages }
        var previous: Scan?
        var seams: [Seam] = []
        var header: Int?
        var footer: Int?
        for (index, source) in sources.enumerated() {
            try Task.checkCancellation()
            if source.size.width != sources[0].size.width || source.size.width >= source.size.height {
                throw MediaError.incompatibleSize(index + 1)
            }
            let scan = try autoreleasepool { try self.scan(read(source)) }
            defer { previous = scan }
            if let previous {
                let before = sources[index - 1].id
                let old = originals?.seams.first { $0.before == before && $0.after == source.id }
                if let old, old.status == .gap {
                    seams.append(old)
                    continue
                }
                let match = Matcher.match(previous, scan)
                let canAlign = match.reliable && source.size.height + match.shift > previous.height
                if canAlign && match.shift >= previous.height / 8 {
                    header = min(header ?? match.header, match.header)
                    footer = min(footer ?? match.footer, match.footer)
                }
                if let old, old.status == .confirmed {
                    seams.append(old)
                } else {
                    seams.append(Seam(
                        before: before, after: source.id, shift: match.shift, status: canAlign ? .automatic : .review
                    ))
                }
            }
        }
        try Task.checkCancellation()
        var result = originals ?? Draft(id: id, kind: kind, sources: [], seams: [])
        result.id = id
        result.kind = kind
        result.sources = sources
        result.seams = seams
        result.header = header ?? 0
        result.footer = footer ?? 0
        let sourceIDs = Set(sources.map(\.id))
        result.covers.removeAll { !sourceIDs.contains($0.source) }
        return result
    }
}
