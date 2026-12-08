import CoreGraphics
import CoreText
import Foundation
import StitchCore

public enum Example {
    public static func screenshots(chinese: Bool) throws -> [CGImage] {
        let width = 480
        let screenHeight = 700
        let barHeight = 54
        let bodyHeight = screenHeight - barHeight * 2
        let paper = try Images.canvas(width: width, height: 1_740)
        fill(paper, x: 0, y: 0, w: width, h: paper.height, color: rgb(0.94, 0.96, 0.94))
        let names = chinese ? ["周舟", "小雨"] : ["Jordan", "Avery"]
        let lines = chinese ? [
            "周六一起去海边吗？", "好啊，坐早上九点的车。", "我带相机和野餐垫。", "到了先去码头看看。",
            "附近有家店卖刚出炉的面包。", "我想试试那家柠檬汽水。", "下午去灯塔，记得带件外套。",
            "天气预报说海边风很大。", "我把地图发到群里了。", "快到的时候给我打电话。",
            "我们在车站门口碰面。", "好，周六见！",
        ] : [
            "Walk by the sea on Saturday?", "Yes! Let’s take the nine o’clock train.", "I’ll bring the camera and a blanket.",
            "Let’s stop at the pier first.", "There’s a bakery around the corner.", "I want to try their lemon soda.",
            "We can visit the lighthouse after lunch.", "Pack a sweater. It gets windy there.", "I sent the map to the group.",
            "Call me when you’re close.", "Meet outside the station?", "Perfect. See you Saturday!",
        ]
        let ink = rgb(0.11, 0.20, 0.17)
        let white = rgb(1, 1, 1)
        let muted = rgb(0.31, 0.39, 0.35)
        var y = 18
        for (index, line) in lines.enumerated() {
            let own = index.isMultiple(of: 2)
            let bubbleWidth = 240 + (index * 23 % 112)
            let x = own ? width - bubbleWidth - 64 : 64
            rounded(paper, x: own ? width - 48 : 15, y: y + 17, w: 32, h: 32, radius: 16,
                    color: own ? rgb(0.30, 0.54, 0.43) : rgb(0.75, 0.43, 0.32))
            text(paper, String(names[index % 2].prefix(1)), x: own ? width - 40 : 23, y: y + 39, size: 15, color: white)
            text(paper, names[index % 2], x: x + 12, y: y + 14, size: 14, color: muted)
            rounded(paper, x: x, y: y + 23, w: bubbleWidth, h: 43, radius: 12,
                    color: own ? rgb(0.68, 0.85, 0.73) : white)
            text(paper, line, x: x + 13, y: y + 51, size: 15, color: ink)
            text(paper, String(format: "09:%02d", 12 + index * 3), x: x + 14, y: y + 89, size: 13, color: muted)
            y += 110 + (index * 14 % 47)
        }
        guard let conversation = paper.makeImage() else { throw MediaError.rendering }
        let offsets = [0, 365, 749, 1_081]
        return try offsets.map { offset in
            let screen = try Images.canvas(width: width, height: screenHeight)
            guard let crop = conversation.cropping(to: CGRect(x: 0, y: offset, width: width, height: bodyHeight)) else {
                throw MediaError.rendering
            }
            screen.draw(crop, in: CGRect(x: 0, y: barHeight, width: width, height: bodyHeight))
            fill(screen, x: 0, y: 0, w: width, h: barHeight, color: rgb(0.10, 0.25, 0.19))
            fill(screen, x: 0, y: screenHeight - barHeight, w: width, h: barHeight, color: rgb(0.10, 0.25, 0.19))
            text(screen, chinese ? "周末小组" : "Weekend group", x: 22, y: 34, size: 21, color: white)
            rounded(screen, x: 21, y: screenHeight - 39, w: 343, h: 29, radius: 12, color: rgb(0.27, 0.42, 0.35))
            text(screen, chinese ? "发消息" : "Message", x: 34, y: screenHeight - 19, size: 14, color: white)
            text(screen, "+", x: 396, y: screenHeight - 16, size: 24, color: white)
            guard let image = screen.makeImage() else { throw MediaError.rendering }
            return image
        }
    }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
        CGColor(red: r, green: g, blue: b, alpha: 1)
    }

    private static func fill(_ context: CGContext, x: Int, y: Int, w: Int, h: Int, color: CGColor) {
        context.setFillColor(color)
        context.fill(CGRect(x: x, y: context.height - y - h, width: w, height: h))
    }

    private static func rounded(
        _ context: CGContext, x: Int, y: Int, w: Int, h: Int, radius: CGFloat, color: CGColor
    ) {
        context.setFillColor(color)
        let rect = CGRect(x: x, y: context.height - y - h, width: w, height: h)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
    }

    private static func text(_ context: CGContext, _ value: String, x: Int, y: Int, size: CGFloat, color: CGColor) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: value,
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateUIFontForLanguage(.system, size, nil)!,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            ]
        ))
        context.textPosition = CGPoint(x: x, y: context.height - y)
        CTLineDraw(line, context)
    }
}
