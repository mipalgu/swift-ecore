//
// NumberEqualityAgreementTests.swift
// EMFBaseTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import EMFBase
import Foundation
import Testing

/// The types of number that an Ecore value can be, with values that test them.
enum SampleNumberType: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case int, byte, short, long, bigInteger, float, double, bigDecimal

    var testDescription: String { rawValue }

    /// Two to the power of 100.
    static let twoToTheHundred = BigInt(1) << 100

    /// Two to the power of 53 and its successor, which a `Double` cannot tell apart, as far
    /// as `Int` holds them on the platform.
    static let doubleNeighbourInts: [EInt] = [Int64(9_007_199_254_740_992), 9_007_199_254_740_993]
        .compactMap { EInt(exactly: $0) }

    /// Values of the type, none of which is a number value (NaN).
    ///
    /// The values include ones that equal values of other types, and ones that a floating
    /// point number of another type cannot tell apart from a neighbour.
    var samples: [any EcoreValue] {
        switch self {
        case .int:
            return [0, -3, 5, 127, -128, 16_777_217] + Self.doubleNeighbourInts + [Int.max - 1, Int.max, Int.min]
        case .byte:
            return [0, -3, 5, 127, -128] as [EByte]
        case .short:
            return [0, -3, 5, 127, -128, 32_767] as [EShort]
        case .long:
            return [0, -3, 5, 16_777_217, 9_007_199_254_740_993, ELong.max, ELong.min] as [ELong]
        case .bigInteger:
            return [
                0, -3, 5, 9_007_199_254_740_993, BigInt(Int.max), BigInt(Int.max) + 1, -(BigInt(Int.max) + 1),
                BigInt(1) << 64, Self.twoToTheHundred, -Self.twoToTheHundred,
            ] as [EBigInteger]
        case .float:
            return [0, -0.0, -3, 5, 2.5, 0.1, 16_777_216, 0x1p63, .infinity, -.infinity] as [EFloat]
        case .double:
            return [
                0, -0.0, -3, 5, 2.5, 0.1, Double(Float(0.1)), 9_007_199_254_740_992, 0x1p63, 0x1p64, 0x1p100, 1e-300,
                .infinity, -.infinity,
            ] as [EDouble]
        case .bigDecimal:
            return [
                "0", "-3", "5", "2.5", "0.1", "0.5", "0.100000001490116119384765625", "9007199254740993",
                "9223372036854775808", "18446744073709551616", "1267650600228229401496703205376",
            ].map { Decimal(string: $0)! }
        }
    }
}

/// An exact rational number, or an infinity, that a test compares numbers by.
struct ExactRational: Comparable {
    /// The numerator; for an infinity, its sign.
    let numerator: BigInt
    /// The positive denominator, or zero for an infinity.
    let denominator: BigInt

    /// The exact value of a number of any type.
    ///
    /// - Parameter value: A number that is not a number value (NaN).
    init(_ value: any EcoreValue) {
        switch value {
        case let int as EInt: self.init(BigInt(int))
        case let byte as EByte: self.init(BigInt(byte))
        case let short as EShort: self.init(BigInt(short))
        case let long as ELong: self.init(BigInt(long))
        case let big as EBigInteger: self.init(big)
        case let float as EFloat: self.init(Double(float))
        case let double as EDouble: self.init(double)
        case let decimal as EBigDecimal: self.init(decimal)
        default: fatalError("\(value) is not a number")
        }
    }

    /// The value of an integer.
    init(_ integer: BigInt) {
        numerator = integer
        denominator = 1
    }

    /// The exact value of a floating point number.
    init(_ double: Double) {
        guard double.isFinite else {
            numerator = double < 0 ? -1 : 1
            denominator = 0
            return
        }
        var scaled = double
        var denominator = BigInt(1)
        while scaled.rounded(.towardZero) != scaled {
            scaled *= 2
            denominator *= 2
        }
        numerator = BigInt(exactly: scaled)!
        self.denominator = denominator
    }

    /// The exact value of a decimal number, read from its text.
    init(_ decimal: Decimal) {
        var text = decimal.description
        let isNegative = text.hasPrefix("-")
        if isNegative { text.removeFirst() }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        let fraction = parts.count > 1 ? String(parts[1]) : ""
        let magnitude = BigInt(String(parts[0]) + fraction, radix: 10)!
        numerator = isNegative ? -magnitude : magnitude
        denominator = BigInt(10).power(fraction.count)
    }

