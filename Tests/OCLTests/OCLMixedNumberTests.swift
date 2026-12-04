//
// OCLMixedNumberTests.swift
// OCLTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import EMFBase
import Foundation
import Testing

@testable import OCL

/// The types of number that an OCL operand can be.
enum OCLNumberType: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case int, byte, short, long, bigInteger, float, double, bigDecimal

    var testDescription: String { rawValue }

    /// Whether the type is a binary floating point type.
    var isBinary: Bool { self == .float || self == .double }

    /// Whether the type is an integer type.
    var isInteger: Bool { !isBinary && self != .bigDecimal }

    /// The rank of a fixed-width integer type, wider types ranking higher.
    var width: Int? {
        switch self {
        case .byte: return 0
        case .short: return 1
        case .int: return 2
        case .long: return 3
        default: return nil
        }
    }

    /// Operands of the type, all of whose values the type and a `Double` hold exactly.
    var operands: [any EcoreValue] {
        let integers: [Int] = [7, -3, 2]
        let reals: [Double] = [2.5, -0.25, 2, 7]
        switch self {
        case .int: return integers.map { $0 as EInt }
        case .byte: return integers.map { EByte($0) }
        case .short: return integers.map { EShort($0) }
        case .long: return integers.map { ELong($0) }
        case .bigInteger: return integers.map { BigInt($0) }
        case .float: return reals.map { EFloat($0) }
        case .double: return reals.map { $0 as EDouble }
        case .bigDecimal: return reals.map { Decimal(string: "\($0)")! }
        }
    }

    /// The integers beyond the precision of a `Double` that an `Int` of this platform holds.
    static let wideInts: [EInt] = [9_007_199_254_740_992 as ELong, 9_007_199_254_740_993].compactMap { Int(exactly: $0) }

    /// Values of the type that include neighbours that a floating point number cannot tell apart.
    var setSamples: [any EcoreValue] {
        switch self {
        case .int: return [2, Int.max - 1, Int.max] + Self.wideInts
        case .byte: return [2, -128] as [EByte]
        case .short: return [2, -128] as [EShort]
        case .long: return [2, 9_007_199_254_740_993, ELong.max - 1] as [ELong]
        case .bigInteger: return [2, 9_007_199_254_740_993, BigInt(Int.max) + 1] as [EBigInteger]
        case .float: return [2, 2.5, 0.1, -128] as [EFloat]
        case .double: return [2, 2.5, 0.1, 9_007_199_254_740_992, 0x1p63] as [EDouble]
        case .bigDecimal: return ["2", "2.5", "0.1", "9223372036854775808"].map { Decimal(string: $0)! }
        }
    }
}

/// The arithmetic operations that take two numbers.
enum OCLArithmetic: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case add, subtract, multiply, divide, modulo

    var testDescription: String { rawValue }

    /// Applies the operation of the standard library.
    func apply(_ left: any EcoreValue, _ right: any EcoreValue) throws -> any EcoreValue {
        switch self {
        case .add: return try OCL.add(left, right)
        case .subtract: return try OCL.subtract(left, right)
        case .multiply: return try OCL.multiply(left, right)
        case .divide: return try OCL.divide(left, right)
        case .modulo: return try OCL.modulo(left, right)
        }
    }
}

/// Verifies that the operations of the standard library agree on numbers of mixed types and
/// never lose digits silently.
@Suite("OCL mixed numbers")
struct OCLMixedNumberTests {
    /// The exact value of an operand, which a decimal number holds for every operand of these tests.
    static func exact(_ value: any EcoreValue) -> Decimal {
        if let real = value as? EDouble { return Decimal(string: "\(real)")! }
        if let real = value as? EFloat { return Decimal(string: "\(real)")! }
        return EcoreNumber.bigDecimal(value)!
    }

    /// The type of an exact result of two operands that are not binary floating point numbers.
    static func exactResultType(_ left: OCLNumberType, _ right: OCLNumberType) -> any EcoreValue.Type {
        if left == .bigDecimal || right == .bigDecimal { return EBigDecimal.self }
        if left == .bigInteger || right == .bigInteger { return EBigInteger.self }
        let wider = (left.width ?? 0) >= (right.width ?? 0) ? left : right
        switch wider {
        case .byte: return EByte.self
        case .short: return EShort.self
        case .int: return EInt.self
        default: return ELong.self
        }
    }

    /// The type that a binary floating point operand promotes a result to.
    static func promotedType(_ left: OCLNumberType, _ right: OCLNumberType) -> any EcoreValue.Type {
        if left == .bigDecimal || right == .bigDecimal { return EBigDecimal.self }
        if left == .double || right == .double { return EDouble.self }
        return EFloat.self
    }

