import Foundation

/// Horizontal samples at native vertical resolution, excluding the sides of the viewport.
public struct Scan: Sendable {
    public static let lanes = 12
    public let height: Int
    public let values: [UInt8]

    public init(height: Int, values: [UInt8]) {
        precondition(height > 0 && values.count == height * Self.lanes)
        self.height = height
        self.values = values
    }
}

public struct Match: Equatable, Sendable {
    public var shift: Int
    public var reliable: Bool
    public var header: Int
    public var footer: Int
}

public enum Matcher {
    public static func match(_ upper: Scan, _ lower: Scan, bidirectional: Bool = false) -> Match {
        let height = min(upper.height, lower.height)
        let top = height / 10
        let bottom = height / 10
        let requiredRows = max(24, height / 10)
        let maxForward = upper.height - top - bottom - requiredRows
        let maxBack = lower.height - top - bottom - requiredRows
        let minimum = bidirectional ? -maxBack : 0
        guard minimum <= maxForward, maxForward >= 0 else {
            return Match(shift: upper.height, reliable: false, header: 0, footer: 0)
        }
        let stride = max(1, height / 750)
        var candidates: [(shift: Int, cost: Double)] = []
        for shift in Swift.stride(from: minimum, through: maxForward, by: stride) {
            if Task.isCancelled { break }
            if let cost = roughCost(upper, lower, shift, top, bottom, requiredRows) {
                candidates.append((shift, cost))
            }
        }
        if stride > 1, let center = candidates.min(by: { $0.cost < $1.cost })?.shift {
            for shift in max(minimum, center - stride + 1)...min(maxForward, center + stride - 1) {
                if let cost = roughCost(upper, lower, shift, top, bottom, requiredRows) {
                    candidates.append((shift, cost))
                }
            }
        }
        guard let leading = candidates.min(by: { $0.cost < $1.cost }) else {
            return Match(shift: upper.height, reliable: false, header: 0, footer: 0)
        }

        let separation = max(2, height / 110)
        // A second peak can represent an equally plausible match in repeated content.
        let alternative = candidates.lazy.filter { abs($0.shift - leading.shift) > separation }
            .min(by: { $0.cost < $1.cost })
        let separated = alternative.map { $0.cost > leading.cost * 1.23 + 0.9 } ?? true
        let agrees = verify(upper, lower, leading.shift, top, bottom, requiredRows)
        let reliable = leading.cost < 12 && separated && agrees && (bidirectional || leading.shift > 0)
        let shift = leading.cost < 28 ? leading.shift : upper.height
        let bars = reliable && shift != 0 ? fixedBars(upper, lower, shift: shift) : (0, 0)
        return Match(shift: shift, reliable: reliable, header: bars.0, footer: bars.1)
    }

    private static func bounds(
        _ a: Scan, _ b: Scan, _ shift: Int, _ top: Int, _ bottom: Int
    ) -> Range<Int> {
        let start = max(top, top - shift)
        let end = min(b.height - bottom, a.height - bottom - shift)
        return start..<max(start, end)
    }

    private static func roughCost(
        _ a: Scan, _ b: Scan, _ shift: Int, _ top: Int, _ bottom: Int, _ minimum: Int
    ) -> Double? {
        let overlap = bounds(a, b, shift, top, bottom)
        guard overlap.count >= minimum else { return nil }
        let lines = 25
        var sum = 0
        // Sample each candidate throughout its overlap, avoiding short windows that hide mismatches.
        for index in 0..<lines {
            let y = overlap.lowerBound + ((2 * index + 1) * overlap.count) / (2 * lines)
            let first = (y + shift) * Scan.lanes
            let second = y * Scan.lanes
            for lane in 0..<Scan.lanes {
                sum += min(48, abs(Int(a.values[first + lane]) - Int(b.values[second + lane])))
            }
        }
        return Double(sum) / Double(lines * Scan.lanes)
    }

    private static func verify(
        _ a: Scan, _ b: Scan, _ shift: Int, _ top: Int, _ bottom: Int, _ minimum: Int
    ) -> Bool {
        let overlap = bounds(a, b, shift, top, bottom)
        guard overlap.count >= minimum else { return false }
        let sections = 4
        var distinctiveSections = 0
        var matchingSections = 0
        for index in 0..<sections {
            let start = overlap.lowerBound + index * overlap.count / sections
            let end = overlap.lowerBound + (index + 1) * overlap.count / sections
            let step = max(1, (end - start) / 48)
            var count = 0
            var mismatched = 0
            var detail = 0
            for y in stride(from: start, to: end, by: step) {
                let row = y * Scan.lanes
                let shifted = (y + shift) * Scan.lanes
                let preceding = max(overlap.lowerBound, y - 3) * Scan.lanes
                for lane in 0..<Scan.lanes {
                    let value = Int(b.values[row + lane])
                    if abs(value - Int(a.values[shifted + lane])) > 22 { mismatched += 1 }
                    if abs(value - Int(b.values[preceding + lane])) > 8 { detail += 1 }
                    count += 1
                }
            }
            if mismatched * 100 <= count * 21 { matchingSections += 1 }
            if detail * 100 >= count * 6 { distinctiveSections += 1 }
        }
        return matchingSections >= 3 && distinctiveSections >= 2
    }

    private static func fixedBars(_ a: Scan, _ b: Scan, shift: Int) -> (Int, Int) {
        guard a.height == b.height else { return (0, 0) }
        // Uniform rows at a boundary are not enough evidence to remove content.
        let limit = a.height / 8
        let header = fixedLength(a, b, rows: Array(0..<limit), shift: shift)
        let footer = fixedLength(a, b, rows: (0..<limit).map { a.height - 1 - $0 }, shift: shift)
        return (header, footer)
    }

    private static func fixedLength(_ a: Scan, _ b: Scan, rows: [Int], shift: Int) -> Int {
        var lastFixed = 0
        var discriminatingRows = 0
        var misses = 0
        for (index, y) in rows.enumerated() {
            let stationaryCost = rowCost(a, y, b, y)
            if stationaryCost > 9 {
                misses += 1
                if misses == 3 { break }
                continue
            }
            if misses > 0 { break }
            let moving = y + shift
            if (0..<a.height).contains(moving), rowCost(a, moving, b, y) > 12 {
                discriminatingRows += 1
            } else if !(0..<a.height).contains(moving),
                      (0..<b.height).contains(y - shift),
                      rowCost(a, y, b, y - shift) > 12 {
                discriminatingRows += 1
            }
            lastFixed = index + 1
        }
        return discriminatingRows >= max(4, lastFixed / 4) ? lastFixed : 0
    }

    private static func rowCost(_ a: Scan, _ rowA: Int, _ b: Scan, _ rowB: Int) -> Int {
        let first = rowA * Scan.lanes
        let second = rowB * Scan.lanes
        var total = 0
        for lane in 0..<Scan.lanes {
            total += abs(Int(a.values[first + lane]) - Int(b.values[second + lane]))
        }
        return total / Scan.lanes
    }
}
