//
// NumberSpecialValueTests.swift
// EMFBaseTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import EMFBase
import Foundation
import Testing

/// A floating point value at the edge of what numbers of other types can hold.
enum EdgeDouble: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case infinity, negativeInfinity, notANumber, greatestFinite, leastNonzero, huge, tiny, negativeZero

    var testDescription: String { rawValue }

    /// The value.
    var value: Double {
        switch self {
        case .infinity: return .infinity
        case .negativeInfinity: return -.infinity
        case .notANumber: return .nan
        case .greatestFinite: return .greatestFiniteMagnitude
        case .leastNonzero: return .leastNonzeroMagnitude
        case .huge: return 1e200
        case .tiny: return 1e-200
        case .negativeZero: return -0.0
        }
    }

    /// The value as a `Double` and as the nearest `Float`.
    var values: [any EcoreValue] { [value, Float(value)] }
}

/// A kind of number that a special floating point value is compared with.
enum EdgeOperandKind: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case int, smallBigInteger, largeBigInteger, decimal, float, double, zero

    var testDescription: String { rawValue }

    /// A number of the kind.
    var value: any EcoreValue {
        switch self {
        case .int: return 7 as EInt
        case .smallBigInteger: return BigInt(7)
        case .largeBigInteger: return BigInt(1) << 100
        case .decimal: return Decimal(string: "1.5")!
        case .float: return 2.5 as EFloat
        case .double: return 2.5 as EDouble
        case .zero: return 0 as EInt
        }
    }
}

/// Verifies that the views, the order, equality, hashing, normalisation and rounding of
/// numbers accept infinities, values that are not number values, and floating point numbers
/// beyond the range of other number types without trapping.
@Suite("Ecore number special values")
struct NumberSpecialValueTests {
    /// The hash value of an Ecore value.
    static func hashValue(of value: any EcoreValue) -> Int {
        var hasher = Hasher()
        EMFBase.hash(value, into: &hasher)
        return hasher.finalize()
    }

    @Test("The views of a special floating point value do not trap", arguments: EdgeDouble.allCases)
    func views(special: EdgeDouble) throws {
        for value in special.values {
            let double = try #require(EcoreNumber.double(value))
            #expect(double.isNaN == (special == .notANumber))
            #expect(EcoreNumber.bigInteger(value) == nil)
            #expect(EcoreNumber.int(value) == nil)
            #expect(EcoreNumber.bigDecimal(value) == nil)
            #expect(EcoreNumber.kind(of: value) == .real)
            #expect(!EcoreNumber.isArbitraryPrecision(value))
            let normalised = EcoreNumber.normalised(value)
            #expect(ObjectIdentifier(type(of: normalised)) == ObjectIdentifier(type(of: value)))
            #expect(EcoreNumber.double(normalised)?.bitPattern == double.bitPattern)
        }
    }

    @Test(
        "A special floating point value orders, equals and hashes as IEEE comparisons do",
        arguments: EdgeOperandKind.allCases, EdgeDouble.allCases)
    func order(kind: EdgeOperandKind, special: EdgeDouble) throws {
        for value in special.values {
            for (left, right) in [(kind.value, value), (value, kind.value)] {
                let l = try #require(EcoreNumber.double(left)), r = try #require(EcoreNumber.double(right))
                let expected: ComparisonResult? = l < r ? .orderedAscending : l > r ? .orderedDescending : l == r ? .orderedSame : nil
                #expect(EcoreNumber.compare(left, right) == expected, "\(left) \(right)")
                #expect(areEqual(left, right) == (l == r), "\(left) \(right)")
                if l == r { #expect(Self.hashValue(of: left) == Self.hashValue(of: right), "\(left) \(right)") }
            }
        }
    }

    @Test("A special floating point value equals itself unless it is not a number value", arguments: EdgeDouble.allCases)
    func reflexivity(special: EdgeDouble) throws {
        for value in special.values {
            let double = try #require(EcoreNumber.double(value))
            #expect(areEqual(value, value) == !double.isNaN)
            #expect(EcoreNumber.compare(value, value) == (double.isNaN ? nil : .orderedSame))
            _ = Self.hashValue(of: value)
        }
    }

    @Test("A floating point integer beyond the range of Int equals and hashes as its exact integer")
    func largeIntegers() throws {
        for double in [Double.greatestFiniteMagnitude, 1e200, -1e200] {
            let integer = try #require(BigInt(exactly: double))
            #expect(areEqual(double, integer))
            #expect(EcoreNumber.compare(integer, double) == .orderedSame)
            #expect(Self.hashValue(of: double) == Self.hashValue(of: integer))
            #expect(EcoreNumber.compare(integer + 1, double) == .orderedDescending)
        }
    }

    @Test("Rounding a special floating point value gives its exact integer or reports an error", arguments: EdgeDouble.allCases)
    func rounding(special: EdgeDouble) throws {
        for value in special.values {
            let double = try #require(EcoreNumber.double(value))
            for rule in EcoreNumberRoundingRule.allCases {
                if double.isNaN {
                    #expect(throws: EcoreNumberError.self) { try EcoreNumber.bigInteger(rounding: value, rule) }
                    #expect(throws: EcoreNumberError.self) { try EcoreNumber.normalisedInteger(rounding: value, rule) }
                    continue
                }
                guard double.isFinite else {
                    #expect(throws: EcoreNumberError.self) { try EcoreNumber.bigInteger(rounding: value, rule) }
                    #expect(throws: EcoreNumberError.self) { try EcoreNumber.normalisedInteger(rounding: value, rule) }
                    continue
                }
                let expected = try #require(BigInt(exactly: Self.rounded(double, rule)))
                #expect(try EcoreNumber.bigInteger(rounding: value, rule) == expected, "\(rule) \(value)")
                let normalised = try EcoreNumber.normalisedInteger(rounding: value, rule)
                #expect(EcoreNumber.compare(normalised, expected) == .orderedSame, "\(rule) \(value)")
                let expectedType: any EcoreValue.Type = Int(exactly: expected) == nil ? EBigInteger.self : Int.self
                #expect(ObjectIdentifier(type(of: normalised)) == ObjectIdentifier(expectedType))
            }
        }
    }

    /// The integer that a finite value that is either an integer or less than one half in
    /// magnitude rounds to.
    ///
    /// - Parameters:
    ///   - double: The value.
    ///   - rule: The rule.
    /// - Returns: The integer as a `Double`.
    static func rounded(_ double: Double, _ rule: EcoreNumberRoundingRule) -> Double {
        switch rule {
        case .down: return double.rounded(.down)
        case .up: return double.rounded(.up)
        case .towardZero: return double.rounded(.towardZero)
        case .awayFromZero: return double.rounded(.awayFromZero)
        case .toNearestOrAwayFromZero: return double.rounded(.toNearestOrAwayFromZero)
        case .toNearestOrUp: return (double + 0.5).rounded(.down)
        case .toNearestOrEven: return double.rounded(.toNearestOrEven)
        }
    }
}