    // MARK: - Equality and collections

    @Test("Equality of numbers in OCL is the equality of their values", arguments: OCLNumberType.allCases, OCLNumberType.allCases)
    func equalityAgrees(left: OCLNumberType, right: OCLNumberType) {
        for l in left.setSamples {
            for r in right.setSamples {
                let same = EcoreNumber.compare(l, r) == .orderedSame
                #expect(equals(l, r) == same, "\(l) \(r)")
                #expect(notEquals(l, r) == !same, "\(l) \(r)")
            }
        }
    }

    @Test("Set operations treat numbers as equal exactly when equality does", arguments: OCLNumberType.allCases, OCLNumberType.allCases)
    func setsAgree(left: OCLNumberType, right: OCLNumberType) throws {
        for l in left.setSamples {
            for r in right.setSamples {
                let same = areEqual(l, r)
                let pair = EcoreValueArray([l, r])
                #expect(try asSet(pair).count == (same ? 1 : 2), "\(l) \(r)")
                #expect(try union(EcoreValueArray([l]), EcoreValueArray([r])).count == (same ? 1 : 2), "\(l) \(r)")
                #expect(try intersection(EcoreValueArray([l]), EcoreValueArray([r])).count == (same ? 1 : 0), "\(l) \(r)")
                #expect(try difference(EcoreValueArray([l]), EcoreValueArray([r])).count == (same ? 0 : 1), "\(l) \(r)")
                #expect(try includes(EcoreValueArray([l]), r) == same, "\(l) \(r)")
            }
        }
    }

    @Test("Values that are not number values keep their own set semantics")
    func notANumberInSets() throws {
        #expect(try asSet(EcoreValueArray([Double.nan, Double.nan])).count == 1)
        #expect(try asSet(EcoreValueArray([1 as EInt, "1" as EString, true as EBoolean])).count == 3)
        #expect(try asSet(EcoreValueArray([5 as EInt, 5.0 as EDouble, 5 as EByte, BigInt(5)])).count == 1)
    }

    // MARK: - Arithmetic

    @Test("Arithmetic of exact operands of any two types is exact", arguments: OCLNumberType.allCases.filter { !$0.isBinary }, OCLNumberType.allCases.filter { !$0.isBinary })
    func exactArithmetic(left: OCLNumberType, right: OCLNumberType) throws {
        for operation in OCLArithmetic.allCases {
            for l in left.operands {
                for r in right.operands {
                    let a = Self.exact(l), b = Self.exact(r)
                    let isInteger = left.isInteger && right.isInteger
                    let expected: Decimal?
                    switch operation {
                    case .add: expected = a + b
                    case .subtract: expected = a - b
                    case .multiply: expected = a * b
                    case .divide:
                        if isInteger {
                            expected = EcoreNumber.bigDecimal(EcoreNumber.bigInteger(l)! / EcoreNumber.bigInteger(r)!)
                        } else {
                            let quotient = a / b
                            expected = quotient * b == a ? quotient : nil
                        }
                    case .modulo:
                        expected = isInteger ? EcoreNumber.bigDecimal(EcoreNumber.bigInteger(l)! % EcoreNumber.bigInteger(r)!) : nil
                    }
                    guard let expected else {
                        #expect(throws: OCLError.self, "\(operation) \(l) \(r)") { try operation.apply(l, r) }
                        continue
                    }
                    let result = try operation.apply(l, r)
                    #expect(EcoreNumber.compare(result, expected) == .orderedSame, "\(operation) \(l) \(r) = \(result)")
                    #expect(type(of: result) == Self.exactResultType(left, right), "\(operation) \(l) \(r) = \(result)")
                }
            }
        }
    }

    @Test("Arithmetic with a floating point operand promotes as addition does", arguments: OCLNumberType.allCases, OCLNumberType.allCases.filter(\.isBinary))
    func floatingArithmetic(left: OCLNumberType, right: OCLNumberType) throws {
        for (first, second) in [(left, right), (right, left)] {
            for operation in OCLArithmetic.allCases {
                for l in first.operands {
                    for r in second.operands {
                        guard operation != .modulo else {
                            #expect(throws: OCLError.self, "\(operation) \(l) \(r)") { try operation.apply(l, r) }
                            continue
                        }
                        let a = EcoreNumber.double(l)!, b = EcoreNumber.double(r)!
                        let expected: Double
                        switch operation {
                        case .add: expected = a + b
                        case .subtract: expected = a - b
                        case .multiply: expected = a * b
                        default: expected = a / b
                        }
                        let result = try operation.apply(l, r)
                        let value = try #require(EcoreNumber.double(result))
                        #expect(Swift.abs(value - expected) <= 1e-6 * Swift.abs(expected), "\(operation) \(l) \(r) = \(result)")
                        #expect(type(of: result) == Self.promotedType(first, second), "\(operation) \(l) \(r) = \(result)")
                    }
                }
            }
        }
    }

