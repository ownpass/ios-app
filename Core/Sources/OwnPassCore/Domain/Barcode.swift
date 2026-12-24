/// EAN-13, which iOS has no generator for. Returns the 95 modules of the bars (true is black), or nil when the number
/// is not 12 or 13 digits or its check digit is wrong.
public func ean13(_ number: String) -> [Bool]? {
    var digits = number.compactMap(\.wholeNumberValue)
    guard digits.count == number.count, digits.count == 12 || digits.count == 13 else { return nil }
    // A UPC-A number is an EAN-13 number that starts with a zero.
    if digits.count == 12 { digits.insert(0, at: 0) }
    let sum = digits.prefix(12).enumerated().reduce(0) { $0 + $1.element * ($1.offset % 2 == 0 ? 1 : 3) }
    guard digits[12] == (10 - sum % 10) % 10 else { return nil }

    let left = ["0001101", "0011001", "0010011", "0111101", "0100011", "0110001", "0101111", "0111011", "0110111", "0001011"]
    let parity = ["LLLLLL", "LLGLGG", "LLGGLG", "LLGGGL", "LGLLGG", "LGGLLG", "LGGGLL", "LGLGLG", "LGLGGL", "LGGLGL"]
    let inverted = { (code: String) in String(code.map { $0 == "0" ? "1" : "0" }) }
    var modules = "101"
    for (digit, side) in zip(digits[1...6], parity[digits[0]]) {
        modules += side == "L" ? left[digit] : String(inverted(left[digit]).reversed())
    }
    modules += "01010"
    for digit in digits[7...12] { modules += inverted(left[digit]) }
    modules += "101"

    return modules.map { $0 == "1" }
}
