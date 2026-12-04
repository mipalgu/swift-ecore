//
// ExactNumberText.swift
// EMFBase
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import Foundation

extension EcoreTypeConverter {
    /// The integer that a text denotes exactly.
    ///
    /// The text is an optional sign followed by one or more ASCII decimal digits, as
    /// `java.math.BigInteger` writes and reads integers. Any other text, such as one with
    /// white space, a fraction, an exponent or a second sign, denotes no integer.
    ///
    /// - Parameter text: The text of the integer.
    /// - Returns: The integer, of any magnitude, or `nil` if the text is not an integer.
    package static func exactBigInteger(from text: String) -> EBigInteger? {
        guard let number = ExactNumberText(text), !number.hasFraction, !number.hasExponent,
            let magnitude = BigUInt(number.integerDigits, radix: 10)
        else { return nil }
        return number.isNegative ? -BigInt(magnitude) : BigInt(magnitude)
    }

    /// The decimal number that a text denotes, if a decimal number holds it exactly.
    ///
    /// The text is an optional sign, decimal digits with an optional decimal point and at
    /// least one digit, and an optional exponent of `e` or `E`, an optional sign and digits,
    /// as `java.math.BigDecimal` writes and reads numbers.
    ///
    /// A decimal number holds a value exactly if its significant digits form an integer of at
    /// most 128 bits and its power of ten lies within the range that a decimal number has.
    /// Such a value is read without loss. A decimal number keeps neither the scale of the
    /// text nor the sign of zero, so `1.50` reads as `1.5` and `-0.0` reads as `0`.
    ///
    /// - Parameter text: The text of the number.
    /// - Returns: The decimal number, or `nil` if the text is not a decimal number or a
    ///   decimal number cannot hold its value exactly.
    package static func exactBigDecimal(from text: String) -> EBigDecimal? {
        guard let number = ExactNumberText(text) else { return nil }
        guard let significand = number.significand else { return Decimal.zero }
        if let power = significand.power, ExactNumberText.directPowers.contains(power),
            significand.digits.utf8.count <= ExactNumberText.directDigits, let magnitude = UInt64(significand.digits)
        {
            return Decimal(sign: significand.isNegative ? .minus : .plus, exponent: power, significand: Decimal(magnitude))
        }
        guard significand.power != nil, let text = number.normalisedText,
            let decimal = Decimal(string: text), decimal.isFinite,
            ExactNumberText(decimal.description)?.significand == significand
        else { return nil }
        return decimal
    }

    /// The `Int` that an arbitrary precision number equals.
    ///
    /// - Parameter value: The value.
    /// - Returns: The `Int` that an ``EBigInteger``, or an ``EBigDecimal`` without a fraction,
    ///   equals if it lies within the range of `Int`, otherwise `nil`.
    package static func exactInt(_ value: any EcoreValue) -> Int? {
        switch value {
        case let big as BigInt: return Int(exactly: big)
        case let decimal as Decimal: return exactBigInteger(from: decimal.description).flatMap { Int(exactly: $0) }
        default: return nil
        }
    }
}

extension EcoreTypeConverter {
    /// The floating point number that a text denotes, if the number is faithful to the text.
    ///
    /// A `Double` is faithful to a decimal numeral if the shortest text that describes the
    /// `Double` denotes exactly the number that the numeral denotes, so that writing the
    /// `Double` gives back the same number. A numeral with at most
    /// ``NumeralShape/faithfulDigits`` significant digits whose value lies within the
    /// ``NumeralShape/faithfulExponents`` powers of ten is always faithful; a longer numeral is
    /// faithful only if the `Double` describes the same digits, and one that overflows or
    /// underflows a `Double` never is. Zero, including negative zero, is always faithful.
    /// A text that is not a decimal numeral, such as `inf`, `nan` or a hexadecimal floating
    /// point numeral, gives the `Double` that it denotes, as plain type inference reads it.
    ///
    /// - Parameter text: The text.
    /// - Returns: The `Double`, or `nil` if the text is not a floating point number or the
    ///   `Double` is not faithful to the numeral.
    package static func faithfulDouble(from text: String) -> Double? {
        guard let shape = NumeralShape(text) else { return Double(text) }
        guard let value = Double(text), value.isFinite else { return nil }
        if shape.significantDigits == 0 { return value }
        if shape.significantDigits <= NumeralShape.faithfulDigits, let exponent = shape.leadingExponent,
            NumeralShape.faithfulExponents.contains(exponent)
        {
            return value
        }
        guard let written = ExactNumberText(text)?.significand,
            written == ExactNumberText(value.description)?.significand
        else { return nil }
        return value
    }