    @Test("Arithmetic that a decimal number cannot hold exactly reports an error")
    func inexactDecimalArithmetic() throws {
        let tiny = try #require(Decimal(string: "1e-30"))
        let huge = BigInt(10).power(40) + 1
        #expect(throws: OCLError.self) { try add(tiny, BigInt(10).power(20)) }
        #expect(throws: OCLError.self) { try subtract(BigInt(10).power(20), tiny) }
        #expect(throws: OCLError.self) { try add(huge, Decimal(1)) }
        #expect(throws: OCLError.self) { try multiply(Decimal(1), huge) }
        #expect(throws: OCLError.self) { try divide(Decimal(1), 3 as EInt) }
        #expect(throws: OCLError.self) { try divide(1 as EByte, Decimal(3)) }
        #expect(throws: OCLError.self) { try divide(Decimal(1), Decimal(3)) }
        #expect(throws: OCLError.self) { try add(tiny, Decimal(string: "1e20")!) }
        #expect(throws: OCLError.self) { try multiply(Decimal(string: "1e-100")!, Decimal(string: "1e-100")!) }
        #expect(try divide(Decimal(1), Decimal(8)) as? EBigDecimal == Decimal(string: "0.125"))
    }

    @Test("Arithmetic of a decimal number and a long integer keeps every digit")
    func longAndDecimal() throws {
        let half = try #require(Decimal(string: "0.5"))
        let sum = try add(ELong.max, half)
        #expect(sum as? EBigDecimal == Decimal(string: "9223372036854775807.5"))
        #expect(try subtract(half, ELong.min) as? EBigDecimal == Decimal(string: "9223372036854775808.5"))
        #expect(try multiply(ELong.max, Decimal(2)) as? EBigDecimal == Decimal(string: "18446744073709551614"))
        #expect(try divide(ELong.max, Decimal(4)) as? EBigDecimal == Decimal(string: "2305843009213693951.75"))
        let big = BigInt(10).power(30) + 1
        #expect(try add(big, half) as? EBigDecimal == Decimal(string: "1000000000000000000000000000001.5"))
    }

    @Test("Mixed fixed-width integers multiply, divide and give remainders without trapping")
    func mixedFixedWidthIntegers() throws {
        #expect(try multiply(EByte.max, EByte.max) as? EInt == 16_129)
        #expect(try multiply(Int.max, 2 as EByte) as? EBigInteger == BigInt(Int.max) * 2)
        #expect(try divide(Int.min, -1 as EShort) as? EBigInteger == -BigInt(Int.min))
        #expect(try divide(ELong(7), 2 as EInt) as? ELong == 3)
        #expect(try modulo(-7 as EByte, 2 as ELong) as? ELong == -1)
        #expect(throws: OCLError.divisionByZero) { try divide(7 as EByte, 0 as EShort) }
        #expect(throws: OCLError.divisionByZero) { try modulo(7 as ELong, BigInt(0)) }
        #expect(throws: OCLError.divisionByZero) { try divide(Decimal(7), 0 as EByte) }
    }

    // MARK: - Rounding

    @Test("The rounding operations round by the exact value and keep their Integer results")
    func roundingOperations() throws {
        #expect(try round(0.49999999999999994 as EDouble) == 0)
        #expect(try round(-2.5 as EDouble) == -2)
        #expect(try round(-0.5 as EFloat) == 0)
        #expect(try floor(Decimal(string: "-0.0000000000000000000000000000000000001")!) == -1)
        #expect(try ceiling(0x1p-1074 as EDouble) == 1)
        #expect(throws: OCLError.self) { try floor(5 as EInt) }
        #expect(throws: OCLError.self) { try ceiling(Double.nan) }
    }

    // MARK: - Comparisons

