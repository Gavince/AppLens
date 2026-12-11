import Foundation
import CoreGraphics

/// Squarified treemap. Returns one rect per input value, in input order.
/// Sizes are normalised to the target area before aspect-ratio decisions,
/// otherwise large byte counts make the ratio test meaningless (that bug
/// turned every tile into a full-height strip).
func squarify(values: [Double], in bounds: CGRect) -> [CGRect] {
    var result = [CGRect](repeating: .zero, count: values.count)
    guard !values.isEmpty, bounds.width > 1, bounds.height > 1 else { return result }

    var order = Array(values.indices).sorted { values[$0] > values[$1] }

    func worst(_ areas: ArraySlice<Double>, _ side: CGFloat) -> Double {
        guard let mx = areas.max(), let mn = areas.min(), mn > 0 else { return .infinity }
        var sum = 0.0
        for a in areas { sum += a }
        let s2 = sum * sum
        let side2 = Double(side * side)
        return max(side2 * mx / s2, s2 / (side2 * mn))
    }

    var rect = bounds
    var start = 0
    while start < order.count {
        let count = order.count - start
        if count == 1 {
            result[order[start]] = rect
            break
        }
        let remaining = order[start...]
        var sum = 0.0
        for i in remaining { sum += values[i] }
        let scale = Double(rect.width * rect.height) / max(sum, 0.0001)
        let areas = remaining.map { values[$0] * scale }
        let side = min(rect.width, rect.height)

        var k = 1
        var current = worst(areas[0..<1], side)
        while k < areas.count {
            let candidate = worst(areas[0...k], side)
            if candidate <= current {
                current = candidate
                k += 1
            } else {
                break
            }
        }

        let group = Array(remaining.prefix(k))
        let groupArea = CGFloat(group.reduce(0.0) { $0 + values[$1] } * scale)

        if rect.width >= rect.height {
            let w = groupArea / rect.height
            var y = rect.minY
            for (pos, idx) in group.enumerated() {
                let h = CGFloat(values[idx] * scale) / max(w, 0.0001)
                result[idx] = CGRect(x: rect.minX, y: y, width: w, height: h)
                _ = pos
                y += h
            }
            rect = CGRect(x: rect.minX + w, y: rect.minY,
                          width: max(rect.width - w, 0), height: rect.height)
        } else {
            let h = groupArea / rect.width
            var x = rect.minX
            for idx in group {
                let w = CGFloat(values[idx] * scale) / max(h, 0.0001)
                result[idx] = CGRect(x: x, y: rect.minY, width: w, height: h)
                x += w
            }
            rect = CGRect(x: rect.minX, y: rect.minY + h,
                          width: rect.width, height: max(rect.height - h, 0))
        }
        start += k
    }
    return result
}