    /// The value of an arbitrary precision decimal attribute that a text denotes.
    ///
    /// The value takes the representation that plain type inference gives the text whenever
    /// that representation is faithful, and the exact type only otherwise:
    ///
    /// 1. an integer numeral within the range of `Int` is that `Int`;
    /// 2. otherwise a number that a `Double` holds faithfully (see ``faithfulDouble(from:)``)
    ///    is that `Double`;
    /// 3. otherwise a number that an ``EBigDecimal`` holds exactly is that decimal number,
    ///    including an integer numeral beyond the range of `Int`, so that the value stays a
    ///    real number.
    ///
    /// - Parameter text: The text.
    /// - Returns: The `Int`, `Double` or ``EBigDecimal``, or `nil` if no number represents the
    ///   text faithfully.
    package static func decimalAttributeValue(from text: String) -> (any EcoreValue)? {
        if let int = Int(text) { return int }
        if let double = faithfulDouble(from: text) { return double }
        return exactBigDecimal(from: text)
    }

    /// The value of a many-valued arbitrary precision decimal attribute that texts denote.
    ///
    /// The values have one element type, chosen so that no value loses a digit: `[Int]` if
    /// every text is an `Int`, `[Double]` if every text is a faithful `Double` (see
    /// ``faithfulDouble(from:)``), integers included, and `[EBigDecimal]` if a decimal number
    /// holds every text exactly.
    ///
    /// - Parameter texts: The texts, in order.
    /// - Returns: The list, or `nil` if no element type represents every text faithfully.
    package static func decimalAttributeValues(from texts: [String]) -> (any EcoreValue)? {
        var values: [any EcoreValue] = []
        values.reserveCapacity(texts.count)
        for text in texts {
            guard let value = decimalAttributeValue(from: text) else { return nil }
            values.append(value)
        }
        if let ints = values as? [Int] { return ints }
        if let doubles = values as? [Double] { return doubles }
        let doubles = texts.compactMap(faithfulDouble(from:))
        if doubles.count == texts.count { return doubles }
        let decimals = texts.compactMap(exactBigDecimal(from:))
        return decimals.count == texts.count ? decimals : nil
    }
}

