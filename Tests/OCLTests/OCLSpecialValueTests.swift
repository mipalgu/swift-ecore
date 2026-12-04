//
// OCLSpecialValueTests.swift
// OCLTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import EMFBase
import Foundation
import Testing

@testable import OCL

/// A floating point value at the edge of what numbers of other types can hold.
enum SpecialDouble: String, CaseIterable, Sendable, CustomTestStringConvertible {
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

/// A kind of number that an operation combines with a special floating point value.
enum SpecialOperandKind: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case int, smallBigInteger, largeBigInteger, decimal, float, double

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
        }
    }
}

/// An operation of the standard library on two numbers.
enum SpecialOperation: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case add, subtract, multiply, divide, modulo, power, max, min

    var testDescription: String { rawValue }

    /// Applies the operation.
    func apply(_ left: any EcoreValue, _ right: any EcoreValue) throws -> any EcoreValue {
        switch self {
        case .add: return try OCL.add(left, right)
        case .subtract: return try OCL.subtract(left, right)
        case .multiply: return try OCL.multiply(left, right)
        case .divide: return try OCL.divide(left, right)
        case .modulo: return try OCL.modulo(left, right)
        case .power: return try OCL.power(left, right)
        case .max: return try OCL.max(left, right)
        case .min: return try OCL.min(left, right)
        }
    }

    /// The result of the operation in IEEE floating point arithmetic.
    func ieee(_ left: Double, _ right: Double) -> Double {
        switch self {
        case .add: return left + right
        case .subtract: return left - right
        case .multiply: return left * right
        case .divide: return left / right
        case .modulo: return left.truncatingRemainder(dividingBy: right)
        case .power: return Foundation.pow(left, right)
        case .max: return Swift.max(left, right)
        case .min: return Swift.min(left, right)
        }
    }
}

/// Verifies that numbers combine with infinities, values that are not number values, and
/// floating point numbers beyond the range of decimal numbers without trapping, as IEEE
/// floating point arithmetic combines them.
@Suite("OCL special values")
struct OCLSpecialValueTests {
    /// Whether two floating point results agree: both not number values, or equal to within
    /// the rounding of the operations.
    static func agree(_ result: Double, _ expected: Double) -> Bool {
        if expected.isNaN || result.isNaN { return expected.isNaN && result.isNaN }
        if expected.isInfinite || result.isInfinite || expected == 0 { return result == expected }
        return Swift.abs(result - expected) <= 1e-12 * Swift.abs(expected)
    }

    /// The operands that combine a number of a kind with a special value, as a `Double` and
    /// as a `Float`, in either order.
    static func pairs(_ kind: SpecialOperandKind, _ special: SpecialDouble) -> [(any EcoreValue, any EcoreValue)] {
        special.values.flatMap { value in [(kind.value, value), (value, kind.value)] }
    }

    @Test(
        "Operations with a special floating point value give the IEEE result or report an error",
        arguments: SpecialOperandKind.allCases, SpecialDouble.allCases)
    func operations(kind: SpecialOperandKind, special: SpecialDouble) throws {
        for operation in SpecialOperation.allCases {
            for (left, right) in Self.pairs(kind, special) {
                let l = try #require(EcoreNumber.double(left)), r = try #require(EcoreNumber.double(right))
                let result: any EcoreValue
                do {
                    result = try operation.apply(left, right)
                } catch let error as OCLError {
                    let isZeroDivisor = r == 0 && (operation == .divide || operation == .modulo)
                    let isAllowed = isZeroDivisor || operation == .modulo || operation == .power
                    #expect(isAllowed, "\(operation) \(left) \(right) threw \(error)")
                    continue
                }
                let computed = try #require(EcoreNumber.double(result), "\(operation) \(left) \(right) gave \(result)")
                #expect(Self.agree(computed, operation.ieee(l, r)), "\(operation) \(left) \(right) gave \(result)")
            }
        }
    }

