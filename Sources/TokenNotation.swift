import Foundation

enum TokenNotation: String, CaseIterable {
    case compact = "简写"
    case scientific = "科学计数"
    case full = "完整数字"

    func display(_ value: Int) -> String {
        guard value >= 1000, self != .full else { return value.formatted() }
        if self == .scientific {
            let parts = String(format: "%.3e", Double(value)).split(separator: "e")
            let powers = Array("⁰¹²³⁴⁵⁶⁷⁸⁹")
            let exponent = String(Int(parts[1])!).compactMap { $0.wholeNumberValue.map { powers[$0] } }
            return String(parts[0]) + " × 10" + String(exponent)
        }
        var number = Double(value)
        let units = ["", "K", "M", "B", "T", "P", "E"]
        var index = 0
        while (number * 100).rounded() >= 100_000 && index < units.count - 1 {
            number /= 1000
            index += 1
        }
        return String(format: "%.2f", number) + units[index]
    }
}