    static func < (lhs: ExactRational, rhs: ExactRational) -> Bool {
        switch (lhs.denominator.isZero, rhs.denominator.isZero) {
        case (true, true): return lhs.numerator < rhs.numerator
        case (true, false): return lhs.numerator < 0
        case (false, true): return rhs.numerator > 0
        case (false, false): return lhs.numerator * rhs.denominator < rhs.numerator * lhs.denominator
        }
    }

    static func == (lhs: ExactRational, rhs: ExactRational) -> Bool {
        !(lhs < rhs) && !(rhs < lhs)
    }

    /// The order of two numbers by their exact values.
    static func order(_ lhs: any EcoreValue, _ rhs: any EcoreValue) -> ComparisonResult {
        let l = ExactRational(lhs), r = ExactRational(rhs)
        return l < r ? .orderedAscending : r < l ? .orderedDescending : .orderedSame
    }
}

/// Verifies that equality, hashing and the order of numbers agree for every pair of number types.
@Suite("Number equality agreement")
struct NumberEqualityAgreementTests {
    /// The hash value of a value.
    static func hashValue(of value: any EcoreValue) -> Int {
        var hasher = Hasher()
        hash(value, into: &hasher)
        return hasher.finalize()
    }

    @Test("Numbers of any two types order by their exact values", arguments: SampleNumberType.allCases, SampleNumberType.allCases)
    func compareIsExact(left: SampleNumberType, right: SampleNumberType) {
        for l in left.samples {
            for r in right.samples {
                #expect(EcoreNumber.compare(l, r) == ExactRational.order(l, r), "\(l) \(r)")
            }
        }
    }

    @Test("Numbers of any two types are equal exactly when they compare as the same", arguments: SampleNumberType.allCases, SampleNumberType.allCases)
    func equalityAgreesWithCompare(left: SampleNumberType, right: SampleNumberType) {
        for l in left.samples {
            for r in right.samples {
                let same = EcoreNumber.compare(l, r) == .orderedSame
                #expect(areEqual(l, r) == same, "\(l) \(r)")
                #expect(areEqual(r, l) == same, "\(r) \(l)")
            }
        }
    }

    @Test("Equal numbers of any two types hash alike", arguments: SampleNumberType.allCases, SampleNumberType.allCases)
    func equalNumbersHashAlike(left: SampleNumberType, right: SampleNumberType) {
        for l in left.samples {
            for r in right.samples where areEqual(l, r) {
                #expect(Self.hashValue(of: l) == Self.hashValue(of: r), "\(l) \(r)")
            }
        }
    }

    @Test("Equal numbers of different types include those that a floating point number holds exactly")
    func crossTypeEquality() {
        #expect(areEqual(5 as EInt, 5.0 as EDouble))
        #expect(areEqual(5 as EByte, 5 as EInt))
        #expect(areEqual(5 as EShort, 5 as ELong))
        #expect(areEqual(2.5 as EFloat, 2.5 as EDouble))
        #expect(areEqual(0 as EInt, -0.0 as EDouble))
        #expect(areEqual(BigInt(1) << 64, 0x1p64 as EDouble))
        #expect(areEqual(Decimal(string: "0.5")!, 0.5 as EFloat))
        #expect(!areEqual(0.1 as EFloat, 0.1 as EDouble))
        #expect(!areEqual(Decimal(string: "0.1")!, 0.1 as EDouble))
        #expect(!areEqual(9_007_199_254_740_993 as ELong, 9_007_199_254_740_992 as EDouble))
        for int in SampleNumberType.doubleNeighbourInts.dropFirst() {
            #expect(!areEqual(int, 9_007_199_254_740_992 as EDouble))
        }
        #expect(!areEqual(Int.max, 0x1p63 as EDouble))
        #expect(!areEqual(5 as EInt, "5" as EString))
        #expect(!areEqual(1 as EInt, true as EBoolean))
    }

    @Test("Values that are not number values keep the equality of their own types")
    func notANumber() {
        #expect(!areEqual(Double.nan, Double.nan))
        #expect(!areEqual(Float.nan, Float.nan))
        #expect(!areEqual(Float.nan, Double.nan))
        #expect(areEqual(Decimal.nan, Decimal.nan))
        #expect(!areEqual(Decimal.nan, Double.nan))
        #expect(!areEqual(Decimal.nan, 0 as EInt))
        #expect(EcoreNumber.compare(Decimal.nan, Decimal.nan) == nil)
        #expect(EcoreNumber.compare(Double.nan, 1 as EInt) == nil)
    }
}