/// The shape of a decimal numeral: how many significant digits it has and the power of ten
/// of its first one.
///
/// The shape is found in one pass over the text, without copying it, so that the common
/// numerals of models need no further analysis.
package struct NumeralShape {
    /// The largest number of significant digits that a `Double` always holds faithfully.
    package static let faithfulDigits = 15

    /// The powers of ten of the first significant digit of a numeral that a normal `Double`
    /// always holds.
    static let faithfulExponents = -307...307

    /// The largest number of exponent digits whose value is computed.
    private static let maximumExponentDigits = 9

    /// The number of significant digits, from the first to the last that is not zero, or
    /// zero for a numeral that denotes zero.
    let significantDigits: Int

    /// The power of ten of the first significant digit, or `nil` if the exponent has more
    /// digits than any number needs or the numeral denotes zero.
    let leadingExponent: Int?

    /// Finds the shape of a numeral.
    ///
    /// - Parameter text: An optional sign, decimal digits with an optional decimal point and
    ///   at least one digit, and an optional exponent of `e` or `E`, an optional sign and digits.
    /// - Returns: `nil` if the text is not such a numeral.
    init?(_ text: String) {
        let shape = text.utf8.withContiguousStorageIfAvailable { Self.shape(of: $0) } ?? Self.shape(of: Array(text.utf8))
        guard let shape else { return nil }
        self = shape
    }

    /// Creates a shape.
    ///
    /// - Parameters:
    ///   - significantDigits: The number of significant digits.
    ///   - leadingExponent: The power of ten of the first significant digit.
    private init(significantDigits: Int, leadingExponent: Int?) {
        self.significantDigits = significantDigits
        self.leadingExponent = leadingExponent
    }

    /// Finds the shape of the bytes of a numeral.
    ///
    /// - Parameter bytes: The UTF-8 bytes of the text.
    /// - Returns: The shape, or `nil` if the bytes are not a numeral.
    private static func shape<Bytes: RandomAccessCollection>(of bytes: Bytes) -> NumeralShape?
    where Bytes.Element == UInt8, Bytes.Index == Int {
        let zero = UInt8(ascii: "0"), nine = UInt8(ascii: "9")
        let minus = UInt8(ascii: "-"), plus = UInt8(ascii: "+"), point = UInt8(ascii: ".")
        var index = bytes.startIndex
        if index < bytes.endIndex, bytes[index] == minus || bytes[index] == plus { index += 1 }
        var digits = 0
        var integerDigits = 0
        var first: Int?
        var last = 0
        var hasPoint = false
        while index < bytes.endIndex {
            let byte = bytes[index]
            if byte >= zero, byte <= nine {
                if byte != zero {
                    if first == nil { first = digits }
                    last = digits
                }
                digits += 1
                if !hasPoint { integerDigits += 1 }
            } else if byte == point, !hasPoint {
                hasPoint = true
            } else {
                break
            }
            index += 1
        }
        guard digits > 0 else { return nil }
        var exponent: Int? = 0
        if index < bytes.endIndex, bytes[index] | 0x20 == UInt8(ascii: "e") {
            index += 1
            var isNegative = false
            if index < bytes.endIndex, bytes[index] == minus || bytes[index] == plus {
                isNegative = bytes[index] == minus
                index += 1
            }
            let start = index
            var magnitude = 0
            var length = 0
            while index < bytes.endIndex, bytes[index] >= zero, bytes[index] <= nine {
                if length > 0 || bytes[index] != zero {
                    length += 1
                    if length <= maximumExponentDigits { magnitude = magnitude * 10 + Int(bytes[index] - zero) }
                }
                index += 1
            }
            guard index > start else { return nil }
            exponent = length > maximumExponentDigits ? nil : (isNegative ? -magnitude : magnitude)
        }
        guard index == bytes.endIndex else { return nil }
        guard let first else { return NumeralShape(significantDigits: 0, leadingExponent: nil) }
        return NumeralShape(
            significantDigits: last - first + 1, leadingExponent: exponent.map { $0 + integerDigits - 1 - first })
    }
}

/// The parts of the text of a decimal number.
///
/// The text is split into its sign, its integer and fraction digits, and its exponent, so
/// that its value can be compared with the value of another text independently of leading
/// and trailing zeros and of how the decimal point and the exponent place the digits.
private struct ExactNumberText {
    /// The bytes of the text of a number.
    private enum Byte {
        /// The sign of a negative number or exponent.
        static let minus = UInt8(ascii: "-")
        /// The sign of a positive number or exponent.
        static let plus = UInt8(ascii: "+")
        /// The decimal point.
        static let point = UInt8(ascii: ".")
        /// The exponent marker in lower case.
        static let lowerE = UInt8(ascii: "e")
        /// The exponent marker in upper case.
        static let upperE = UInt8(ascii: "E")
        /// The decimal digits.
        static let digits = UInt8(ascii: "0")...UInt8(ascii: "9")
        /// The digit zero.
        static let zero = UInt8(ascii: "0")
    }

    /// The largest number of significant digits that a decimal number is built from directly.
    ///
    /// Every integer with this many digits is a `UInt64`, which a decimal number holds exactly.
    static let directDigits = 19

    /// The powers of ten with which a decimal number is built from its digits directly.
    ///
    /// A decimal number holds every such power of a `UInt64` exactly.
    static let directPowers = -100...100

    /// The largest number of exponent digits that is read as a number.
    ///
    /// Larger exponents are beyond the range of every decimal number; only zero, whose
    /// exponent does not matter, is read with them.
    private static let maximumExponentDigits = 9

    /// Whether the number has a minus sign.
    let isNegative: Bool

