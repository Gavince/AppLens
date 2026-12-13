import Foundation

@main struct TokenNotationTests {
    static func main() {
        let values = [23_456_789, 45_678_901, 10_001_234]
        precondition(values.map(TokenNotation.compact.display) == ["23.46M", "45.68M", "10.00M"])
        precondition(TokenNotation.scientific.display(values[0]) == "2.346 × 10⁷")
        precondition(TokenNotation.full.display(values[0]) == values[0].formatted())
        precondition(TokenNotation.compact.display(999_999) == "1.00M")
        precondition(TokenNotation.compact.display(1_000_000_000) == "1.00B")
        precondition(TokenNotation.scientific.display(0) == "0")
        print("Token formatting passed")
    }
}
