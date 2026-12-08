import CoreGraphics
import Foundation
import StitchCore

public enum Rendering {
    public static func render(
        layout: LongImageLayout, rows: Range<Int>, covers: [Cover], width outputWidth: Int? = nil,
        read: (Source, Int?) throws -> CGImage
    ) throws -> CGImage {
        let width = outputWidth ?? layout.width
        let scale = CGFloat(width) / CGFloat(layout.width)
        let height = max(1, Int(ceil(CGFloat(rows.count) * scale)))
        let canvas = try Images.canvas(width: width, height: height)
        canvas.interpolationQuality = outputWidth == nil ? .none : .medium
        for entry in layout.entries {
            let visible = entry.outputRows.clamped(to: rows)
            guard !visible.isEmpty else { continue }
            try Task.checkCancellation()
            try autoreleasepool {
                let previewMaximum = outputWidth.map { max($0, Int(ceil(CGFloat(entry.source.size.height) * scale))) }
                let source = try read(entry.source, previewMaximum)
                let start = entry.rows.lowerBound + visible.lowerBound - entry.y
                let targetTop = CGFloat(visible.lowerBound - rows.lowerBound) * scale
                let targetBottom = CGFloat(visible.upperBound - rows.lowerBound) * scale
                let target = CGRect(x: 0, y: CGFloat(height) - targetBottom, width: CGFloat(width), height: targetBottom - targetTop)
                if outputWidth == nil {
                    guard let cropped = source.cropping(
                        to: CGRect(x: 0, y: start, width: source.width, height: visible.count)
                    ), cropped.height == visible.count, cropped.width == width else { throw MediaError.rendering }
                    canvas.draw(cropped, in: target)
                } else {
                    canvas.saveGState()
                    canvas.clip(to: target)
                    let fullTop = targetTop - CGFloat(start) * scale
                    let fullHeight = CGFloat(entry.source.size.height) * scale
                    canvas.draw(source, in: CGRect(x: 0, y: CGFloat(height) - fullTop - fullHeight, width: CGFloat(width), height: fullHeight))
                    canvas.restoreGState()
                }
                for cover in covers where cover.source == entry.source.id {
                    let startY = max(start, cover.y)
                    let endY = min(start + visible.count, cover.y + cover.height)
                    guard startY < endY else { continue }
                    let top = targetTop + CGFloat(startY - start) * scale
                    let bottom = targetTop + CGFloat(endY - start) * scale
                    canvas.setFillColor(gray: 0, alpha: 1)
                    canvas.fill(CGRect(
                        x: floor(CGFloat(cover.x) * scale), y: CGFloat(height) - ceil(bottom),
                        width: ceil(CGFloat(cover.x + cover.width) * scale) - floor(CGFloat(cover.x) * scale),
                        height: ceil(bottom) - floor(top)
                    ).intersection(target))
                }
            }
        }
        guard let result = canvas.makeImage() else { throw MediaError.rendering }
        return result
    }

    public static func export(draft: Draft, segment: Int, vault: Vault, directory: URL) throws -> [URL] {
        guard draft.canExport(segment: segment), let layout = draft.layout(segment: segment) else {
            throw MediaError.incomplete
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            var output: [URL] = []
            let ranges = layout.exportRanges
            for (index, rows) in ranges.enumerated() {
                try Task.checkCancellation()
                let fileName = ranges.count == 1 ? "Long Screenshot.png" : String(format: "Long Screenshot %03d.png", index + 1)
                let file = directory.appending(path: fileName)
                try autoreleasepool {
                    let result = try render(layout: layout, rows: rows, covers: draft.covers) { source, maximumSize in
                        try Images.read(vault.source(draft.id, source.id), maximumSize: maximumSize)
                    }
                    try Images.writePNG(result, to: file)
                }
                output.append(file)
            }
            try Task.checkCancellation()
            return output
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }
}