    /// The digits before the decimal point.
    let integerDigits: String

    /// The digits after the decimal point.
    let fractionDigits: String

    /// Whether the text has a decimal point.
    let hasFraction: Bool

    /// Whether the text has an exponent.
    let hasExponent: Bool

    /// The value of the exponent, or `nil` if it has more digits than any number needs.
    let exponent: Int?

    /// Splits the text of a number into its parts.
    ///
    /// - Parameter text: The text.
    /// - Returns: `nil` if the text is not a decimal number.
    init?(_ text: String) {
        let bytes = Array(text.utf8)
        var index = 0
        var isNegative = false
        if index < bytes.count, bytes[index] == Byte.minus || bytes[index] == Byte.plus {
            isNegative = bytes[index] == Byte.minus
            index += 1
        }
        let integerStart = index
        while index < bytes.count, Byte.digits.contains(bytes[index]) { index += 1 }
        let integerDigits = String(decoding: bytes[integerStart..<index], as: UTF8.self)
        var fractionDigits = ""
        var hasFraction = false
        if index < bytes.count, bytes[index] == Byte.point {
            hasFraction = true
            index += 1
            let fractionStart = index
            while index < bytes.count, Byte.digits.contains(bytes[index]) { index += 1 }
            fractionDigits = String(decoding: bytes[fractionStart..<index], as: UTF8.self)
        }
        guard !integerDigits.isEmpty || !fractionDigits.isEmpty else { return nil }
        var exponent: Int? = 0
        var hasExponent = false
        if index < bytes.count, bytes[index] == Byte.lowerE || bytes[index] == Byte.upperE {
            hasExponent = true
            index += 1
            var isNegativeExponent = false
            if index < bytes.count, bytes[index] == Byte.minus || bytes[index] == Byte.plus {
                isNegativeExponent = bytes[index] == Byte.minus
                index += 1
            }
            let exponentStart = index
            while index < bytes.count, Byte.digits.contains(bytes[index]) { index += 1 }
            let digits = bytes[exponentStart..<index].drop { $0 == Byte.zero }
            guard index > exponentStart else { return nil }
            if digits.count > Self.maximumExponentDigits {
                exponent = nil
            } else {
                let magnitude = Int(String(decoding: digits, as: UTF8.self)) ?? 0
                exponent = isNegativeExponent ? -magnitude : magnitude
            }
        }
        guard index == bytes.count else { return nil }
        self.isNegative = isNegative
        self.integerDigits = integerDigits
        self.fractionDigits = fractionDigits
        self.hasFraction = hasFraction
        self.hasExponent = hasExponent
        self.exponent = exponent
    }

    /// The value of a non-zero number as its significant digits and power of ten.
    ///
    /// The digits have neither leading nor trailing zeros, and the value is the integer that
    /// they form, with the sign, times ten to the power. The value is `nil` for zero.
    var significand: Significand? {
        let digits = Array((integerDigits + fractionDigits).utf8)
        guard let first = digits.firstIndex(where: { $0 != Byte.zero }) else { return nil }
        let last = digits.lastIndex { $0 != Byte.zero } ?? first
        let trailingZeros = digits.count - 1 - last
        return Significand(
            isNegative: isNegative, digits: String(decoding: digits[first...last], as: UTF8.self),
            power: exponent.map { $0 - fractionDigits.utf8.count + trailingZeros })
    }

    /// The text of the number in the form that the decimal number parser reads.
    ///
    /// The text has no plus sign, at least one integer digit, and its exponent as a number.
    /// It is `nil` if the exponent has more digits than any number needs.
    var normalisedText: String? {
        exponent.map {
            (isNegative ? "-" : "") + (integerDigits.isEmpty ? "0" : integerDigits)
                + (fractionDigits.isEmpty ? "" : "." + fractionDigits) + "e\($0)"
        }
    }

    /// A non-zero value as its significant digits and power of ten.
    struct Significand: Equatable {
        /// Whether the value is negative.
        let isNegative: Bool
        /// The significant digits, without leading or trailing zeros.
        let digits: String
        /// The power of ten that the digits are multiplied by, or `nil` if it is beyond any range.
        let power: Int?
    }
}