    @Test("Comparisons of numbers of any two types agree with their order", arguments: OCLNumberType.allCases, OCLNumberType.allCases)
    func comparisons(left: OCLNumberType, right: OCLNumberType) throws {
        for l in left.operands {
            for r in right.operands {
                let order = try #require(EcoreNumber.compare(l, r))
                #expect(try lessThan(l, r) == (order == .orderedAscending), "\(l) \(r)")
                #expect(try lessThanOrEqual(l, r) == (order != .orderedDescending), "\(l) \(r)")
                #expect(try greaterThan(l, r) == (order == .orderedDescending), "\(l) \(r)")
                #expect(try greaterThanOrEqual(l, r) == (order != .orderedAscending), "\(l) \(r)")
            }
        }
    }

    @Test("Comparisons of numbers that a floating point number cannot tell apart are exact")
    func exactComparisons() throws {
        let beyond = BigInt(1) << 53 + 1
        #expect(try greaterThan(beyond, 0x1p53 as EDouble))
        #expect(try lessThan(Decimal(string: "0.1")!, 0.1 as EDouble))
        #expect(try greaterThan(ELong(1) << 53 + 1, 0x1p53 as EDouble))
        #expect(try greaterThan(BigInt(1) << 24 + 1, 0x1p24 as EFloat))
    }

    // MARK: - Largest and smallest

    @Test("The larger and smaller of two numbers of any two types have the exact value of an operand", arguments: OCLNumberType.allCases, OCLNumberType.allCases)
    func extremes(left: OCLNumberType, right: OCLNumberType) throws {
        for l in left.operands {
            for r in right.operands {
                let order = try #require(EcoreNumber.compare(l, r))
                let larger = order == .orderedDescending ? l : r
                let smaller = order == .orderedAscending ? l : r
                #expect(EcoreNumber.compare(try max(l, r), larger) == .orderedSame, "\(l) \(r)")
                #expect(EcoreNumber.compare(try min(l, r), smaller) == .orderedSame, "\(l) \(r)")
            }
        }
    }

    @Test("The larger or smaller of two numbers is never a copy that lost digits")
    func extremesKeepDigits() throws {
        let beyond = (BigInt(1) << 100) + 1
        #expect(try max(beyond, 1 as EDouble) as? EBigInteger == beyond)
        #expect(try min(-beyond, 1 as EFloat) as? EBigInteger == -beyond)
        #expect(try max(ELong(16_777_217), 1 as EFloat) as? ELong == 16_777_217)
        let large = Int.max - 1
        let largest = try max(large, 1.5 as EDouble)
        #expect(EcoreNumber.compare(largest, large) == .orderedSame)
        #expect((largest is EDouble) == (EDouble(exactly: large) != nil))
        for int in OCLNumberType.wideInts where EDouble(exactly: int) == nil {
            #expect(try max(int, 1.5 as EDouble) as? EInt == int)
        }
        #expect(try max(beyond, Decimal(1)) as? EBigDecimal == Decimal(string: "\(beyond)"))
        let longer = (BigInt(1) << 200) + 1
        #expect(try max(longer, Decimal(1)) as? EBigInteger == longer)
        #expect(try min(0.1 as EDouble, Decimal(1)) as? EDouble == 0.1)
        #expect(try max(BigInt(Int.max) + 1, Int.max) as? EBigInteger == BigInt(Int.max) + 1)
    }

    // MARK: - Normalisation

    @Test("Operations on an arbitrary precision integer within the range of Int keep its type")
    func bigIntegerResultsStayBig() throws {
        let one = BigInt(1)
        #expect(try abs(-one) as? EBigInteger == 1)
        #expect(try negate(one) as? EBigInteger == -1)
        #expect(try add(one, 1 as EInt) as? EBigInteger == 2)
        #expect(try subtract(1 as EByte, one) as? EBigInteger == 0)
        #expect(try multiply(one, 3 as EShort) as? EBigInteger == 3)
        #expect(try divide(ELong(7), BigInt(2)) as? EBigInteger == 3)
        #expect(try modulo(BigInt(7), 2 as EInt) as? EBigInteger == 1)
        #expect(try power(BigInt(2), 3 as EInt) as? EBigInteger == 8)
        #expect(try max(one, BigInt(2)) as? EBigInteger == 2)
        #expect(try min(one, 2 as EShort) as? EBigInteger == 1)
    }

    @Test("Fixed-width integer results that overflow are normalised")
    func overflowNormalises() throws {
        #expect(try add(EByte.max, 1 as EByte) as? EInt == 128)
        #expect(try add(Int.max, 1 as EInt) as? EBigInteger == BigInt(Int.max) + 1)
        #expect(try negate(Int.min) as? EBigInteger == -BigInt(Int.min))
        #expect(try abs(EShort.min) as? EInt == 32_768)
    }
}