    @Test(
        "Comparisons with a special floating point value agree with IEEE comparisons",
        arguments: SpecialOperandKind.allCases, SpecialDouble.allCases)
    func comparisons(kind: SpecialOperandKind, special: SpecialDouble) throws {
        for (left, right) in Self.pairs(kind, special) {
            let l = try #require(EcoreNumber.double(left)), r = try #require(EcoreNumber.double(right))
            #expect(try lessThan(left, right) == (l < r), "\(left) \(right)")
            #expect(try lessThanOrEqual(left, right) == (l <= r), "\(left) \(right)")
            #expect(try greaterThan(left, right) == (l > r), "\(left) \(right)")
            #expect(try greaterThanOrEqual(left, right) == (l >= r), "\(left) \(right)")
            #expect(equals(left, right) == (l == r), "\(left) \(right)")
            #expect(notEquals(left, right) == (l != r), "\(left) \(right)")
        }
    }

    @Test("A decimal number combines with infinities and values beyond its range as a Double does")
    func decimalWithSpecialValues() throws {
        let decimal = try #require(Decimal(string: "1.5"))
        #expect(try add(decimal, Double.infinity) as? EDouble == .infinity)
        #expect(try subtract(Double.infinity, decimal) as? EDouble == .infinity)
        #expect((try add(decimal, Double.nan) as? EDouble)?.isNaN == true)
        #expect(try add(decimal, 1e200 as EDouble) as? EDouble == 1e200)
        #expect(try add(decimal, 1e-200 as EDouble) as? EDouble == 1.5)
        #expect(try multiply(decimal, 1e-200 as EDouble) as? EDouble == 1.5 * 1e-200)
        #expect(try max(decimal, Double.infinity) as? EDouble == .infinity)
        #expect(try min(decimal, -Double.infinity) as? EDouble == -.infinity)
        #expect(try min(decimal, 1e-200 as EDouble) as? EDouble == 1e-200)
        #expect(try add(decimal, Float.infinity) as? EDouble == .infinity)
        #expect(try add(decimal, 2.5 as EDouble) as? EBigDecimal == 4)
        #expect(try add(decimal, -0.0 as EDouble) as? EBigDecimal == decimal)
    }

    @Test("A decimal result beyond the range of decimal numbers is computed as a Double")
    func decimalOverflow() throws {
        let large = try #require(Decimal(string: "1e120"))
        #expect(try multiply(large, 1e100 as EDouble) as? EDouble == 1e120 * 1e100)
        let small = try #require(Decimal(string: "1e-100"))
        #expect(try multiply(small, 1e-100 as EDouble) as? EDouble == 1e-100 * 1e-100)
        #expect(try divide(small, 1e100 as EDouble) as? EDouble == 1e-100 / 1e100)
    }

    @Test("A decimal result of a floating point operand rounds to the digits of a decimal number")
    func promotedRounding() throws {
        let thirds = String(repeating: "3", count: OCLExactArithmetic.promotedDigits)
        let twoThirds = String(repeating: "6", count: OCLExactArithmetic.promotedDigits - 1) + "7"
        #expect(try divide(Decimal(1), 3 as EDouble) as? EBigDecimal == Decimal(string: "0.\(thirds)"))
        #expect(try divide(Decimal(-2), 3 as EDouble) as? EBigDecimal == Decimal(string: "-0.\(twoThirds)"))
        #expect(try multiply(Decimal(string: "1.5")!, 0.25 as EDouble) as? EBigDecimal == Decimal(string: "0.375"))
        #expect(try subtract(Decimal(string: "1e-100")!, 1e-100 as EDouble) as? EBigDecimal != nil)
    }

    @Test(
        "Rounding a special floating point value gives its exact integer or reports an error",
        arguments: SpecialDouble.allCases)
    func rounding(special: SpecialDouble) throws {
        for value in special.values {
            let double = try #require(EcoreNumber.double(value))
            let cases: [(String, (any EcoreValue) throws -> EInt, Double)] = [
                ("floor", OCL.floor, double.rounded(.down)),
                ("round", OCL.round, (double + 0.5).rounded(.down)),
                ("ceiling", OCL.ceiling, double.rounded(.up)),
            ]
            for (name, operation, expected) in cases {
                if let int = Int(exactly: expected) {
                    #expect(try operation(value) == int, "\(name) \(value)")
                } else {
                    #expect(throws: OCLError.self, "\(name) \(value)") { try operation(value) }
                }
            }
        }
    }
}
